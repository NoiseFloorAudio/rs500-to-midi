import CoreMIDI
import Foundation

/// MIDI output: the virtual port other apps see or, if chosen, an external destination.
/// It is one or the other, so nothing arrives twice.
public final class MIDIOutput {
    private var client = MIDIClientRef()
    private var port = MIDIPortRef()
    public private(set) var source = MIDIEndpointRef()
    public private(set) var uniqueID: Int32 = 0

    /// `nil`: the virtual port.
    public var destination: MIDIDestination?
    /// Called on the main thread when ports appear or disappear.
    public var onSetupChange: (() -> Void)?

    /// `uniqueID`: the one from last time, so apps recognise the port.
    public init?(name: String, uniqueID previous: Int32?) {
        let notify: MIDINotifyBlock = { [weak self] message in
            guard message.pointee.messageID == .msgSetupChanged else { return }
            DispatchQueue.main.async { self?.onSetupChange?() }
        }
        guard MIDIClientCreateWithBlock(name as CFString, &client, notify) == noErr else { return nil }
        guard MIDISourceCreateWithProtocol(client, name as CFString, ._1_0, &source) == noErr,
              MIDIOutputPortCreate(client, "output" as CFString, &port) == noErr else {
            MIDIClientDispose(client)
            return nil
        }
        if let previous {
            MIDIObjectSetIntegerProperty(source, kMIDIPropertyUniqueID, previous)
        }
        MIDIObjectGetIntegerProperty(source, kMIDIPropertyUniqueID, &uniqueID)
    }

    public static func destinations() -> [MIDIDestination] {
        endpoints().map(\.destination)
    }

    private static func endpoints() -> [(destination: MIDIDestination, endpoint: MIDIEndpointRef)] {
        (0..<MIDIGetNumberOfDestinations()).compactMap { index in
            let endpoint = MIDIGetDestination(index)
            var id: Int32 = 0
            var name: Unmanaged<CFString>?
            guard endpoint != 0,
                  MIDIObjectGetIntegerProperty(endpoint, kMIDIPropertyUniqueID, &id) == noErr,
                  MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &name) == noErr,
                  let name else { return nil }
            return (MIDIDestination(uniqueID: id, name: name.takeRetainedValue() as String), endpoint)
        }
    }

    private func chosenEndpoint() -> MIDIEndpointRef? {
        let available = Self.endpoints()
        guard let found = destination?.resolved(in: available.map(\.destination)) else { return nil }
        return available.first { $0.destination == found }?.endpoint
    }

    public var isDestinationAvailable: Bool {
        destination == nil || chosenEndpoint() != nil
    }

    /// If the chosen destination is missing, the message is dropped: it is not sent anywhere else.
    public func send(_ changes: [ControlChange], channel: Int) {
        let endpoint = chosenEndpoint()
        for change in changes {
            var list = MIDIEventList()
            let packet = MIDIEventListInit(&list, ._1_0)
            var word = change.umpWord(channel: channel)
            _ = MIDIEventListAdd(&list, MemoryLayout<MIDIEventList>.size, packet, 0, 1, &word)
            if destination == nil {
                MIDIReceivedEventList(source, &list)
            } else if let endpoint {
                MIDISendEventList(port, endpoint, &list)
            }
        }
    }

    public func close() {
        guard source != 0 else { return }
        MIDIEndpointDispose(source)
        MIDIClientDispose(client)
        source = 0
    }

    deinit { close() }
}
