import XCTest
@testable import RS500Core

final class MIDIDestinationTests: XCTestCase {
    private let saved = MIDIDestination(uniqueID: 7, name: "Desk")

    func testFoundByIdentifierEvenIfRenamed() {
        let list = [MIDIDestination(uniqueID: 1, name: "Desk"), MIDIDestination(uniqueID: 7, name: "Desk 2")]
        XCTAssertEqual(saved.resolved(in: list), list[1])
    }

    func testFoundByNameWhenTheIdentifierChangedAndOnlyOneMatches() {
        let list = [MIDIDestination(uniqueID: 9, name: "Desk"), MIDIDestination(uniqueID: 3, name: "Other")]
        XCTAssertEqual(saved.resolved(in: list), list[0])
    }

    func testTwoWithTheSameNameAreNotGuessed() {
        let list = [MIDIDestination(uniqueID: 9, name: "Desk"), MIDIDestination(uniqueID: 10, name: "Desk")]
        XCTAssertNil(saved.resolved(in: list))
    }

    /// The same port, returned with another identifier, is not a change of output.
    func testRepickingTheSameOutputIsNotAChange() {
        let back = MIDIDestination(uniqueID: 9, name: "Desk")
        XCTAssertFalse(MIDIDestination.changes(from: saved, to: back, in: [back]))
        XCTAssertFalse(MIDIDestination.changes(from: saved, to: saved, in: []))
        XCTAssertFalse(MIDIDestination.changes(from: nil, to: nil, in: [back]))
    }

    func testChoosingAnotherOutputIsAChange() {
        let other = MIDIDestination(uniqueID: 3, name: "Other")
        XCTAssertTrue(MIDIDestination.changes(from: saved, to: other, in: [other]))
        XCTAssertTrue(MIDIDestination.changes(from: saved, to: nil, in: []))
        XCTAssertTrue(MIDIDestination.changes(from: nil, to: other, in: [other]))
    }

    func testAbsent() {
        XCTAssertNil(saved.resolved(in: [MIDIDestination(uniqueID: 3, name: "Other")]))
    }
}
