// Listens to the "NF R500s" port and prints each CC with its timestamp.
// Usage: swift scripts/midi-monitor.swift [seconds]
import CoreMIDI
import Foundation

let seconds = Double(CommandLine.arguments.dropFirst().first ?? "") ?? 600
func name(_ endpoint: MIDIEndpointRef) -> String {
    var value: Unmanaged<CFString>?
    MIDIObjectGetStringProperty(endpoint, kMIDIPropertyName, &value)
    return value?.takeRetainedValue() as String? ?? ""
}
var client = MIDIClientRef(), port = MIDIPortRef()
MIDIClientCreateWithBlock("monitor" as CFString, &client, nil)
MIDIInputPortCreateWithProtocol(client, "in" as CFString, ._1_0, &port) { list, _ in
    for packet in list.unsafeSequence() {
        // CoreMIDI merges consecutive messages into one packet: every word must be read.
        let words = UnsafeRawPointer(packet)
            .advanced(by: MemoryLayout<MIDIEventPacket>.offset(of: \MIDIEventPacket.words)!)
            .assumingMemoryBound(to: UInt32.self)
        var index = 0
        while index < Int(packet.pointee.wordCount) {
            let word = words[index]
            // Words each UMP message occupies, by type.
            index += [1, 1, 1, 2, 2, 4, 1, 1, 2, 2, 2, 3, 3, 4, 4, 4][Int(word >> 28)]
            guard word >> 28 == 2 else { continue }
            print(String(format: "%.3f  channel %d  CC%d = %d", ProcessInfo.processInfo.systemUptime,
                         (word >> 16 & 0xF) + 1, word >> 8 & 0x7F, word & 0x7F))
            fflush(stdout)
        }
    }
}
guard let source = (0..<MIDIGetNumberOfSources()).map(MIDIGetSource).first(where: { name($0) == "NF R500s" })
else { print("Port \"NF R500s\" does not exist: is the app open?"); exit(1) }
MIDIPortConnectSource(port, source, nil)
print("listening for \(Int(seconds)) s"); fflush(stdout)
RunLoop.main.run(until: Date().addingTimeInterval(seconds))
