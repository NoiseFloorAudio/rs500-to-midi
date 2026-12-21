import AppKit
import IOKit.hid
import IOKit.hidsystem
import RS500Core

/// The R500 remote: reads its keys over HID and mutes them for the system.
/// No root needed: it does not *seize*, it sets a `UserKeyMapping` only on its own services.
final class Presenter {
    enum Status: Equatable {
        case needsPermission  // Input Monitoring permission missing
        case waiting          // no remote connected
        case active           // connected and blocked from the system
        case leaking          // connected, but its keys still reach the system
        case failed           // could not open the HID manager or the remote
    }

    var onPress: ((PresenterButton) -> Void)?
    var onHold: ((HoldEvent) -> Void)?
    var onStatus: ((Status) -> Void)?
    private(set) var status = Status.waiting {
        didSet { if status != oldValue { onStatus?(status) } }
    }

    private lazy var link = LinkHolder { [unowned self] in self.makeLink() }
    private var tracker = KeyTracker()
    /// One HID++ conversation per connection: each uses its own device index.
    private var holds = Dictionary(uniqueKeysWithValues:
        PresenterModel.allCases.map { ($0, HoldChannel(deviceIndex: $0.deviceIndex)) })
    /// Which connection is intercepted; `nil` is "Automatic": any of them.
    private(set) var selection: PresenterModel?
    private var holdLogged = false
    private var devices: Set<IOHIDDevice> = []
    // The remote's services are kept so the mapping can be rechecked without looking them up again
    // (looking them up costs ~5 ms of CPU; reading the mapping, ~0.04). Their references die with the client.
    private var client: IOHIDEventSystemClient?
    private var services: [IOHIDServiceClient] = []
    private var healthTimer: Timer?
    private var failureLogged = false

