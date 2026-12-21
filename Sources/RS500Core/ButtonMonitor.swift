import Foundation

/// Tracks what each MIDI controller is doing, for the live rows in the menu.
///
/// It is fed with the same control changes that go out to MIDI. A controller is "lit" while its
/// value is above 0 (held or latched), or briefly after a single press: that press emits 127 and 0
/// in the same batch, so without a short flash it would never be visible.
public struct ButtonMonitor: Sendable {
    /// How long a single press stays lit after it happened, in seconds.
    public static let pulseDuration: TimeInterval = 0.3

    private var levels: [UInt8: UInt8] = [:]
    private var pulseUntil: [UInt8: TimeInterval] = [:]

    public init() {}

    public func level(of controller: UInt8) -> UInt8 {
        levels[controller] ?? 0
    }

    public func isLit(_ controller: UInt8, at time: TimeInterval) -> Bool {
        if level(of: controller) > 0 { return true }
        if let until = pulseUntil[controller] { return time < until }
        return false
    }

    /// The moment a flash ends, or nil if no flash is pending (so no timer is needed).
    public var nextExpiry: TimeInterval? {
        pulseUntil.values.min()
    }

    public mutating func record(_ changes: [ControlChange], at time: TimeInterval) {
        var rose = Set<UInt8>()
        for change in changes {
            let controller = change.controller
            if change.value > 0 {
                rose.insert(controller)
                levels[controller] = change.value
            } else {
                levels[controller] = 0
                if rose.remove(controller) != nil { pulseUntil[controller] = time + Self.pulseDuration }
            }
        }
    }

    /// Drops the flashes that have ended by `time`.
    public mutating func expire(at time: TimeInterval) {
        pulseUntil = pulseUntil.filter { $0.value > time }
    }

    public mutating func reset() {
        levels = [:]
        pulseUntil = [:]
    }
}
