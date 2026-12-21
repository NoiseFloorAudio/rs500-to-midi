import XCTest
@testable import RS500Core

final class PresenterModelTests: XCTestCase {
    func testAutomaticListensToEveryKnownConnection() {
        XCTAssertEqual(PresenterModel.productIDs(selected: nil), [0xb505, 0xc540])
    }

    func testAChosenModelOnlyListensToItsOwnProducts() {
        XCTAssertEqual(PresenterModel.productIDs(selected: .bluetooth), [0xb505])
        XCTAssertEqual(PresenterModel.productIDs(selected: .receiver), [0xc540])
    }

    func testEachProductBelongsToOneModel() {
        XCTAssertEqual(PresenterModel(productID: 0xb505), .bluetooth)
        XCTAssertEqual(PresenterModel(productID: 0xc540), .receiver)
    }

    /// The trackball, the Unifying and Bolt receivers and the Spotlight's (0xc53e) are not the R500.
    func testOtherLogitechDevicesAreNeverMatched() {
        for product in [0xc408, 0xc52b, 0xc548, 0xc53e] {
            XCTAssertNil(PresenterModel(productID: product))
            XCTAssertFalse(PresenterModel.productIDs(selected: nil).contains(product))
        }
    }

    /// The receiver stays plugged in even when the remote powers off: there "detected" refers to the receiver.
    func testAvailabilitySaysWhatIsActuallySeen() {
        XCTAssertEqual(PresenterModel.bluetooth.availability(detected: true), "detected")
        XCTAssertEqual(PresenterModel.bluetooth.availability(detected: false), "not detected")
        XCTAssertEqual(PresenterModel.receiver.availability(detected: true), "receiver plugged in")
        XCTAssertEqual(PresenterModel.receiver.availability(detected: false), "receiver not plugged in")
    }

    /// After the remote reconnects to its receiver the diversion is lost without the system noticing.
    func testOnlyTheReceiverCanLoseTheDiversionUnnoticed() {
        XCTAssertFalse(PresenterModel.bluetooth.canLoseDiversionUnnoticed)
        XCTAssertTrue(PresenterModel.receiver.canLoseDiversionUnnoticed)
    }

    /// With only the receiver we cannot say the remote is there: it may be off.
    func testInterceptedTextOnlyClaimsTheRemoteWhenItIsSeen() {
        XCTAssertEqual(PresenterModel.interceptedText(connected: [.receiver]), "USB receiver intercepted")
        XCTAssertEqual(PresenterModel.interceptedText(connected: [.bluetooth]), "Remote intercepted")
        XCTAssertEqual(PresenterModel.interceptedText(connected: [.bluetooth, .receiver]), "Remote intercepted")
    }

    func testHIDPPIndexDependsOnTheConnection() {
        XCTAssertEqual(PresenterModel.bluetooth.deviceIndex, 0xFF)
        XCTAssertEqual(PresenterModel.receiver.deviceIndex, 0x01)
    }
}
