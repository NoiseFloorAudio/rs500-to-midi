import CoreMIDI
import XCTest
@testable import RS500Core

final class MIDIOutputTests: XCTestCase {
    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: [UInt32] = []
        var words: [UInt32] { lock.withLock { stored } }
        func add(_ word: UInt32) { lock.withLock { stored.append(word) } }
        /// CoreMIDI may merge several messages into one packet and the system sends its own SysEx
        /// (MIDI-CI) to new destinations: only channel messages (type 2) count.
        func addAll(_ list: UnsafePointer<MIDIEventList>) {
            for packet in list.unsafeSequence() {
                var skip = 0
                for word in packet.words() {
                    if skip > 0 { skip -= 1; continue }
                    switch word >> 28 {
                    case 2: add(word)
                    case 3, 4: skip = 1
                    case 5: skip = 3
                    default: break
                    }
                }
            }
        }
    }

    func testVirtualSourceDeliversControlChangesInOrder() throws {
        let output = try XCTUnwrap(MIDIOutput(name: "RS500 test \(getpid())", uniqueID: nil))
        var client = MIDIClientRef(), port = MIDIPortRef()
        XCTAssertEqual(MIDIClientCreateWithBlock("RS500 test client" as CFString, &client, nil), noErr)
        defer { MIDIClientDispose(client) }
        let box = Box()
        let done = expectation(description: "two messages")
        XCTAssertEqual(MIDIInputPortCreateWithProtocol(client, "in" as CFString, ._1_0, &port, { list, _ in
            for packet in list.unsafeSequence() {
                for word in packet.words() { box.add(word) }
            }
            if box.words.count == 2 { done.fulfill() }
        }), noErr)
        XCTAssertEqual(MIDIPortConnectSource(port, output.source, nil), noErr)

        output.send([ControlChange(controller: 1, value: 127), ControlChange(controller: 1, value: 0)], channel: 1)

        wait(for: [done], timeout: 2)
        XCTAssertEqual(box.words, [0x20B0_017F, 0x20B0_0100])
    }

    func testUniqueIDIsKeptWhenGiven() throws {
        let first = try XCTUnwrap(MIDIOutput(name: "RS500 id \(getpid())", uniqueID: nil))
        let id = first.uniqueID
        XCTAssertNotEqual(id, 0)
        first.close()
        let second = try XCTUnwrap(MIDIOutput(name: "RS500 id \(getpid())", uniqueID: id))
        XCTAssertEqual(second.uniqueID, id)
    }

    private func words(at port: inout MIDIEndpointRef, client: MIDIClientRef, into box: Box) -> OSStatus {
        MIDIDestinationCreateWithProtocol(client, "RS500 destination \(getpid())" as CFString, ._1_0, &port) { list, _ in
            box.addAll(list)
        }
    }

    /// Whatever comes out of the virtual port "NF R500s".
    private func listen(to output: MIDIOutput, client: MIDIClientRef, into box: Box) {
        var port = MIDIPortRef()
        XCTAssertEqual(MIDIInputPortCreateWithProtocol(client, "in" as CFString, ._1_0, &port, { list, _ in
            box.addAll(list)
        }), noErr)
        XCTAssertEqual(MIDIPortConnectSource(port, output.source, nil), noErr)
    }

    private func wait(_ seconds: TimeInterval = 0.3) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    func testChosenDestinationReceivesAndTheVirtualPortStaysSilent() throws {
        let output = try XCTUnwrap(MIDIOutput(name: "RS500 output \(getpid())", uniqueID: nil))
        var client = MIDIClientRef(), endpoint = MIDIEndpointRef()
        XCTAssertEqual(MIDIClientCreateWithBlock("RS500 test destination" as CFString, &client, nil), noErr)
        defer { MIDIClientDispose(client) }
        let received = Box(), virtual = Box()
        XCTAssertEqual(words(at: &endpoint, client: client, into: received), noErr)
        listen(to: output, client: client, into: virtual)
        var id: Int32 = 0
        MIDIObjectGetIntegerProperty(endpoint, kMIDIPropertyUniqueID, &id)

        output.destination = try XCTUnwrap(MIDIOutput.destinations().first { $0.uniqueID == id })
        XCTAssertTrue(output.isDestinationAvailable)
        output.send([ControlChange(controller: 1, value: 127), ControlChange(controller: 1, value: 0)], channel: 1)
        wait()

        XCTAssertEqual(received.words, [0x20B0_017F, 0x20B0_0100])
        XCTAssertEqual(virtual.words, [])
    }

    func testMissingDestinationDropsInsteadOfUsingAnotherOutput() throws {
        let output = try XCTUnwrap(MIDIOutput(name: "RS500 absent \(getpid())", uniqueID: nil))
        var client = MIDIClientRef()
        XCTAssertEqual(MIDIClientCreateWithBlock("RS500 test absent" as CFString, &client, nil), noErr)
        defer { MIDIClientDispose(client) }
        let virtual = Box()
        listen(to: output, client: client, into: virtual)

        output.destination = MIDIDestination(uniqueID: 12345, name: "does not exist \(getpid())")
        XCTAssertFalse(output.isDestinationAvailable)
        output.send([ControlChange(controller: 1, value: 127)], channel: 1)
        wait()
        XCTAssertEqual(virtual.words, [])

        output.destination = nil
        XCTAssertTrue(output.isDestinationAvailable)
        output.send([ControlChange(controller: 1, value: 0)], channel: 1)
        wait()
        XCTAssertEqual(virtual.words, [0x20B0_0100])
    }
}
