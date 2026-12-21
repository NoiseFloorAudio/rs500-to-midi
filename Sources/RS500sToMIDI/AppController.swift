import AppKit
import RS500Core
import ServiceManagement

final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let appName = "NoiseFloor RS500 to MIDI"
    private let portName = "NF R500s"

private enum Key {
        static let window = "doublePressWindowMs"
        static let channel = "midiChannel"
        static let uniqueID = "midiUniqueID"
        static let presenter = "presenterModel"  // no value: automatic
        static let destinationName = "midiDestinationName"  // no value: virtual port
        static let destinationID = "midiDestinationID"
    }
    private static let windows = [200, 250, 300, 350, 400, 500]

    private let defaults = UserDefaults.standard
    private let presenter = Presenter()
    private var router: PressRouter!
    private var activity: NSObjectProtocol?
    private var midi: MIDIOutput?
    private var statusItem: NSStatusItem!
    private var deadlineTimer: Timer?
    // Live button rows: always recorded (cheap), drawn and timed only while the menu is open.
    private var monitor = ButtonMonitor()
    private var menuIsOpen = false
    private struct RowKey: Hashable { let button: PresenterButton; let gesture: PressGesture }
    private var buttonItems: [RowKey: NSMenuItem] = [:]
    private var flashTimer: Timer?
    private var signalSources: [DispatchSourceSignal] = []

    private var windowMs: Int { defaults.integer(forKey: Key.window) }
    private var channel: Int { defaults.integer(forKey: Key.channel) }
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func applicationDidFinishLaunching(_ notification: Notification) {
        defaults.register(defaults: [Key.window: 300, Key.channel: 1])
        router = PressRouter(window: Double(windowMs) / 1000, channel: channel) { [weak self] changes, channel in
            self?.send(changes, on: channel)
        }
        // Without this, App Nap can delay the single-press timer.
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
            reason: "Measure the remote's double-press timing")

        let previous = (defaults.object(forKey: Key.uniqueID) as? Int).map(Int32.init(truncatingIfNeeded:))
        midi = MIDIOutput(name: portName, uniqueID: previous)
        if let midi { defaults.set(Int(midi.uniqueID), forKey: Key.uniqueID) }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        presenter.onPress = { [weak self] in self?.pressed($0) }
        presenter.onHold = { [weak self] in self?.held($0) }
        presenter.onStatus = { [weak self] status in
            log("status: \(status)")
            self?.updateIcon()
        }
        midi?.destination = savedDestination
        midi?.onSetupChange = { [weak self] in self?.updateIcon() }
        presenter.select(defaults.string(forKey: Key.presenter).flatMap(PresenterModel.init(rawValue:)))
        presenter.start()
        updateIcon()
        // Enables open-at-login without going through the menu, at install time.
        if CommandLine.arguments.contains("--open-at-login") { openAtLogin() }

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.presenter.refresh() }

        // When the process is killed the keys must be given back too.
        signalSources = [SIGINT, SIGTERM, SIGHUP].map { number in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            return source
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        router.releaseAll()
        presenter.stop()
        midi?.close()
    }

    // MARK: Presses

    private func pressed(_ button: PresenterButton) {
        log("input: key \(button)")
        router.press(button, at: now)
        scheduleDeadline()
        updateIcon()
    }

    private func held(_ event: HoldEvent) {
        log("input: hold \(event)")
        switch event {
        case .down(let button): router.holdDown(button, at: now)
        case .up(let button): router.holdUp(button)
        }
        scheduleDeadline()
        updateIcon()
    }

    private func scheduleDeadline() {
        deadlineTimer?.invalidate()
        deadlineTimer = nil
        guard let deadline = router.nextDeadline else { return }
        let timer = Timer(timeInterval: max(0.001, deadline - now), repeats: false) { [weak self] _ in
            guard let self else { return }
            self.router.expire(at: self.now)
            self.scheduleDeadline()
        }
        RunLoop.main.add(timer, forMode: .common)
        deadlineTimer = timer
    }

    private func send(_ changes: [ControlChange], on channel: Int) {
        midi?.send(changes, channel: channel)
        for change in changes { log("channel \(channel): CC\(change.controller) = \(change.value)") }
        monitor.record(changes, at: now)
        refreshButtonRows()
    }

    // MARK: Live button rows

    private func buttonName(_ button: PresenterButton) -> String {
        button == .next ? "Forward" : "Back"
    }

    private func gestureName(_ gesture: PressGesture) -> String {
        switch gesture {
        case .short: return "Short"
        case .double: return "Double"
        case .long: return "Long"
        }
    }

    /// One row per gesture, aligned in columns: lamp, gesture, controller, value.
    /// A lit row is drawn in the primary colour and semibold; the others are dimmed.
    private func gestureRowTitle(_ button: PresenterButton, _ gesture: PressGesture, at time: TimeInterval) -> NSAttributedString {
        let controller = button.controller(for: gesture)
        let level = monitor.level(of: controller)
        let lit = monitor.isLit(controller, at: time)
        let value = level > 0 ? String(level) : (lit ? "▮" : "0")
        let name = gestureName(gesture).padding(toLength: 7, withPad: " ", startingAt: 0)
        let cc = "CC\(controller)".padding(toLength: 5, withPad: " ", startingAt: 0)
        let text = "\(lit ? "●" : "○")  \(name)\(cc)\(String(repeating: " ", count: 3 - value.count))\(value)"
        let size = NSFont.systemFontSize
        return NSAttributedString(
            string: text,
            attributes: [.foregroundColor: lit ? NSColor.labelColor : NSColor.secondaryLabelColor,
                         .font: NSFont.monospacedSystemFont(ofSize: size, weight: lit ? .semibold : .regular)])
    }

    private func headerTitle(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [
            .foregroundColor: NSColor.labelColor,
            .font: NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)])
    }

    /// Redraws the six rows and arms the flash timer. Does nothing while the menu is closed.
    private func refreshButtonRows() {
        flashTimer?.invalidate()
        flashTimer = nil
        guard menuIsOpen else { return }
        let time = now
        for (key, item) in buttonItems {
            item.attributedTitle = gestureRowTitle(key.button, key.gesture, at: time)
        }
        guard let expiry = monitor.nextExpiry else { return }
        let timer = Timer(timeInterval: max(0.001, expiry - time), repeats: false) { [weak self] _ in
            guard let self else { return }
            self.monitor.expire(at: self.now)
            self.refreshButtonRows()
        }
        RunLoop.main.add(timer, forMode: .common)
        flashTimer = timer
    }

    func menuWillOpen(_ menu: NSMenu) {
        menuIsOpen = true
        monitor.expire(at: now)
        refreshButtonRows()
    }

    func menuDidClose(_ menu: NSMenu) {
        menuIsOpen = false
        flashTimer?.invalidate()
        flashTimer = nil
        buttonItems = [:]
    }

    // MARK: Menu bar

    private var statusText: String {
        if midi == nil { return "Could not create the MIDI port" }
        switch presenter.status {
        case .needsPermission: return "Input Monitoring permission missing"
        case .waiting: return "Remote not connected"
        case .active:
            return missingDestination.map { "MIDI output not connected: \($0)" } ?? PresenterModel.interceptedText(connected: presenter.connected)
        case .leaking: return "Warning: the remote's keys reach the system"
        case .failed: return "Could not open the remote"
        }
    }

    private lazy var glyph: NSImage? = {
        // The bare binary carries no resources: use a system symbol.
        let image = Bundle.main.image(forResource: "MenuBarTemplate")
            ?? NSImage(systemSymbolName: "av.remote", accessibilityDescription: nil)
        image?.isTemplate = true
        image?.accessibilityDescription = appName
        return image
    }()

    private func updateIcon() {
        let latched = router.isAnyLatched
        statusItem.button?.image = glyph
        statusItem.button?.imagePosition = .imageLeading
        // The dot marks a controller latched at 127.
        statusItem.button?.title = latched ? "●" : (glyph == nil ? "R5" : "")
        statusItem.button?.appearsDisabled = midi == nil || presenter.status != .active || missingDestination != nil
        statusItem.button?.toolTip = statusText
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let title = menu.addItem(withTitle: appName, action: nil, keyEquivalent: "")
        title.attributedTitle = headerTitle(appName)
        menu.addItem(withTitle: statusText, action: nil, keyEquivalent: "")
        buttonItems = [:]
        for button in PresenterButton.allCases {
            menu.addItem(.separator())
            let header = menu.addItem(withTitle: buttonName(button), action: nil, keyEquivalent: "")
            header.attributedTitle = headerTitle(buttonName(button))
            for gesture in PressGesture.allCases {
                let item = menu.addItem(withTitle: gestureName(gesture), action: nil, keyEquivalent: "")
                item.attributedTitle = gestureRowTitle(button, gesture, at: now)
                item.indentationLevel = 1
                buttonItems[RowKey(button: button, gesture: gesture)] = item
            }
        }
        if presenter.status == .needsPermission {
            add(menu, "Open Privacy Settings…", #selector(openPrivacy))
        }
        menu.addItem(.separator())
        addPresenterMenu(menu)
        addOutputMenu(menu)
        addChoices(menu, "Double-press window", Self.windows, selected: windowMs,
                   title: { "\($0) ms" }, action: #selector(chooseWindow(_:)))
        addChoices(menu, "MIDI channel", Array(1...16), selected: channel,
                   title: { "\($0)" }, action: #selector(chooseChannel(_:)))
        let login = add(menu, "Open at login", #selector(toggleLogin))
        switch SMAppService.mainApp.status {
        case .enabled: login.state = .on
        case .requiresApproval: login.state = .mixed
        default: login.state = .off
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Version \(version)", action: nil, keyEquivalent: "")
        add(menu, "About \(appName)…", #selector(showAbout))
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    private func addPresenterMenu(_ menu: NSMenu) {
        let submenu = NSMenu()
        let available = Presenter.available()
        let automatic = add(submenu, "Automatic", #selector(choosePresenter(_:)))
        automatic.state = presenter.selection == nil ? .on : .off
        for model in PresenterModel.allCases {
            let found = model.availability(detected: available.contains(model))
            let item = add(submenu, "\(model.name) — \(found)", #selector(choosePresenter(_:)))
            item.representedObject = model.rawValue
            item.state = presenter.selection == model ? .on : .off
        }
        submenu.addItem(.separator())
        add(submenu, "Scan again", #selector(rescanPresenters))
        menu.addItem(withTitle: "Remote", action: nil, keyEquivalent: "").submenu = submenu
    }

    @objc private func choosePresenter(_ item: NSMenuItem) {
        let model = (item.representedObject as? String).flatMap(PresenterModel.init(rawValue:))
        guard model != presenter.selection else { return }
        releaseAll()
        defaults.set(model?.rawValue, forKey: Key.presenter)
        presenter.select(model)
        updateIcon()
    }

    @objc private func rescanPresenters() {
        releaseAll()
        presenter.rescan()
        updateIcon()
    }

    private var savedDestination: MIDIDestination? {
        guard let name = defaults.string(forKey: Key.destinationName) else { return nil }
        let id = Int32(truncatingIfNeeded: defaults.integer(forKey: Key.destinationID))
        return MIDIDestination(uniqueID: id, name: name)
    }

    /// Name of the chosen output when it is not connected.
    private var missingDestination: String? {
        guard let midi, !midi.isDestinationAvailable else { return nil }
        return midi.destination?.name
    }

    private func addOutputMenu(_ menu: NSMenu) {
        let submenu = NSMenu()
        let available = MIDIOutput.destinations()
        let current = midi?.destination
        let chosen = current?.resolved(in: available)
        let virtual = add(submenu, "Virtual port \"\(portName)\"", #selector(chooseOutput(_:)))
        virtual.state = current == nil ? .on : .off
        if !available.isEmpty || current != nil { submenu.addItem(.separator()) }
        for destination in available {
            let item = add(submenu, destination.name, #selector(chooseOutput(_:)))
            item.representedObject = destination
            item.state = destination == chosen ? .on : .off
        }
        if let current, chosen == nil {
            let item = add(submenu, "\(current.name) (not connected)", #selector(chooseOutput(_:)))
            item.representedObject = current
            item.state = .on
        }
        menu.addItem(withTitle: "MIDI output", action: nil, keyEquivalent: "").submenu = submenu
    }

    @objc private func chooseOutput(_ item: NSMenuItem) {
        let destination = item.representedObject as? MIDIDestination
        // Re-choosing the same output does not release latched controllers, even if it came back with a different identifier.
        guard MIDIDestination.changes(from: midi?.destination, to: destination,
                                      in: MIDIOutput.destinations()) else { return }
        releaseAll()
        midi?.destination = destination
        defaults.set(destination?.name, forKey: Key.destinationName)
        defaults.set(destination.map { Int($0.uniqueID) }, forKey: Key.destinationID)
        updateIcon()
    }

    private var version: String {
        // The bare binary carries no Info.plist.
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
    }

    @objc private func showAbout() {
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        let base: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: centered,
        ]
        let credits = NSMutableAttributedString(
            string: "Turns the Logitech R500 presenter into MIDI control messages.\n\n", attributes: base)
        var link = base
        link[.link] = URL(string: "https://noiseflooraudio.com")
        credits.append(NSAttributedString(string: "noiseflooraudio.com", attributes: link))
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: appName,
            .applicationVersion: version,
            .version: "",  // without the build number in parentheses
            .credits: credits,
        ])
    }

    /// Before switching remote or output: nothing may stay at 127.
    private func releaseAll() {
        router.releaseAll()
        scheduleDeadline()
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func addChoices(_ menu: NSMenu, _ name: String, _ values: [Int], selected: Int,
                            title: (Int) -> String, action: Selector) {
        let submenu = NSMenu()
        for value in values {
            let item = add(submenu, title(value), action)
            item.tag = value
            item.state = value == selected ? .on : .off
        }
        menu.addItem(withTitle: name, action: nil, keyEquivalent: "").submenu = submenu
    }

    @objc private func chooseWindow(_ item: NSMenuItem) {
        defaults.set(item.tag, forKey: Key.window)
        router.window = Double(item.tag) / 1000
        scheduleDeadline()
    }

    @objc private func chooseChannel(_ item: NSMenuItem) {
        router.setChannel(item.tag)
        scheduleDeadline()
        defaults.set(item.tag, forKey: Key.channel)
        updateIcon()
    }

    private func openAtLogin() {
        do { try SMAppService.mainApp.register() } catch { log("startup: \(error.localizedDescription)") }
        log("startup: \(SMAppService.mainApp.status == .enabled ? "enabled" : "not enabled")")
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: try service.register()
            }
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            NSAlert(error: error).runModal()
        }
    }

    @objc private func openPrivacy() {
        let url = "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
        NSWorkspace.shared.open(URL(string: url)!)
    }
}
