import XCTest
@testable import RS500Core

final class PresenterHealthTests: XCTestCase {
    private func action(_ permitted: Bool, _ isOpen: Bool, _ hasDevice: Bool) -> PresenterHealth.Action {
        PresenterHealth.action(permitted: permitted, isOpen: isOpen, hasDevice: hasDevice)
    }

    func testOpensOrRetriesWhilePermittedButClosed() {
        XCTAssertEqual(action(true, false, false), .open)
        XCTAssertEqual(action(true, false, true), .open)
    }

    func testReappliesTheMuteWhileADeviceIsPresent() {
        XCTAssertEqual(action(true, true, true), .mute)
    }

    func testNothingToDoWithoutADevice() {
        XCTAssertEqual(action(true, true, false), .idle)
    }

    func testRevokedPermissionGivesTheKeysBack() {
        XCTAssertEqual(action(false, true, true), .release)
        XCTAssertEqual(action(false, true, false), .release)
    }

    func testWaitsForPermissionWithoutTouchingAnything() {
        XCTAssertEqual(action(false, false, true), .idle)
    }
}
