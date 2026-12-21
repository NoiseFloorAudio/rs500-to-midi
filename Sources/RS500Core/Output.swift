/// `UserKeyMapping` that mutes every key of the keyboard it is applied to.
public enum KeyMapping {
    private static let page: UInt64 = 0x7_0000_0000
    public static var disableAll: [[String: UInt64]] {
        (0x04...0xE7).map {
            ["HIDKeyboardModifierMappingSrc": page | UInt64($0),
             "HIDKeyboardModifierMappingDst": page]
        }
    }

    /// `true` if the mapping read from the system is still the one that leaves the keyboard muted.
    public static func isDisabled(_ current: [[String: UInt64]]?) -> Bool {
        guard let current else { return false }
        return Set(current) == Set(disableAll)
    }

    /// An HID service of the presenter, as seen from the event system.
    public struct Service {
        let product: Int
        let isKeyboard: Bool
        let isMuted: Bool

        public init(product: Int, isKeyboard: Bool, isMuted: Bool) {
            self.product = product
            self.isKeyboard = isKeyboard
            self.isMuted = isMuted
        }
    }

    /// Everything is muted only if every connected keyboard (one PID per keyboard) already has
    /// its own keyboard service and no service is left unmuted.
    public static func coversAll(keyboards: [Int], services: [Service]) -> Bool {
        !services.isEmpty
            && services.allSatisfy(\.isMuted)
            && Set(keyboards).allSatisfy { product in
                services.filter { $0.isKeyboard && $0.product == product }.count
                    >= keyboards.filter { $0 == product }.count
            }
    }
}

extension ControlChange {
    /// MIDI 1.0 message in a UMP packet (group 0). Channel ranges from 1 to 16.
    public func umpWord(channel: Int) -> UInt32 {
        let ch = UInt32(min(max(channel, 1), 16) - 1)
        return 0x20B0_0000 | (ch << 16) | (UInt32(controller) << 8) | UInt32(value)
    }
}
