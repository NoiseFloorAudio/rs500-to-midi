import XCTest
@testable import RS500Core

final class InstanceLockTests: XCTestCase {
    private var path = ""

    override func setUp() {
        path = NSTemporaryDirectory() + "rs500-lock-" + UUID().uuidString
    }

    override func tearDown() {
        try? FileManager.default.removeItem(atPath: path)
    }

    func testSecondHolderIsRefused() {
        let first = InstanceLock(path: path)
        XCTAssertNotNil(first)
        XCTAssertNil(InstanceLock(path: path))
        withExtendedLifetime(first) {}
    }

    func testLockIsFreedWithItsHolder() {
        var first = InstanceLock(path: path)
        XCTAssertNotNil(first)
        first = nil
        XCTAssertNotNil(InstanceLock(path: path))
    }

    func testMissingDirectoryIsRefused() {
        XCTAssertNil(InstanceLock(path: path + "/nope/lock"))
    }
}
