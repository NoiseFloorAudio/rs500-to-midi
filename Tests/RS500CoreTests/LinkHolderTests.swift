import XCTest
@testable import RS500Core

/// Behaves like `IOHIDManager`: after a failure or a close it is no longer usable.
private final class FakeLink: HIDLink {
    let result: Int32
    private(set) var opens = 0
    private(set) var closes = 0
    init(_ result: Int32) { self.result = result }
    func open() -> Int32 { opens += 1; return result }
    func close() { closes += 1 }
}

final class LinkHolderTests: XCTestCase {
    private var made: [FakeLink] = []

    private func holder(results: [Int32]) -> LinkHolder<FakeLink> {
        var pending = results
        return LinkHolder {
            let link = FakeLink(pending.removeFirst())
            self.made.append(link)
            return link
        }
    }

    func testFailedOpenIsDiscardedAndTheRetryUsesANewLink() {
        let holder = holder(results: [-5, 0])
        XCTAssertEqual(holder.open(), -5)
        XCTAssertFalse(holder.isOpen)
        XCTAssertEqual(made[0].closes, 1)

        XCTAssertEqual(holder.open(), 0)
        XCTAssertTrue(holder.isOpen)
        XCTAssertEqual(made.count, 2)
        XCTAssertEqual(made[0].opens, 1)
    }

    func testReopenAfterCloseUsesANewLink() {
        let holder = holder(results: [0, 0])
        _ = holder.open()
        holder.close()
        XCTAssertFalse(holder.isOpen)
        XCTAssertEqual(made[0].closes, 1)

        _ = holder.open()
        XCTAssertTrue(holder.isOpen)
        XCTAssertEqual(made.count, 2)
        XCTAssertEqual(made[0].opens, 1)
    }

    func testOpeningTwiceOrClosingWhenClosedDoesNothing() {
        let holder = holder(results: [0])
        holder.close()
        _ = holder.open()
        XCTAssertEqual(holder.open(), 0)
        XCTAssertEqual(made.count, 1)
        XCTAssertEqual(made[0].opens, 1)
        XCTAssertEqual(made[0].closes, 0)
    }
}
