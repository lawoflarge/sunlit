import XCTest
import SunlitCore
@testable import Sunlit

/// The purpose of this file is narrow and it is not coverage.
///
/// Three apps in this portfolio shipped a purchase that promised a feature no
/// code delivered. A grep for the capability name does not catch that, because
/// the call can be one level of indirection away. What catches it is asserting
/// on behaviour: with the gate closed the app must do something different from
/// what it does with the gate open, for every capability the paywall names.
final class ProGateTests: XCTestCase {

    func testSkyReviewCountsOneCompletedTimelinePerVisitOnBothPlans() {
        for purchased in [false, true] {
            let place = Place(name: "London", geographic: .init(latitude: 51.48, longitude: 0),
                              timeZoneIdentifier: "Europe/London")
            let state = AppState(place: place)
            state.pro.setPurchased(purchased)
            var visit = SkyReviewVisit()
            XCTAssertFalse(visit.finish(in: state))
            state.scrub(toSecondsSinceMidnight: 6 * 3600)
            XCTAssertTrue(visit.finish(in: state))
            state.resumeLiveTime()
            state.scrub(toSecondsSinceMidnight: 18 * 3600)
            XCTAssertFalse(visit.finish(in: state))
        }
    }

    func testSkyReviewSkipsUnsettledLockedCaptureAndPlannedDates() {
        let place = Place(name: "London", geographic: .init(latitude: 51.48, longitude: 0),
                          timeZoneIdentifier: "Europe/London")
        let state = AppState(place: place)
        var visit = SkyReviewVisit()
        state.scrub(toSecondsSinceMidnight: 6 * 3600)
        XCTAssertFalse(visit.finish(in: state))
        state.pro.setPurchased(false)
        state.isCurrentLocation = false
        XCTAssertFalse(visit.finish(in: state))
        state.pro.setPurchased(true)
        state.isCaptureMode = true
        XCTAssertFalse(visit.finish(in: state))
        state.isCaptureMode = false
        state.day = Date().addingTimeInterval(2 * 86_400)
        XCTAssertFalse(visit.finish(in: state))
        state.day = Date()
        XCTAssertTrue(visit.finish(in: state))
    }

    func testSwitchingFromGreenwichToNewYorkKeepsLiveSelectionFree() {
        let london = Place(name: "Greenwich", geographic: .init(latitude: 51.48, longitude: 0),
                           timeZoneIdentifier: "Europe/London")
        let newYork = Place(name: "New York", geographic: .init(latitude: 40.71, longitude: -74.01),
                            timeZoneIdentifier: "America/New_York")
        let state = AppState(place: london)
        state.day = london.localDay(containing: Date()).start
        state.place = newYork
        XCTAssertTrue(state.isToday)
        XCTAssertTrue(state.selectionIsFree)
        XCTAssertNil(state.scrubSeconds)
    }

    func testMovingAPlanAcrossTheDateLineKeepsItsLocalDateAndTime() throws {
        let tokyo = Place(name: "Tokyo", geographic: .init(latitude: 35.68, longitude: 139.69),
                          timeZoneIdentifier: "Asia/Tokyo")
        let hawaii = Place(name: "Honolulu", geographic: .init(latitude: 21.31, longitude: -157.86),
                           timeZoneIdentifier: "Pacific/Honolulu")
        let state = AppState(place: tokyo)
        state.day = try XCTUnwrap(tokyo.localCalendar.date(from: DateComponents(year: 2027, month: 8, day: 18)))
        state.scrub(toSecondsSinceMidnight: 19 * 3600 + 15 * 60)
        state.place = hawaii
        let date = hawaii.localCalendar.dateComponents([.year, .month, .day, .hour, .minute], from: state.instant)
        XCTAssertEqual(date.year, 2027)
        XCTAssertEqual(date.month, 8)
        XCTAssertEqual(date.day, 18)
        XCTAssertEqual(date.hour, 19)
        XCTAssertEqual(date.minute, 15)
    }

    func testPlanningDateIsLocalNoonBeforeSkyHasAppeared() throws {
        let berlin = Place(name: "Berlin", geographic: .init(latitude: 52.52, longitude: 13.405),
                           timeZoneIdentifier: "Europe/Berlin")
        let state = AppState(place: berlin)
        let day = try XCTUnwrap(berlin.localCalendar.date(from: DateComponents(year: 2030, month: 3, day: 31)))
        state.day = day
        state.resumeLiveTime()
        XCTAssertTrue(berlin.localCalendar.isDate(state.instant, inSameDayAs: day))
        XCTAssertEqual(berlin.localCalendar.component(.hour, from: state.instant), 12)
    }

    func testARHourLabelsSurviveAMidnightQuarterHourChange() throws {
        let place = Place(name: "Kathmandu", geographic: .init(latitude: 27.72, longitude: 85.32),
                          timeZoneIdentifier: "Asia/Kathmandu")
        let day = try XCTUnwrap(ISO8601DateFormatter().date(from: "1986-01-01T06:00:00Z"))
        let scene = ARScene.buildDay(place: place, day: day, locale: Locale(identifier: "en_US"))
        XCTAssertGreaterThan(scene.sunHourMarks.count, 8)
    }

    func testEveryCapabilityIsListed() {
        // If a capability is added to the paywall copy but not here, this count
        // fails and the omission surfaces before review does.
        XCTAssertEqual(ProCapability.allCases.count, 10)
    }

    func testGateIsClosedByDefault() {
        let gate = ProGate()
        for capability in ProCapability.allCases {
            XCTAssertFalse(gate.allows(capability), "\(capability) was open before purchase")
        }
    }

    func testGateOpensEverythingAfterPurchase() {
        let gate = ProGate()
        gate.setPurchased(true)
        for capability in ProCapability.allCases {
            XCTAssertTrue(gate.allows(capability), "\(capability) stayed shut after purchase")
        }
    }

    func testFreeTierIsTodayAtTheCurrentLocation() {
        let gate = ProGate()
        XCTAssertTrue(gate.allowsSelection(isToday: true, isCurrentLocation: true),
                      "today at the current location must be free")
        XCTAssertFalse(gate.allowsSelection(isToday: false, isCurrentLocation: true))
        XCTAssertFalse(gate.allowsSelection(isToday: true, isCurrentLocation: false))
        XCTAssertFalse(gate.allowsSelection(isToday: false, isCurrentLocation: false))
    }

    func testPurchaseOpensEverySelection() {
        let gate = ProGate()
        gate.setPurchased(true)
        XCTAssertTrue(gate.allowsSelection(isToday: false, isCurrentLocation: false))
    }

    func testProductIdentifierMatchesTheStoreKitConfiguration() {
        XCTAssertEqual(ProCapability.productIdentifier, "com.levinschwab.sunlit.pro")
    }
}
