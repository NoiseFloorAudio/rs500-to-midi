import Foundation

/// The detector plus the output MIDI channel. A latch is always turned off
/// on the channel it was turned on.
public struct PressRouter {
    public typealias Sink = (_ changes: [ControlChange], _ channel: Int) -> Void

    public private(set) var channel: Int
    private var detector: PressDetector
    private let sink: Sink

    public init(window: TimeInterval, channel: Int, send: @escaping Sink) {
        detector = PressDetector(window: window)
        self.channel = channel
        sink = send
    }

    public var window: TimeInterval {
        get { detector.window }
        set { detector.window = newValue }
    }

    public var nextDeadline: TimeInterval? { detector.nextDeadline }

    public var isAnyLatched: Bool { PresenterButton.allCases.contains(where: detector.isLatched) }

    public mutating func press(_ button: PresenterButton, at time: TimeInterval) {
        emit(detector.press(button, at: time))
    }

    public mutating func holdDown(_ button: PresenterButton, at time: TimeInterval) {
        emit(detector.holdDown(button, at: time))
    }

    public mutating func holdUp(_ button: PresenterButton) {
        emit(detector.holdUp(button))
    }

    public mutating func expire(at time: TimeInterval) {
        emit(detector.expire(at: time))
    }

    public mutating func setChannel(_ new: Int) {
        guard new != channel else { return }
        releaseAll()
        channel = new
    }

    public mutating func releaseAll() {
        emit(detector.releaseAll())
    }

    private func emit(_ changes: [ControlChange]) {
        if !changes.isEmpty { sink(changes, channel) }
    }
}
