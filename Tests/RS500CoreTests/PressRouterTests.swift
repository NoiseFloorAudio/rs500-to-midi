import XCTest
@testable import RS500Core

final class PressRouterTests: XCTestCase {
    private struct Sent: Equatable {
        let channel: Int
        let controller: UInt8
        let value: UInt8
    }

    private var sent: [Sent] = []
    private var calls = 0

    private func makeRouter(channel: Int = 1) -> PressRouter {
        PressRouter(window: 0.3, channel: channel) { [unowned self] changes, channel in
            calls += 1
            sent += changes.map { Sent(channel: channel, controller: $0.controller, value: $0.value) }
        }
    }

    private func latch(_ router: inout PressRouter, _ button: PresenterButton) {
        router.press(button, at: 0)
        router.press(button, at: 0.1)
    }

    func testSinglePressGoesOutOnTheChannelAfterTheWindow() {
        var router = makeRouter(channel: 3)
        router.press(.next, at: 10)
        XCTAssertEqual(calls, 0, "nothing to send yet: the sink is not called")
        XCTAssertEqual(router.nextDeadline, 10.3)
        router.expire(at: 10.3)
        XCTAssertEqual(sent, [Sent(channel: 3, controller: 1, value: 127),
                              Sent(channel: 3, controller: 1, value: 0)])
    }

    func testChannelChangeReleasesLatchedOnTheOldChannel() {
        var router = makeRouter(channel: 1)
        latch(&router, .next)
        sent = []
        router.setChannel(2)
        XCTAssertEqual(sent, [Sent(channel: 1, controller: 3, value: 0)])
        XCTAssertEqual(router.channel, 2)
        XCTAssertFalse(router.isAnyLatched)
    }

    func testSameChannelKeepsTheLatch() {
        var router = makeRouter(channel: 1)
        latch(&router, .back)
        sent = []
        router.setChannel(1)
        XCTAssertEqual(sent, [])
        XCTAssertTrue(router.isAnyLatched)
    }

    func testReleaseAllSendsOffForEveryLatch() {
        var router = makeRouter()
        latch(&router, .next)
        latch(&router, .back)
        sent = []
        router.releaseAll()
        XCTAssertEqual(sent, [Sent(channel: 1, controller: 3, value: 0),
                              Sent(channel: 1, controller: 4, value: 0)])
    }

    func testWindowCanBeChanged() {
        var router = makeRouter()
        router.window = 0.5
        router.press(.next, at: 1)
        XCTAssertEqual(router.window, 0.5)
        XCTAssertEqual(router.nextDeadline, 1.5)
    }
}

final class PressRouterHoldTests: XCTestCase {
    func testHoldGoesOutOnTheChannelAndChangingItReleases() {
        var sent: [String] = []
        var router = PressRouter(window: 0.3, channel: 2) { changes, channel in
            sent += changes.map { "\(channel):\($0.controller)=\($0.value)" }
        }
        router.holdDown(.next, at: 1)
        router.holdUp(.next)
        router.holdDown(.back, at: 2)
        router.setChannel(5)
        router.holdUp(.back)
        XCTAssertEqual(sent, ["2:5=127", "2:5=0", "2:6=127", "2:6=0"])
    }
}
