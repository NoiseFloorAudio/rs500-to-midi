import XCTest
@testable import RS500Core

final class PressDetectorTests: XCTestCase {
    private func on(_ cc: UInt8) -> ControlChange { ControlChange(controller: cc, value: 127) }
    private func off(_ cc: UInt8) -> ControlChange { ControlChange(controller: cc, value: 0) }

    func testPressAloneEmitsNothingUntilWindowExpires() {
        var d = PressDetector(window: 0.3)
        XCTAssertEqual(d.press(.next, at: 10), [])
        XCTAssertEqual(d.nextDeadline, 10.3)
        XCTAssertEqual(d.expire(at: 10.29), [])
    }

    func testSingleNextEmitsCC1OnThenOff() {
        var d = PressDetector(window: 0.3)
        _ = d.press(.next, at: 10)
        XCTAssertEqual(d.expire(at: 10.3), [on(1), off(1)])
        XCTAssertNil(d.nextDeadline)
        XCTAssertEqual(d.expire(at: 11), [])
    }

    func testEachGestureOfEachButtonHasItsOwnController() {
        XCTAssertEqual(PresenterButton.next.controller(for: .short), 1)
        XCTAssertEqual(PresenterButton.back.controller(for: .short), 2)
        XCTAssertEqual(PresenterButton.next.controller(for: .double), 3)
        XCTAssertEqual(PresenterButton.back.controller(for: .double), 4)
        XCTAssertEqual(PresenterButton.next.controller(for: .long), 5)
        XCTAssertEqual(PresenterButton.back.controller(for: .long), 6)
        let all = PresenterButton.allCases.flatMap { b in PressGesture.allCases.map { b.controller(for: $0) } }
        XCTAssertEqual(Set(all).count, 6, "six different controllers")
    }

    func testSingleBackUsesCC2() {
        var d = PressDetector(window: 0.3)
        _ = d.press(.back, at: 0)
        XCTAssertEqual(d.expire(at: 1), [on(2), off(2)])
    }

    func testDoublePressLatchesWithOnlyOn() {
        var d = PressDetector(window: 0.3)
        _ = d.press(.next, at: 0)
        XCTAssertEqual(d.press(.next, at: 0.2), [on(3)])
        XCTAssertTrue(d.isLatched(.next))
        XCTAssertNil(d.nextDeadline)
        XCTAssertEqual(d.expire(at: 5), [])
    }

    func testPressWhileLatchedReleasesAtOnce() {
        var d = PressDetector(window: 0.3)
        _ = d.press(.back, at: 0)
        _ = d.press(.back, at: 0.1)
        XCTAssertEqual(d.press(.back, at: 8), [off(4)])
        XCTAssertFalse(d.isLatched(.back))
        XCTAssertEqual(d.expire(at: 9), [])
    }

    func testDoublePressToReleaseIsSwallowed() {
        var d = PressDetector(window: 0.3)
        _ = d.press(.next, at: 0)
        _ = d.press(.next, at: 0.1)
        XCTAssertEqual(d.press(.next, at: 2), [off(3)])
        XCTAssertEqual(d.press(.next, at: 2.15), [])
        XCTAssertNil(d.nextDeadline)
        XCTAssertFalse(d.isLatched(.next))
    }

    func testPressAfterReleaseOutsideWindowStartsAgain() {
        var d = PressDetector(window: 0.3)
        _ = d.press(.next, at: 0)
        _ = d.press(.next, at: 0.1)
        _ = d.press(.next, at: 2)
        XCTAssertEqual(d.press(.next, at: 2.5), [])
        XCTAssertEqual(d.expire(at: 2.8), [on(1), off(1)])
    }

    func testThirdQuickPressAfterReleaseSwallowDoesNotStick() {
        var d = PressDetector(window: 0.3)
        _ = d.press(.next, at: 0)
        _ = d.press(.next, at: 0.1)
        _ = d.press(.next, at: 2)      // releases
        _ = d.press(.next, at: 2.1)    // swallowed
        XCTAssertEqual(d.press(.next, at: 2.2), [])
        XCTAssertEqual(d.expire(at: 2.5), [on(1), off(1)])
    }

