import XCTest
@testable import RS500Core

/// The reports are those measured with the R500 (function 0x1b04 at index 7).
final class HoldChannelTests: XCTestCase {
    private func report(_ bytes: [UInt8]) -> [UInt8] { bytes + Array(repeating: 0, count: 20 - bytes.count) }

    private var featureReply: [UInt8] { report([0x11, 0xFF, 0x00, 0x0A, 0x07, 0x00, 0x04]) }
    private func divertReply(_ cid: UInt8, _ flags: UInt8 = 0x03) -> [UInt8] {
        report([0x11, 0xFF, 0x07, 0x3A, 0x00, cid, flags])
    }
    private func buttonsDown(_ cids: [UInt8]) -> [UInt8] {
        report([0x11, 0xFF, 0x07, 0x00] + cids.flatMap { [0x00, $0] })
    }

    private let askFeature: [UInt8] = [0x11, 0xFF, 0x00, 0x0A, 0x1B, 0x04] + Array(repeating: 0, count: 14)
    private func divert(_ cid: UInt8, _ flags: UInt8 = 0x03) -> [UInt8] {
        [0x11, 0xFF, 0x07, 0x3A, 0x00, cid, flags] + Array(repeating: 0, count: 13)
    }

    private func ready() -> HoldChannel {
        var channel = HoldChannel()
        _ = channel.receive(featureReply)
        _ = channel.receive(divertReply(0xDA))
        _ = channel.receive(divertReply(0xDC))
        return channel
    }

    func testThroughAReceiverItTalksToDeviceOne() {
        var channel = HoldChannel(deviceIndex: 0x01)
        XCTAssertEqual(channel.pendingRequests, [[0x11, 0x01] + askFeature.dropFirst(2)])
        var reply = featureReply
        XCTAssertEqual(channel.receive(reply).send, [])
        reply[1] = 0x01
        XCTAssertEqual(channel.receive(reply).send.map { $0[1] }, [0x01, 0x01])
    }

    func testFirstAsksWhereTheFeatureIs() {
        XCTAssertEqual(HoldChannel().pendingRequests, [askFeature])
    }

    func testTheFeatureReplyAsksToDivertBothLongPresses() {
        var channel = HoldChannel()
        let out = channel.receive(featureReply)
        XCTAssertEqual(out.send, [divert(0xDA), divert(0xDC)])
        XCTAssertEqual(out.events, [])
        XCTAssertFalse(channel.isReady)
    }

    func testOnlyWhatIsNotConfirmedIsSentAgain() {
        var channel = HoldChannel()
        _ = channel.receive(featureReply)
        _ = channel.receive(divertReply(0xDA))
        XCTAssertEqual(channel.pendingRequests, [divert(0xDC)])
        _ = channel.receive(divertReply(0xDC))
        XCTAssertEqual(channel.pendingRequests, [])
        XCTAssertTrue(channel.isReady)
    }

    func testAskingToDivertAgainKeepsWhatIsHeld() {
        var channel = ready()
        _ = channel.receive(buttonsDown([0xDA]))
        channel.unconfirm()
        XCTAssertEqual(channel.pendingRequests, [divert(0xDA), divert(0xDC)])
        XCTAssertEqual(channel.receive(divertReply(0xDA)).events, [])
        XCTAssertEqual(channel.receive(buttonsDown([])).events, [.up(.next)])
    }

    func testAMissingFeatureIsNotAccepted() {
        var channel = HoldChannel()
        _ = channel.receive(report([0x11, 0xFF, 0x00, 0x0A, 0x00]))
        XCTAssertEqual(channel.pendingRequests, [askFeature])
    }

    func testHoldAndReleaseOfEachButton() {
        var channel = ready()
        XCTAssertEqual(channel.receive(buttonsDown([0xDA])).events, [.down(.next)])
        XCTAssertEqual(channel.receive(buttonsDown([])).events, [.up(.next)])
        XCTAssertEqual(channel.receive(buttonsDown([0xDC])).events, [.down(.back)])
        XCTAssertEqual(channel.receive(buttonsDown([])).events, [.up(.back)])
    }

    func testBothButtonsAtOnceReportOnlyWhatChanges() {
        var channel = ready()
        _ = channel.receive(buttonsDown([0xDA]))
        XCTAssertEqual(channel.receive(buttonsDown([0xDA, 0xDC])).events, [.down(.back)])
        XCTAssertEqual(channel.receive(buttonsDown([0xDC])).events, [.up(.next)])
    }

    func testRepeatedAndUnknownReportsAreIgnored() {
        var channel = ready()
        _ = channel.receive(buttonsDown([0xDA]))
        XCTAssertEqual(channel.receive(buttonsDown([0xDA])).events, [])
        XCTAssertEqual(channel.receive(report([0x11, 0xFF, 0x04, 0x00])).events, [], "another feature")
        XCTAssertEqual(channel.receive([0x01, 0x00, 0x00]).events, [], "a keyboard report")
        XCTAssertEqual(channel.receive(report([0x11, 0xFF, 0xFF, 0x04, 0x3A, 0x02])).events, [], "another feature's error")
        XCTAssertEqual(channel.receive(report([0x11, 0xFF, 0xFF, 0x07, 0x31, 0x02])).events, [], "another program's error")
        XCTAssertEqual(channel.receive(buttonsDown([])).events, [.up(.next)])
    }

    func testResetReleasesWhatWasHeldAndStartsOver() {
        var channel = ready()
        _ = channel.receive(buttonsDown([0xDA, 0xDC]))
        XCTAssertEqual(channel.reset(), [.up(.next), .up(.back)])
        XCTAssertEqual(channel.pendingRequests, [askFeature])
        XCTAssertFalse(channel.isReady)
    }

    func testUndivertOnlyOnceTheFeatureIsKnown() {
        XCTAssertEqual(HoldChannel().undoRequests, [])
        XCTAssertEqual(ready().undoRequests, [divert(0xDA, 0x02), divert(0xDC, 0x02)])
    }

    func testUndivertSurvivesAResetSoQuittingAfterWakeStillUndoes() {
        var channel = ready()
        _ = channel.reset()
        XCTAssertEqual(channel.undoRequests, [divert(0xDA, 0x02), divert(0xDC, 0x02)])
    }

    func testForeignConfirmationsDoNotMakeItReady() {
        var channel = HoldChannel()
        _ = channel.receive(featureReply)
        _ = channel.receive(divertReply(0x50))
        _ = channel.receive(divertReply(0x51))
        XCTAssertFalse(channel.isReady)
        XCTAssertEqual(channel.pendingRequests, [divert(0xDA), divert(0xDC)])
    }

    func testAnErrorToOurRequestForgetsTheFeatureIndex() {
        var channel = ready()
        _ = channel.receive(buttonsDown([0xDA]))
        let out = channel.receive(report([0x11, 0xFF, 0xFF, 0x07, 0x3A, 0x02]))
        XCTAssertEqual(out.events, [.up(.next)])
        XCTAssertEqual(out.send, [], "the periodic check asks again, no tight loop")
        XCTAssertEqual(channel.pendingRequests, [askFeature])
        XCTAssertEqual(channel.undoRequests, [], "that index was wrong: do not write to it")
        XCTAssertFalse(channel.isReady)
    }

    func testForgettingALostReleaseSoTheNextHoldIsHeard() {
        var channel = ready()
        _ = channel.receive(buttonsDown([0xDA, 0xDC]))  // the release notices are lost
        channel.forget(.next)
        XCTAssertEqual(channel.receive(buttonsDown([0xDA, 0xDC])).events, [.down(.next)],
                       "only the forgotten button is heard again")
    }
}
