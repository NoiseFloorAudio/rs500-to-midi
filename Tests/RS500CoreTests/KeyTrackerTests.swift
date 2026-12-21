import XCTest
@testable import RS500Core

final class KeyTrackerTests: XCTestCase {
    func testPageKeysAndArrowsMapToButtons() {
        var k = KeyTracker()
        XCTAssertEqual(k.update(usagePage: 7, usage: 0x4E, value: 1), .next)
        XCTAssertEqual(k.update(usagePage: 7, usage: 0x4B, value: 1), .back)
        XCTAssertEqual(k.update(usagePage: 7, usage: 0x4F, value: 1), .next)
        XCTAssertEqual(k.update(usagePage: 7, usage: 0x50, value: 1), .back)
    }

    func testOnlyThePressDownCounts() {
        var k = KeyTracker()
        XCTAssertEqual(k.update(usagePage: 7, usage: 0x4E, value: 1), .next)
        XCTAssertNil(k.update(usagePage: 7, usage: 0x4E, value: 1))
        XCTAssertNil(k.update(usagePage: 7, usage: 0x4E, value: 0))
        XCTAssertEqual(k.update(usagePage: 7, usage: 0x4E, value: 1), .next)
    }

    func testOtherUsagesAreIgnored() {
        var k = KeyTracker()
        XCTAssertNil(k.update(usagePage: 7, usage: 0x04, value: 1))
        XCTAssertNil(k.update(usagePage: 12, usage: 0x4E, value: 1))
    }

    func testResetForgetsHeldKeys() {
        var k = KeyTracker()
        _ = k.update(usagePage: 7, usage: 0x4E, value: 1)
        k.reset()
        XCTAssertEqual(k.update(usagePage: 7, usage: 0x4E, value: 1), .next)
    }
}