    func start() {
        if !isPermitted { IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) }
        check()
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in self?.check() }
        // Leeway lets the system coalesce this wake-up with others (the only recurring timer in the app).
        timer.tolerance = 1.0
        RunLoop.main.add(timer, forMode: .common)
        healthTimer = timer
    }

    /// Gives the previous remote's keys back before switching to the new one.
    func select(_ model: PresenterModel?) {
        guard model != selection else { return }
        let running = healthTimer != nil
        if link.isOpen { close() }
        selection = model
        if running { check() }
    }

    /// Closes and looks for remotes again from scratch.
    func rescan() {
        if link.isOpen { close() }
        check()
    }

    /// The connections being listened to right now.
    var connected: Set<PresenterModel> {
        Set(devices.compactMap { Self.productID($0).flatMap(PresenterModel.init(productID:)) })
    }

    /// The connections the system sees right now, intercepted or not.
    static func available() -> Set<PresenterModel> {
        let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        return Set(services(of: client, productIDs: PresenterModel.productIDs(selected: nil))
            .compactMap { productID($0).flatMap(PresenterModel.init(productID:)) })
    }

    /// Gives the keys back to the system.
    func stop() {
        healthTimer?.invalidate()
        guard link.isOpen else { return }
        undoHold()
        setMapping([])
    }

    /// On Mac wake: no key is still held and the mapping may have been lost.
    func refresh() {
        tracker.reset()
        forgetHold()
        mute()
    }

    private var isPermitted: Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    private func check() {
        let permitted = isPermitted
        switch PresenterHealth.action(permitted: permitted, isOpen: link.isOpen, hasDevice: !devices.isEmpty) {
        case .open: open()
        case .mute:
            for model in PresenterModel.allCases where model.canLoseDiversionUnnoticed { holds[model]?.unconfirm() }
            apply()
        case .release: close()
        case .idle: break
        }
        // Without permission the keys are left alone: the remote would be useless.
        if !permitted { status = .needsPermission }
    }

    private func makeLink() -> ManagerLink {
        let link = ManagerLink()
        let manager = link.manager
        let matching = PresenterModel.productIDs(selected: selection).map {
            [kIOHIDVendorIDKey: PresenterModel.vendorID, kIOHIDProductIDKey: $0]
        }
        IOHIDManagerSetDeviceMatchingMultiple(manager, matching as CFArray)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, result, _, device in
            Unmanaged<Presenter>.fromOpaque(context!).takeUnretainedValue().added(device, result: result)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            Unmanaged<Presenter>.fromOpaque(context!).takeUnretainedValue().removed(device)
        }, context)
        IOHIDManagerRegisterInputValueCallback(manager, { context, _, _, value in
            Unmanaged<Presenter>.fromOpaque(context!).takeUnretainedValue().input(value)
        }, context)
        IOHIDManagerRegisterInputReportCallback(manager, { context, _, _, _, _, report, length in
            Unmanaged<Presenter>.fromOpaque(context!).takeUnretainedValue()
                .received(Array(UnsafeBufferPointer(start: report, count: length)))
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        return link
    }

    private func open() {
        let result = link.open()
        if result == kIOReturnSuccess {
            status = .waiting  // the remote, if present, arrives via the connection callback
        } else {
            fail("IOHIDManagerOpen", result)
        }
    }

    private func close() {
        undoHold()
        setMapping([])
        link.close()
        devices.removeAll()
        tracker.reset()
        forgetHold()
    }

    /// Without reading, the keys are left alone; the periodic recheck tries again.
    private func fail(_ what: String, _ result: IOReturn) {
        if !failureLogged { log(String(format: "%@: 0x%08x", what, result)) }
        failureLogged = true
        close()
        status = .failed
    }

    private func added(_ device: IOHIDDevice, result: IOReturn) {
        guard link.isOpen else { return }
        guard result == kIOReturnSuccess else { return fail("open remote", result) }
        failureLogged = false
        devices.insert(device)
        mute()
    }

    private func removed(_ device: IOHIDDevice) {
        devices.remove(device)
        services = []
        tracker.reset()
        if let model = Self.productID(device).flatMap(PresenterModel.init(productID:)) { forgetHold(model) }
        if devices.isEmpty { status = .waiting }
    }

    private func input(_ value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        if let button = tracker.update(usagePage: IOHIDElementGetUsagePage(element),
                                       usage: IOHIDElementGetUsage(element),
                                       value: IOHIDValueGetIntegerValue(value)) {
            for model in PresenterModel.allCases { holds[model]?.forget(button) }
            onPress?(button)
        }
    }

    /// The event service can show up a bit after the device: retry.
    private func mute() {
        remap()
        for delay in [0.5, 2.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.remap() }
        }
    }

    /// Something changed: look up the services again and write the mapping to them.
    private func remap() {
        services = []
        apply()
    }

    private func apply() {
        guard link.isOpen, !devices.isEmpty else { return }
        status = isMuted || setMapping(KeyMapping.disableAll) ? .active : .leaking
        for (model, hold) in holds { send(hold.pendingRequests, to: model) }  // empty once confirmed
    }

    // MARK: Held button (the remote's HID++ channel)

    private func received(_ report: [UInt8]) {
        for model in PresenterModel.allCases {
            guard let out = holds[model]?.receive(report) else { continue }
            send(out.send, to: model)
            out.events.forEach { onHold?($0) }
        }
        if !holdLogged, holds.values.contains(where: \.isReady) {
            holdLogged = true
            log("hold: active")
        }
    }

    private func forgetHold(_ only: PresenterModel? = nil) {
        for model in PresenterModel.allCases where only == nil || model == only {
            holds[model]?.reset().forEach { onHold?($0) }
        }
        holdLogged = false
    }

    private func undoHold() {
        for (model, hold) in holds { send(hold.undoRequests, to: model) }
    }

    private func send(_ reports: [[UInt8]], to model: PresenterModel) {
        guard !reports.isEmpty else { return }
        let targets = devices.filter { Self.productID($0).flatMap(PresenterModel.init(productID:)) == model }
        for report in reports {
            for device in targets {
                // If it fails, the periodic recheck asks again.
                IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(HoldChannel.reportID),
                                     report, report.count)
            }
        }
    }

    /// A USB receiver exposes several interfaces; only the keyboard ones need a muted service.
    /// The PID of each connected keyboard.
    private var keyboards: [Int] {
        devices.filter {
            IOHIDDeviceConformsTo($0, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Keyboard))
        }.compactMap(Self.productID)
    }

    private var isMuted: Bool {
        KeyMapping.coversAll(keyboards: keyboards, services: services.map {
            KeyMapping.Service(
                product: Self.productID($0) ?? 0,
                isKeyboard: IOHIDServiceClientConformsTo($0, UInt32(kHIDPage_GenericDesktop),
                                                         UInt32(kHIDUsage_GD_Keyboard)) != 0,
                isMuted: KeyMapping.isDisabled(IOHIDServiceClientCopyProperty($0, "UserKeyMapping" as CFString)
                                               as? [[String: UInt64]]))
        })
    }

    private static func productID(_ device: IOHIDDevice) -> Int? {
        IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int
    }

    private static func productID(_ service: IOHIDServiceClient) -> Int? {
        IOHIDServiceClientCopyProperty(service, kIOHIDProductIDKey as CFString) as? Int
    }

    private static func services(of client: IOHIDEventSystemClient, productIDs: [Int]) -> [IOHIDServiceClient] {
        let all = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] ?? []
        return all.filter { service in
            IOHIDServiceClientCopyProperty(service, kIOHIDVendorIDKey as CFString) as? Int == PresenterModel.vendorID
                && productID(service).map(productIDs.contains) == true
        }
    }

    private func findServices() {
        let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        self.client = client
        services = Self.services(of: client, productIDs: PresenterModel.productIDs(selected: selection))
    }

    /// `true` if the remote has any service and all of them accept the mapping.
    @discardableResult
    private func setMapping(_ mapping: [[String: UInt64]]) -> Bool {
        findServices()
        let accepted = services.filter {
            IOHIDServiceClientSetProperty($0, "UserKeyMapping" as CFString, mapping as CFArray)
        }
        return !services.isEmpty && accepted.count == services.count
    }
}

private final class ManagerLink: HIDLink {
    let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))

    func open() -> Int32 { IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone)) }

    /// Besides closing, it removes the manager from the run loop: no more callbacks arrive from it.
    func close() { IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone)) }
}
