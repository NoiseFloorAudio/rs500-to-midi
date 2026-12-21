import XCTest
@testable import RS500Core

final class MIDIAndMappingTests: XCTestCase {
    func testUMPWordForControlChangeOnChannel1() {
        XCTAssertEqual(ControlChange(controller: 1, value: 127).umpWord(channel: 1), 0x20B0_017F)
        XCTAssertEqual(ControlChange(controller: 2, value: 0).umpWord(channel: 1), 0x20B0_0200)
    }

    func testChannelIsOneBasedAndClamped() {
        XCTAssertEqual(ControlChange(controller: 1, value: 0).umpWord(channel: 16), 0x20BF_0100)
        XCTAssertEqual(ControlChange(controller: 1, value: 0).umpWord(channel: 0), 0x20B0_0100)
        XCTAssertEqual(ControlChange(controller: 1, value: 0).umpWord(channel: 99), 0x20BF_0100)
    }

    func testDisableMappingCoversWholeKeyboardAndNothingElse() {
        let map = KeyMapping.disableAll
        XCTAssertEqual(map.count, 0xE7 - 0x04 + 1)
        for entry in map {
            XCTAssertEqual(entry["HIDKeyboardModifierMappingDst"], 0x7_0000_0000)
        }
        let sources = Set(map.compactMap { $0["HIDKeyboardModifierMappingSrc"] })
        XCTAssertEqual(sources.min(), 0x7_0000_0004)
        XCTAssertEqual(sources.max(), 0x7_0000_00E7)
        XCTAssertEqual(sources.count, map.count)
    }

    func testTheMuteIsRecognisedSoItIsNotWrittenAgain() {
        XCTAssertTrue(KeyMapping.isDisabled(KeyMapping.disableAll))
        XCTAssertTrue(KeyMapping.isDisabled(KeyMapping.disableAll.reversed()))
    }

    func testAMissingOrAlteredMuteIsWrittenAgain() {
        XCTAssertFalse(KeyMapping.isDisabled(nil))
        XCTAssertFalse(KeyMapping.isDisabled([]))
        XCTAssertFalse(KeyMapping.isDisabled(Array(KeyMapping.disableAll.dropLast())))
        var altered = KeyMapping.disableAll
        altered[0]["HIDKeyboardModifierMappingDst"] = 0x7_0000_004E
        XCTAssertFalse(KeyMapping.isDisabled(altered))
    }

    func testEveryKeyboardNeedsItsOwnMutedService() {
        func service(_ product: Int, keyboard: Bool = true, muted: Bool = true) -> KeyMapping.Service {
            .init(product: product, isKeyboard: keyboard, isMuted: muted)
        }
        func covers(_ keyboards: [Int], _ services: [KeyMapping.Service]) -> Bool {
            KeyMapping.coversAll(keyboards: keyboards, services: services)
        }
        XCTAssertTrue(covers([0xb505], [service(0xb505)]))
        XCTAssertFalse(covers([0xb505], []))
        XCTAssertFalse(covers([0xb505], [service(0xb505, muted: false)]))
        XCTAssertFalse(covers([0xb505], [service(0xb505), service(0xb505, keyboard: false, muted: false)]))
        XCTAssertFalse(covers([0xb505, 0xb505], [service(0xb505)]))  // the second has not appeared yet
        XCTAssertTrue(covers([0xb505, 0xb505], [service(0xb505), service(0xb505)]))
        // The receiver's other interfaces do not cover for the missing Bluetooth keyboard.
        XCTAssertFalse(covers([0xb505, 0xc540], [service(0xc540), service(0xc540, keyboard: false)]))
        XCTAssertFalse(covers([0xb505], [service(0xb505, keyboard: false)]))
    }
}
