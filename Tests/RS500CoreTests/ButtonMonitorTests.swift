import XCTest
@testable import RS500Core

final class ButtonMonitorTests: XCTestCase {
    private func cc(_ controller: UInt8, _ value: UInt8) -> ControlChange {
        ControlChange(controller: controller, value: value)
    }

    func testStartsIdle() {
        let monitor = ButtonMonitor()
        for controller in UInt8(1)...6 {
            XCTAssertEqual(monitor.level(of: controller), 0)
            XCTAssertFalse(monitor.isLit(controller, at: 0))
        }
        XCTAssertNil(monitor.nextExpiry)
    }

    func testRiseStaysLitUntilRelease() {
        var monitor = ButtonMonitor()
        monitor.record([cc(1, 127)], at: 10)
        XCTAssertEqual(monitor.level(of: 1), 127)
        XCTAssertTrue(monitor.isLit(1, at: 500))
        XCTAssertFalse(monitor.isLit(2, at: 500))
        XCTAssertNil(monitor.nextExpiry)  // nothing to expire: the level itself holds it
        monitor.record([cc(1, 0)], at: 20)
        XCTAssertEqual(monitor.level(of: 1), 0)
        XCTAssertFalse(monitor.isLit(1, at: 20))  // a late release does not flash
    }

    func testPulseInOneBatchFlashesBriefly() {
        var monitor = ButtonMonitor()
        monitor.record([cc(2, 127), cc(2, 0)], at: 5)
        XCTAssertEqual(monitor.level(of: 2), 0)
        XCTAssertTrue(monitor.isLit(2, at: 5.1))
        XCTAssertFalse(monitor.isLit(2, at: 5 + ButtonMonitor.pulseDuration))
        XCTAssertEqual(monitor.nextExpiry, 5 + ButtonMonitor.pulseDuration)
    }

    func testExpiredPulseHasNoDeadline() {
        var monitor = ButtonMonitor()
        monitor.record([cc(1, 127), cc(1, 0)], at: 5)
        monitor.expire(at: 5 + ButtonMonitor.pulseDuration)
        XCTAssertNil(monitor.nextExpiry)
    }

    func testIgnoresOtherControllers() {
        var monitor = ButtonMonitor()
        monitor.record([cc(7, 127)], at: 1)
        for controller in UInt8(1)...6 { XCTAssertEqual(monitor.level(of: controller), 0) }
        XCTAssertEqual(monitor.level(of: 7), 127, "any controller is tracked; the menu asks only for its six")
    }

    func testResetClearsEverything() {
        var monitor = ButtonMonitor()
        monitor.record([cc(1, 127)], at: 1)
        monitor.record([cc(2, 127), cc(2, 0)], at: 1)
        monitor.reset()
        for controller in UInt8(1)...6 {
            XCTAssertEqual(monitor.level(of: controller), 0)
            XCTAssertFalse(monitor.isLit(controller, at: 1.05))
        }
        XCTAssertNil(monitor.nextExpiry)
    }

    func testEachControllerOfAButtonIsTrackedApart() {
        var monitor = ButtonMonitor()
        monitor.record([cc(3, 127)], at: 1)                  // forward double latched
        monitor.record([cc(5, 127), cc(5, 0)], at: 2)        // forward long flash
        XCTAssertTrue(monitor.isLit(3, at: 100))
        XCTAssertFalse(monitor.isLit(1, at: 2.1))
        XCTAssertFalse(monitor.isLit(4, at: 2.1))
        XCTAssertTrue(monitor.isLit(5, at: 2.1))
        XCTAssertFalse(monitor.isLit(5, at: 2 + ButtonMonitor.pulseDuration))
    }
}
