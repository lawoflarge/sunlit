import XCTest
import CoreLocation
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

    func testEntitlementScanFlagsUnverifiedAccessUnlessAnActiveGrantExists() {
        var checkout = StoreService.Checkout()
        checkout.applyEntitlements(verified: false, unverified: true)
        XCTAssertFalse(checkout.isEntitled)
        XCTAssertTrue(checkout.needsVerification)
        XCTAssertEqual(checkout.notice(attemptedHere: false), .unverified)
        XCTAssertFalse(checkout.canPurchase)

        checkout = StoreService.Checkout()
        checkout.outcome = .pending
        checkout.applyEntitlements(verified: false, unverified: true)
        XCTAssertTrue(checkout.awaitingApproval)
        XCTAssertTrue(checkout.needsVerification)
        XCTAssertFalse(checkout.isEntitled)
        checkout.applyEntitlements(verified: true, unverified: true)
        XCTAssertTrue(checkout.isEntitled)
        XCTAssertFalse(checkout.needsVerification)
        XCTAssertFalse(checkout.awaitingApproval)
        XCTAssertNil(checkout.notice(attemptedHere: false))
    }

    func testListenerVerificationFailureBlocksPurchaseWithoutAPreviousTap() {
        var checkout = StoreService.Checkout()
        XCTAssertTrue(checkout.canPurchase)
        checkout.outcome = .unverified
        XCTAssertFalse(checkout.awaitingApproval)
        XCTAssertEqual(checkout.notice(attemptedHere: false), .unverified)
        XCTAssertTrue(checkout.needsVerification)
        XCTAssertFalse(checkout.canPurchase)
        for result: StoreService.Outcome in [.cancelled, .nothingToRestore, .failed("Offline")] {
            checkout.outcome = nil
            XCTAssertFalse(checkout.canPurchase)
            checkout.isEntitled = false
            checkout.outcome = result
            XCTAssertEqual(checkout.notice(attemptedHere: true), result)
            XCTAssertTrue(checkout.needsVerification)
            XCTAssertFalse(checkout.canPurchase)
        }
        checkout.isEntitled = true
        checkout.outcome = .restored
        XCTAssertFalse(checkout.needsVerification)
        XCTAssertFalse(checkout.canPurchase)
        XCTAssertNil(checkout.notice(attemptedHere: true))
        checkout.isEntitled = false
        XCTAssertTrue(checkout.canPurchase)
    }

    func testDeclineCannotDismissAnUnverifiedTransaction() {
        var checkout = StoreService.Checkout()
        checkout.outcome = .pending
        checkout.outcome = .unverified
        checkout.acknowledgeDecline()
        XCTAssertTrue(checkout.awaitingApproval)
        XCTAssertTrue(checkout.needsVerification)
        XCTAssertFalse(checkout.canPurchase)
        XCTAssertEqual(checkout.notice(attemptedHere: false), .unverified)
    }

    func testPendingApprovalSurvivesRestoreAndUnverifiedResults() {
        var checkout = StoreService.Checkout()
        checkout.outcome = .pending
        let results: [StoreService.Outcome] = [.cancelled, .nothingToRestore, .failed("Offline"), .unverified]
        for result in results {
            checkout.outcome = nil
            XCTAssertTrue(checkout.awaitingApproval)
            checkout.isEntitled = false
            checkout.outcome = result
            XCTAssertEqual(checkout.outcome, result)
            XCTAssertTrue(checkout.awaitingApproval)
            XCTAssertFalse(checkout.isEntitled)
        }
    }

    func testReopenedPendingOfferStillShowsVerificationWarning() {
        var checkout = StoreService.Checkout()
        checkout.outcome = .pending
        XCTAssertNil(checkout.notice(attemptedHere: false))
        checkout.outcome = .unverified
        XCTAssertEqual(checkout.notice(attemptedHere: false), .unverified)
        XCTAssertTrue(checkout.awaitingApproval)
        XCTAssertFalse(checkout.isEntitled)
        checkout.outcome = .nothingToRestore
        XCTAssertNil(checkout.notice(attemptedHere: false))
        XCTAssertEqual(checkout.notice(attemptedHere: true), .nothingToRestore)
        checkout.isEntitled = true
        checkout.outcome = .restored
        XCTAssertNil(checkout.notice(attemptedHere: true))
    }

    func testOnlyVerifiedAccessResolvesApprovalAndDoesNotReturnAfterRevocation() {
        var checkout = StoreService.Checkout()
        checkout.outcome = .pending
        checkout.outcome = .purchased
        XCTAssertTrue(checkout.awaitingApproval)
        checkout.isEntitled = true
        checkout.outcome = .restored
        XCTAssertFalse(checkout.awaitingApproval)
        checkout.outcome = .pending
        XCTAssertFalse(checkout.awaitingApproval)
        checkout.isEntitled = false
        XCTAssertFalse(checkout.awaitingApproval)
    }

    func testAcknowledgingADeclineOnlyReturnsToTheOffer() {
        var checkout = StoreService.Checkout()
        checkout.outcome = .pending
        checkout.outcome = .nothingToRestore
        checkout.acknowledgeDecline()
        XCTAssertFalse(checkout.awaitingApproval)
        XCTAssertFalse(checkout.isEntitled)
        XCTAssertNil(checkout.outcome)
        checkout.isEntitled = true
        checkout.outcome = .restored
        checkout.acknowledgeDecline()
        XCTAssertTrue(checkout.isEntitled)
        XCTAssertEqual(checkout.outcome, .restored)
    }

    func testDayOfferNeedsAnExplicitConfirmationAndUsesThePlacesDate() throws {
        let tokyo = Place(name: "Tokyo", geographic: .init(latitude: 35.68, longitude: 139.69),
                          timeZoneIdentifier: "Asia/Tokyo")
        let state = AppState(place: tokyo)
        state.scrub(toSecondsSinceMidnight: 8 * 3600)
        let initialDay = state.day
        let initialScrub = state.scrubSeconds
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2030-03-30T15:15:00Z"))
        let choice = PaywallChoice.day(date, in: tokyo.localCalendar.timeZone)
        XCTAssertFalse(choice.confirm(in: state))
        state.pro.setPurchased(false)
        XCTAssertFalse(choice.confirm(in: state))
        state.pro.setPurchased(true)
        XCTAssertEqual(state.day, initialDay)
        XCTAssertEqual(state.scrubSeconds, initialScrub)
        XCTAssertTrue(choice.confirm(in: state))
        XCTAssertEqual(state.day, tokyo.localTime(on: date, hour: 12))
        XCTAssertEqual(tokyo.localCalendar.component(.day, from: state.day), 31)
        XCTAssertNil(state.scrubSeconds)
    }

    func testDayOfferRejectsARevocationOrAChangedTimeZone() throws {
        let tokyo = Place(name: "Tokyo", geographic: .init(latitude: 35.68, longitude: 139.69),
                          timeZoneIdentifier: "Asia/Tokyo")
        let state = AppState(place: tokyo)
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2030-03-30T15:15:00Z"))
        let choice = PaywallChoice.day(date, in: tokyo.localCalendar.timeZone)
        state.pro.setPurchased(true)
        state.pro.setPurchased(false)
        XCTAssertFalse(choice.confirm(in: state))
        state.pro.setPurchased(true)
        state.place = Place(name: "Honolulu", geographic: .init(latitude: 21.31, longitude: -157.86),
                            timeZoneIdentifier: "Pacific/Honolulu")
        let previous = state.day
        XCTAssertFalse(choice.confirm(in: state))
        XCTAssertEqual(state.day, previous)
    }

    func testSavingFromAnOfferNeverChangesTheCurrentPlaceOrOverwritesAnExistingSave() {
        let here = Place(name: "London", geographic: .init(latitude: 51.48, longitude: 0),
                         timeZoneIdentifier: "Europe/London", isCurrentLocation: true)
        let city = Place(name: "Tokyo", geographic: .init(latitude: 35.68, longitude: 139.69),
                         timeZoneIdentifier: "Asia/Tokyo")
        let state = AppState(place: here)
        let store = SavedPlacesStore(fileURL: nil)
        let choice = PaywallChoice.save(city, country: "Japan", in: store)
        XCTAssertTrue(choice.title.contains("Tokyo"))
        XCTAssertTrue(choice.title.contains("Japan"))
        state.pro.setPurchased(false)
        XCTAssertFalse(choice.confirm(in: state))
        state.pro.setPurchased(true)
        XCTAssertTrue(store.places.isEmpty)
        state.pro.setPurchased(false)
        XCTAssertFalse(choice.confirm(in: state))
        state.pro.setPurchased(true)
        XCTAssertTrue(choice.confirm(in: state))
        XCTAssertEqual(store.places, [city])
        XCTAssertTrue(state.isCurrentLocation)
        XCTAssertEqual(state.place, here)
        var renamed = city
        renamed.name = "My studio"
        store.save(renamed)
        XCTAssertFalse(choice.confirm(in: state))
        XCTAssertEqual(store.places, [renamed])
    }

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

    func testFreshFixCompletionUsesTimeRatherThanCoordinateChanges() throws {
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        func sample(_ age: TimeInterval, accuracy: Double = 80) -> CLLocation {
            CLLocation(coordinate: .init(latitude: 35.68, longitude: 139.69),
                       altitude: 21, horizontalAccuracy: accuracy, verticalAccuracy: 2,
                       timestamp: now.addingTimeInterval(-age))
        }
        let first = LocationProvider.Reading(sample(1), now: now)
        let second = LocationProvider.Reading(sample(0), now: now)
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertEqual(try XCTUnwrap(first.coordinate).latitude, 35.68)
        XCTAssertEqual(try XCTUnwrap(second.coordinate).longitude, 139.69)
        XCTAssertEqual(second.elevation, 21)
        for candidate in [nil, sample(6 * 3600), sample(-40), sample(0, accuracy: -1)] {
            let result = LocationProvider.Reading(candidate, now: now)
            XCTAssertNil(result.coordinate)
            XCTAssertEqual(result.elevation, 0)
            XCTAssertNotEqual(first.id, result.id)
        }
    }

    func testRevokingAccessDiscardsOnlyTheDevicePosition() {
        let current = Place(name: "Current location", geographic: .init(latitude: 35.68, longitude: 139.69),
                            timeZoneIdentifier: "Asia/Tokyo", isCurrentLocation: true)
        let state = AppState(place: current)
        state.pro.setPurchased(false)
        state.discardDevicePosition()
        XCTAssertFalse(state.showsDeviceLocation)
        XCTAssertNotEqual(state.place.id, current.id)
        XCTAssertEqual(state.place.timeZoneIdentifier, "Europe/London")
        XCTAssertTrue(state.selectionIsFree)
        let manual = Place(name: "Paris", geographic: .init(latitude: 48.86, longitude: 2.35),
                           timeZoneIdentifier: "Europe/Paris")
        state.place = manual
        state.isCurrentLocation = false
        state.discardDevicePosition()
        XCTAssertEqual(state.place, manual)
        XCTAssertFalse(state.selectionIsFree)
    }

    func testDemoIsFreeWithoutClaimingToBeTheDevicePosition() {
        let demo = Place(name: "Greenwich", geographic: .init(latitude: 51.48, longitude: 0),
                         timeZoneIdentifier: "Europe/London")
        let state = AppState(place: demo)
        state.pro.setPurchased(false)
        XCTAssertTrue(state.selectionIsFree)
        XCTAssertFalse(state.showsDeviceLocation)
        let store = SavedPlacesStore(fileURL: nil)
        XCTAssertFalse(state.selectDevicePlace(nil, requestedFrom: demo.id, in: store))
        XCTAssertFalse(state.selectDevicePlace(demo, requestedFrom: demo.id, in: store))
        XCTAssertEqual(state.place, demo)
        XCTAssertTrue(state.selectionIsFree)
    }

    func testFirstAuthorizedFixFollowsTodayAndDoesNotOverrideALaterSelection() {
        let demo = Place(name: "Greenwich", geographic: .init(latitude: 51.48, longitude: 0),
                         timeZoneIdentifier: "Europe/London")
        let tokyo = Place(name: "Tokyo", geographic: .init(latitude: 35.68, longitude: 139.69),
                          timeZoneIdentifier: "Asia/Tokyo", isCurrentLocation: true)
        let state = AppState(place: demo)
        state.pro.setPurchased(false)
        let store = SavedPlacesStore(fileURL: nil)
        XCTAssertFalse(state.selectDevicePlace(tokyo, requestedFrom: nil, in: store))
        XCTAssertTrue(state.selectDevicePlace(tokyo, requestedFrom: demo.id, in: store))
        XCTAssertEqual(state.place, tokyo)
        XCTAssertTrue(state.showsDeviceLocation)
        XCTAssertTrue(state.isToday)
        XCTAssertTrue(state.selectionIsFree)
        XCTAssertNil(state.scrubSeconds)
        XCTAssertTrue(store.places.isEmpty)
        let manual = Place(name: "Paris", geographic: .init(latitude: 48.86, longitude: 2.35),
                           timeZoneIdentifier: "Europe/Paris")
        state.place = manual
        state.isCurrentLocation = false
        XCTAssertFalse(state.selectDevicePlace(tokyo, requestedFrom: demo.id, in: store))
        XCTAssertFalse(state.showsDeviceLocation)
        XCTAssertEqual(state.place, manual)
        XCTAssertFalse(state.selectionIsFree)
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
