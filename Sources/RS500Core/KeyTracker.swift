/// Translates the presenter's raw HID values into presses (falling edge only).
public struct KeyTracker {
    private static let keyboardPage: UInt32 = 0x07
    private static let buttons: [UInt32: PresenterButton] = [
        0x4E: .next, 0x4F: .next,  // Page Down, right arrow
        0x4B: .back, 0x50: .back,  // Page Up, left arrow
    ]
    private var held: Set<UInt32> = []

    public init() {}

    public mutating func update(usagePage: UInt32, usage: UInt32, value: Int) -> PresenterButton? {
        guard usagePage == Self.keyboardPage, let button = Self.buttons[usage] else { return nil }
        if value == 0 {
            held.remove(usage)
            return nil
        }
        return held.insert(usage).inserted ? button : nil
    }

    public mutating func reset() { held = [] }
}
