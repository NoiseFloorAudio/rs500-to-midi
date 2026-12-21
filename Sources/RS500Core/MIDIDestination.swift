/// External MIDI output port that can be sent to instead of the virtual one.
public struct MIDIDestination: Equatable, Sendable {
    public let uniqueID: Int32
    public let name: String

    public init(uniqueID: Int32, name: String) {
        self.uniqueID = uniqueID
        self.name = name
    }

    /// Whether choosing `choice` changes the output; `nil` is the virtual port.
    public static func changes(from current: MIDIDestination?, to choice: MIDIDestination?,
                               in list: [MIDIDestination]) -> Bool {
        choice != (current?.resolved(in: list) ?? current)
    }

    /// The saved one, among those present now: by identifier; if it came back with another one,
    /// by name, and only when no two share the same name.
    public func resolved(in list: [MIDIDestination]) -> MIDIDestination? {
        if let same = list.first(where: { $0.uniqueID == uniqueID }) { return same }
        let named = list.filter { $0.name == name }
        return named.count == 1 ? named[0] : nil
    }
}