    func testLatePressWithoutTimerFlushesPreviousSingle() {
        var d = PressDetector(window: 0.3)
        _ = d.press(.next, at: 0)
        XCTAssertEqual(d.press(.next, at: 1), [on(1), off(1)])
        XCTAssertEqual(d.expire(at: 1.3), [on(1), off(1)])
    }

    func testButtonsAreIndependent() {
        var d = PressDetector(window: 0.3)
        _ = d.press(.next, at: 0)
        XCTAssertEqual(d.press(.back, at: 0.1), [])
        XCTAssertEqual(d.nextDeadline, 0.3)
        XCTAssertEqual(d.expire(at: 0.3), [on(1), off(1)])
        XCTAssertEqual(d.press(.back, at: 0.35), [on(4)])
        XCTAssertFalse(d.isLatched(.next))
    }

    func testReleaseAllTurnsOffLatchedAndDropsPending() {
        var d = PressDetector(window: 0.3)
        _ = d.press(.next, at: 0)
        _ = d.press(.next, at: 0.1)
        _ = d.press(.back, at: 1)
        XCTAssertEqual(d.releaseAll(), [off(3)])
        XCTAssertNil(d.nextDeadline)
        XCTAssertEqual(d.releaseAll(), [])
    }
}

/// Hold: 127 while pressed and 0 on release.
final class PressDetectorHoldTests: XCTestCase {
    private func on(_ b: PresenterButton, _ g: PressGesture) -> ControlChange {
        ControlChange(controller: b.controller(for: g), value: 127)
    }
    private func off(_ b: PresenterButton, _ g: PressGesture) -> ControlChange {
        ControlChange(controller: b.controller(for: g), value: 0)
    }

    func testHoldSends127UntilReleased() {
        var detector = PressDetector(window: 0.3)
        XCTAssertEqual(detector.holdDown(.next, at: 1), [on(.next, .long)])
        XCTAssertNil(detector.nextDeadline)
        XCTAssertEqual(detector.expire(at: 10), [])
        XCTAssertEqual(detector.holdUp(.next), [off(.next, .long)])
    }

    func testReleaseWithoutAHoldSendsNothing() {
        var detector = PressDetector(window: 0.3)
        XCTAssertEqual(detector.holdUp(.back), [])
    }

    func testRepeatedHoldDownSendsNothing() {
        var detector = PressDetector(window: 0.3)
        _ = detector.holdDown(.back, at: 1)
        XCTAssertEqual(detector.holdDown(.back, at: 1.1), [])
        XCTAssertEqual(detector.holdUp(.back), [off(.back, .long)])
    }

    func testAPendingTapGoesOutBeforeTheHold() {
        var detector = PressDetector(window: 0.5)
        _ = detector.press(.next, at: 1)
        XCTAssertEqual(detector.holdDown(.next, at: 1.2), [on(.next, .short), off(.next, .short), on(.next, .long)])
        XCTAssertNil(detector.nextDeadline)
        XCTAssertEqual(detector.holdUp(.next), [off(.next, .long)])
    }

    func testHoldingALatchedButtonUnlatchesAndTheReleaseIsSilent() {
        var detector = PressDetector(window: 0.3)
        _ = detector.press(.next, at: 1)
        _ = detector.press(.next, at: 1.1)
        XCTAssertEqual(detector.holdDown(.next, at: 2), [off(.next, .double)])
        XCTAssertFalse(detector.isLatched(.next))
        XCTAssertEqual(detector.holdUp(.next), [])
        XCTAssertEqual(detector.press(.next, at: 3), [], "back to normal: a tap waits for its window")
        XCTAssertEqual(detector.expire(at: 3.3), [on(.next, .short), off(.next, .short)])
    }

    func testHoldRightAfterUnlatchingStillCounts() {
        var detector = PressDetector(window: 0.3)
        _ = detector.press(.next, at: 1)
        _ = detector.press(.next, at: 1.1)
        _ = detector.press(.next, at: 2)
        XCTAssertEqual(detector.holdDown(.next, at: 2.1), [on(.next, .long)])
    }

    func testReleaseAllAlsoTurnsOffHeldButtons() {
        var detector = PressDetector(window: 0.3)
        _ = detector.holdDown(.back, at: 1)
        XCTAssertEqual(detector.releaseAll(), [off(.back, .long)])
        XCTAssertEqual(detector.holdUp(.back), [], "already off")
    }

