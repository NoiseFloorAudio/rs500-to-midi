import Foundation

public enum HoldEvent: Equatable, Sendable {
    case down(PresenterButton), up(PresenterButton)
}

/// The R500's HID++ 2.0 channel, through which it reports that a button is being held.
///
/// Holding sends no key. The presenter must be asked to divert the long press of each
/// button (feature 0x1b04, temporary diversion: lost on reconnect); it then reports when the hold
/// starts and when it ends. This type only builds and parses reports; the caller sends them.
public struct HoldChannel {
    public static let reportID: UInt8 = 0x11
    private static let length = 20
    private static let softwareID: UInt8 = 0x0A
    private static let divert: UInt8 = 0x03    // divert, temporary
    private static let undivert: UInt8 = 0x02  // undo
    /// Long press of each button, measured on the presenter.
    private static let buttons: [(cid: UInt8, button: PresenterButton)] = [(0xDA, .next), (0xDC, .back)]

    private var featureIndex: UInt8?
    private var undoIndex: UInt8?  // survives reset(): quitting right after wake-up still undoes the diversion
    private var confirmed: Set<UInt8> = []
    private var down: Set<UInt8> = []

    private let deviceIndex: UInt8

    public init(deviceIndex: UInt8 = 0xFF) {
        self.deviceIndex = deviceIndex
    }

    /// The presenter has confirmed it diverts both buttons.
    public var isReady: Bool { Self.buttons.allSatisfy { confirmed.contains($0.cid) } }

    /// What is still to be requested from the presenter. Empty when ready.
    public var pendingRequests: [[UInt8]] {
        guard let index = featureIndex else {
            return [request(0x00, function: 0, [0x1B, 0x04])]  // where is feature 0x1b04?
        }
        return Self.buttons.filter { !confirmed.contains($0.cid) }.map {
            setReporting(index, $0.cid, Self.divert)
        }
    }

    /// Returns the buttons to their normal state.
    public var undoRequests: [[UInt8]] {
        guard let index = undoIndex else { return [] }
        return Self.buttons.map { setReporting(index, $0.cid, Self.undivert) }
    }

    public mutating func receive(_ report: [UInt8]) -> (send: [[UInt8]], events: [HoldEvent]) {
        guard report.count >= 7, report[0] == Self.reportID, report[1] == deviceIndex else { return ([], []) }
        let (feature, function) = (report[2], report[3])
        if feature == 0x00, function == Self.softwareID {
            guard featureIndex == nil, report[4] != 0 else { return ([], []) }
            featureIndex = report[4]
            undoIndex = report[4]
            return (pendingRequests, [])
        }
        // Error reply to one of our requests: the index is invalid. It is asked again at the next periodic recheck.
        if feature == 0xFF, function == featureIndex, report[4] & 0x0F == Self.softwareID {
            let events = reset()
            undoIndex = nil
            return ([], events)
        }
        guard feature == featureIndex else { return ([], []) }
        if function == 3 << 4 | Self.softwareID {
            if report[6] & 0x01 != 0 { confirmed.insert(report[5]) }
            return ([], [])
        }
        guard function == 0x00 else { return ([], []) }
        // Diverted-buttons notification: up to four identifiers, those currently held.
        let held = stride(from: 4, to: min(report.count - 1, 12), by: 2).reduce(into: Set<UInt8>()) {
            if report[$1] == 0 { $0.insert(report[$1 + 1]) }
        }
        return ([], update(held))
    }

    /// Requests the diversion again without releasing whatever is held.
    public mutating func unconfirm() { confirmed = [] }

    /// The presenter is gone (or the Mac slept): releases what is held and forgets the diversion.
    public mutating func reset() -> [HoldEvent] {
        let events = update([])
        featureIndex = nil
        confirmed = []
        return events
    }

    /// A normal key from that button proves it is no longer held: its release notification was lost.
    public mutating func forget(_ button: PresenterButton) {
        for entry in Self.buttons where entry.button == button { down.remove(entry.cid) }
    }

    private mutating func update(_ held: Set<UInt8>) -> [HoldEvent] {
        let ups = Self.buttons.filter { down.contains($0.cid) && !held.contains($0.cid) }
        let downs = Self.buttons.filter { !down.contains($0.cid) && held.contains($0.cid) }
        down = held
        return ups.map { .up($0.button) } + downs.map { .down($0.button) }
    }

    private func setReporting(_ index: UInt8, _ cid: UInt8, _ flags: UInt8) -> [UInt8] {
        request(index, function: 3, [0x00, cid, flags])
    }

    private func request(_ feature: UInt8, function: UInt8, _ parameters: [UInt8]) -> [UInt8] {
        let bytes = [Self.reportID, deviceIndex, feature, function << 4 | Self.softwareID] + parameters
        return bytes + Array(repeating: 0, count: Self.length - bytes.count)
    }
}
