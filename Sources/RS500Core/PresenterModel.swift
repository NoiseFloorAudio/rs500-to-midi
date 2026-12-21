/// The known R500 connections. Only these products are intercepted.
public enum PresenterModel: String, CaseIterable, Sendable {
    case bluetooth, receiver

    public static let vendorID = 0x046d

    public var productIDs: [Int] {
        switch self {
        case .bluetooth: return [0xb505]
        // Published candidate for the USB receiver, not measured here yet.
        // Not 0xc53e: that is the Spotlight's receiver.
        case .receiver: return [0xc540]
        }
    }

    /// HID++ device index: 0xFF on a direct connection, 1 behind its receiver.
    public var deviceIndex: UInt8 { self == .bluetooth ? 0xFF : 0x01 }

    /// The receiver stays enumerated when the remote powers off or returns: the diversion is lost without notice.
    public var canLoseDiversionUnnoticed: Bool { self == .receiver }

    /// What can be claimed when seen: for the receiver we only know whether it is plugged in.
    public func availability(detected: Bool) -> String {
        switch self {
        case .bluetooth: return detected ? "detected" : "not detected"
        case .receiver: return detected ? "receiver plugged in" : "receiver not plugged in"
        }
    }

    /// Menu header while the keys are blocked, depending on what is connected.
    public static func interceptedText(connected: Set<PresenterModel>) -> String {
        connected == [.receiver] ? "USB receiver intercepted" : "Remote intercepted"
    }

    public var name: String {
        self == .bluetooth ? "R500 over Bluetooth" : "R500 over USB receiver"
    }

    public init?(productID: Int) {
        guard let model = Self.allCases.first(where: { $0.productIDs.contains(productID) }) else { return nil }
        self = model
    }

    /// With no selection ("Automatic") all of them are listened to.
    public static func productIDs(selected: PresenterModel?) -> [Int] {
        selected?.productIDs ?? allCases.flatMap(\.productIDs)
    }
}