    func testHoldingOneButtonDoesNotTouchTheOther() {
        var detector = PressDetector(window: 0.3)
        _ = detector.press(.back, at: 1)
        _ = detector.holdDown(.next, at: 1.1)
        XCTAssertEqual(detector.expire(at: 1.3), [on(.back, .short), off(.back, .short)])
        XCTAssertEqual(detector.holdUp(.next), [off(.next, .long)])
    }

    // While a button is held, no keys arrive: a press proves it has already been
    // released, even if the notice was lost.
    func testATapReleasesAHoldWhoseEndWasLost() {
        var detector = PressDetector(window: 0.3)
        _ = detector.holdDown(.next, at: 0)
        XCTAssertEqual(detector.press(.next, at: 5), [off(.next, .long)])
        XCTAssertNil(detector.nextDeadline, "that tap only releases")
        _ = detector.press(.next, at: 6)
        XCTAssertEqual(detector.expire(at: 7), [on(.next, .short), off(.next, .short)])
    }

    func testATapAfterALostEndOfAnUnlatchingHoldIsANormalTap() {
        var detector = PressDetector(window: 0.3)
        _ = detector.press(.next, at: 0)
        _ = detector.press(.next, at: 0.1)
        _ = detector.holdDown(.next, at: 1)
        XCTAssertEqual(detector.press(.next, at: 5), [])
        XCTAssertEqual(detector.expire(at: 6), [on(.next, .short), off(.next, .short)])
    }
}

/// Each gesture goes out on its own controller and they never interfere.
final class PressDetectorGestureTests: XCTestCase {
    private func cc(_ n: UInt8, _ v: UInt8) -> ControlChange { ControlChange(controller: n, value: v) }

    func testAllSixControllersOnTheForwardAndBackButtons() {
        var d = PressDetector(window: 0.3)
        // Forward: short 1, double 3, long 5.
        _ = d.press(.next, at: 0)
        XCTAssertEqual(d.expire(at: 0.3), [cc(1, 127), cc(1, 0)])
        _ = d.press(.next, at: 1)
        XCTAssertEqual(d.press(.next, at: 1.1), [cc(3, 127)])
        XCTAssertEqual(d.press(.next, at: 2), [cc(3, 0)])
        XCTAssertEqual(d.holdDown(.next, at: 3), [cc(5, 127)])
        XCTAssertEqual(d.holdUp(.next), [cc(5, 0)])
        // Back: short 2, double 4, long 6.
        _ = d.press(.back, at: 10)
        XCTAssertEqual(d.expire(at: 10.3), [cc(2, 127), cc(2, 0)])
        _ = d.press(.back, at: 11)
        XCTAssertEqual(d.press(.back, at: 11.1), [cc(4, 127)])
        XCTAssertEqual(d.press(.back, at: 12), [cc(4, 0)])
        XCTAssertEqual(d.holdDown(.back, at: 13), [cc(6, 127)])
        XCTAssertEqual(d.holdUp(.back), [cc(6, 0)])
    }

    func testHoldingALatchedButtonNeverTouchesTheLongController() {
        var d = PressDetector(window: 0.3)
        _ = d.press(.back, at: 0)
        _ = d.press(.back, at: 0.1)
        let out = d.holdDown(.back, at: 1)
        XCTAssertEqual(out, [cc(4, 0)])
        XCTAssertFalse(out.contains { $0.controller == 6 })
        XCTAssertEqual(d.holdUp(.back), [])
    }

    func testReleaseAllTurnsOffTheDoubleAndTheLongControllers() {
        var d = PressDetector(window: 0.3)
        _ = d.press(.next, at: 0)
        _ = d.press(.next, at: 0.1)          // latched on 3
        _ = d.holdDown(.back, at: 1)         // held on 6
        XCTAssertEqual(d.releaseAll().sorted { $0.controller < $1.controller }, [cc(3, 0), cc(6, 0)])
    }

    func testALostEndOfHoldTurnsOffTheLongController() {
        var d = PressDetector(window: 0.3)
        _ = d.holdDown(.next, at: 0)
        XCTAssertEqual(d.press(.next, at: 5), [cc(5, 0)])
    }
}
