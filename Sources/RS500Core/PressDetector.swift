import Foundation

/// How a button was pressed. Each gesture of each button has its own MIDI controller.
public enum PressGesture: CaseIterable, Sendable {
    case short, double, long
}

public enum PresenterButton: CaseIterable, Sendable {
    case next, back

    /// The one place that maps (button, gesture) to a MIDI controller number.
    ///   Forward: short CC1, double CC3, long CC5.   Back: short CC2, double CC4, long CC6.
    public func controller(for gesture: PressGesture) -> UInt8 {
        switch (self, gesture) {
        case (.next, .short): return 1
        case (.back, .short): return 2
        case (.next, .double): return 3
        case (.back, .double): return 4
        case (.next, .long): return 5
        case (.back, .long): return 6
        }
    }
}

public struct ControlChange: Equatable, Sendable {
    public let controller: UInt8
    public let value: UInt8
    public init(controller: UInt8, value: UInt8) {
        self.controller = controller
        self.value = value
    }
}

/// Distinguishes single press, double press and latch, and tracks the held button. The caller
/// supplies the time: `press` on each press and `expire` when `nextDeadline` passes; `holdDown` and
/// `holdUp` when the button is held and released.
public struct PressDetector {
    private enum State {
        case idle
        case pending(since: TimeInterval)
        case latched
        case released(at: TimeInterval)
        case held
        case consumed  // hold that only served to unlatch: says nothing on release
    }

    public var window: TimeInterval
    private var states: [PresenterButton: State] = [:]

    public init(window: TimeInterval) { self.window = window }

    public var nextDeadline: TimeInterval? {
        states.values.compactMap {
            if case .pending(let since) = $0 { return since + window }
            return nil
        }.min()
    }

    public func isLatched(_ button: PresenterButton) -> Bool {
        if case .latched = states[button] { return true }
        return false
    }

    public mutating func press(_ button: PresenterButton, at time: TimeInterval) -> [ControlChange] {
        var out = expire(at: time)
        let double = button.controller(for: .double)
        switch states[button] ?? .idle {
        case .idle:
            states[button] = .pending(since: time)
        case .pending:
            states[button] = .latched
            out.append(ControlChange(controller: double, value: 127))
        case .latched:
            states[button] = .released(at: time)
            out.append(ControlChange(controller: double, value: 0))
        case .released(let at):
            // The second press of a double press, on release, does not count as a new press.
            states[button] = time - at < window ? .idle : .pending(since: time)
        // A tap while the button is recorded as held proves the end of the hold was lost.
        case .held:
            states[button] = .idle
            out.append(ControlChange(controller: button.controller(for: .long), value: 0))
        case .consumed:
            states[button] = .pending(since: time)
        }
        return out
    }

    /// The button is held: 127 until released. If it was latched, 0.
    public mutating func holdDown(_ button: PresenterButton, at time: TimeInterval) -> [ControlChange] {
        var out = expire(at: time)
        let short = button.controller(for: .short)
        let long = button.controller(for: .long)
        switch states[button] ?? .idle {
        case .pending:
            // The press that was waiting for a partner goes out first, complete.
            out += [ControlChange(controller: short, value: 127), ControlChange(controller: short, value: 0)]
            fallthrough
        case .idle, .released:
            states[button] = .held
            out.append(ControlChange(controller: long, value: 127))
        case .latched:
            // Unlatches the double-press controller; no long-press message.
            states[button] = .consumed
            out.append(ControlChange(controller: button.controller(for: .double), value: 0))
        case .held, .consumed:
            break
        }
        return out
    }

    public mutating func holdUp(_ button: PresenterButton) -> [ControlChange] {
        switch states[button] ?? .idle {
        case .held:
            states[button] = .idle
            return [ControlChange(controller: button.controller(for: .long), value: 0)]
        case .consumed:
            states[button] = .idle
            return []
        case .idle, .pending, .latched, .released:
            return []
        }
    }

    public mutating func expire(at time: TimeInterval) -> [ControlChange] {
        var out: [ControlChange] = []
        for button in PresenterButton.allCases {
            if case .pending(let since) = states[button], time >= since + window {
                states[button] = .idle
                let short = button.controller(for: .short)
                out.append(ControlChange(controller: short, value: 127))
                out.append(ControlChange(controller: short, value: 0))
            }
        }
        return out
    }

    /// On quit: turns off whatever is at 127 and forgets what is pending.
    public mutating func releaseAll() -> [ControlChange] {
        var out: [ControlChange] = []
        for button in PresenterButton.allCases {
            switch states[button] {
            case .latched: out.append(ControlChange(controller: button.controller(for: .double), value: 0))
            case .held: out.append(ControlChange(controller: button.controller(for: .long), value: 0))
            default: break
            }
        }
        states = [:]
        return out
    }
}
