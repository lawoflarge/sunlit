import XCTest
@testable import SunlitCore

/// The core's real proof lives in scripts/prove, which compiles the sources with
/// swiftc and checks nearly two thousand reference values in seconds. That is
/// deliberate: a simulator run of the same work takes minutes and has hung for a
/// full day in this portfolio.
///
/// This bundle exists so the scheme's test action has something to run and so
/// the FRAMEWORK boundary is exercised. scripts/prove concatenates the sources
/// into one module, where every symbol is visible whether or not it is public.
/// A missing `public` therefore passes there and fails only when the app tries
/// to use it. These tests import SunlitCore as a module and touch the surface
/// the app depends on, which is the one thing the fast path cannot check.
final class CoreReachabilityTests: XCTestCase {

    func testPlanningDayEndsAtTheNextLocalMidnight() throws {
        for (zone, day, hours) in [
            ("Europe/Berlin", "2026-03-29", 23.0),
            ("Europe/Berlin", "2026-10-25", 25.0),
            ("Europe/Berlin", "2026-08-03", 24.0),
            ("Australia/Lord_Howe", "2026-10-04", 23.5),
            ("Australia/Lord_Howe", "2026-04-05", 24.5),
            ("Asia/Kathmandu", "1986-01-01", 23.75)
        ] {
            let location: Coordinates.Geographic
            switch zone {
            case "Asia/Kathmandu": location = .init(latitude: 27.72, longitude: 85.32)
            case "Australia/Lord_Howe": location = .init(latitude: -31.55, longitude: 159.08)
            default: location = .init(latitude: 52.52, longitude: 13.405)
            }
            let place = Place(name: zone, geographic: location, timeZoneIdentifier: zone)
            let sample = try XCTUnwrap(ISO8601DateFormatter().date(from: day + "T06:00:00Z"))
            let window = place.localDay(containing: sample)
            XCTAssertEqual(window.duration, hours * 3600, accuracy: 0.001, day)
            let start = place.startOfLocalDay(containing: sample)
            let report = DayReport.compute(date: start, place: place)
            XCTAssertEqual(report.end.date.timeIntervalSince(window.end), 0, accuracy: 0.001, day)
            let last = try XCTUnwrap(report.samples.last?.instant)
            XCTAssertEqual(last.date.timeIntervalSince(window.end), 0, accuracy: 0.001, day)
            XCTAssertEqual(report.fraction(at: start), 0, accuracy: 1e-8)
            XCTAssertEqual(report.fraction(at: last), 1, accuracy: 1e-8)
            let nextDay = place.localDay(containing: window.end)
            XCTAssertEqual(nextDay.start, window.end)
            let noon = place.localTime(on: window.start, hour: 12)
            XCTAssertEqual(place.localCalendar.component(.hour, from: noon), 12)
            let after = DayReport.compute(date: JulianDay(date: nextDay.start), place: place)
            XCTAssertEqual(after.dayLengthChange(), after.dayLength - report.dayLength, accuracy: 0.001)
        }
    }

    func testScrubbedTimeStaysLocalAcrossDaylightChanges() throws {
        let place = Place(name: "Berlin", geographic: .init(latitude: 52.52, longitude: 13.405),
                          timeZoneIdentifier: "Europe/Berlin")
        let formatter = ISO8601DateFormatter()
        let march = try XCTUnwrap(formatter.date(from: "2026-03-29T10:00:00Z"))
        let october = try XCTUnwrap(formatter.date(from: "2026-10-25T10:00:00Z"))
        XCTAssertEqual(formatter.string(from: place.localTime(on: march, hour: 2, minute: 30)),
                       "2026-03-29T01:30:00Z")
        XCTAssertEqual(formatter.string(from: place.localTime(on: october, hour: 2, minute: 30)),
                       "2026-10-25T00:30:00Z")
        for day in [march, october] {
            let late = place.localTime(on: day, hour: 23, minute: 58)
            XCTAssertTrue(place.localCalendar.isDate(late, inSameDayAs: day))
            XCTAssertEqual(place.localCalendar.component(.hour, from: late), 23)
            XCTAssertEqual(place.localCalendar.component(.minute, from: late), 58)
        }
    }

    func testNightWindowStartsOnTheSelectedEvening() throws {
        let alps = Place(name: "Alps", geographic: .init(latitude: 47.5622, longitude: 10.7498),
                         timeZoneIdentifier: "Europe/Berlin")
        let day = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-08-16T12:00:00Z"))
        let report = DayReport.compute(date: alps.startOfLocalDay(containing: day), place: alps)
        let window = try XCTUnwrap(report.milkyWayVisibility().window)
        XCTAssertTrue(alps.localCalendar.isDate(window.start.date, inSameDayAs: day))
        XCTAssertGreaterThan(window.start.date, day)
        XCTAssertGreaterThan(window.end.date, window.start.date)
    }

    func testSolarPositionIsReachableAcrossTheModuleBoundary() {
        let place = Coordinates.Geographic(latitude: 52.52, longitude: 13.405, elevation: 34)
        let jd = JulianDay.from(year: 2026, month: 6, day: 21.5)
        let result = SolarPositionSPA.evaluate(julianDay: jd, place: place)
        XCTAssertGreaterThan(result.elevation, -90)
        XCTAssertLessThan(result.elevation, 90)
        XCTAssertEqual(result.zenith, 90 - result.elevation, accuracy: 1e-9)
    }

    func testDayReportIsReachableAndAgreesWithItsOwnPhases() {
        let place = Place(
            name: "Berlin",
            geographic: Coordinates.Geographic(latitude: 52.52, longitude: 13.405, elevation: 34),
            timeZoneIdentifier: "Europe/Berlin")
        let report = DayReport.compute(
            date: JulianDay.from(year: 2026, month: 6, day: 20.0 + 22.0 / 24.0),
            place: place)
        XCTAssertNotNil(report.phases.sunrise)
        XCTAssertNotNil(report.phases.sunset)
        // 90 minus the latitude plus the obliquity, which is arithmetic rather
        // than a lookup, so it cannot drift with the tables.
        XCTAssertEqual(report.maximumSolarAltitude, 60.92, accuracy: 0.2)
    }

    func testSkyMomentIsReachableAndFlagsItsModelsAsModels() {
        let place = Place(
            name: "Berlin",
            geographic: Coordinates.Geographic(latitude: 52.52, longitude: 13.405),
            timeZoneIdentifier: "Europe/Berlin")
        let moment = SkyMoment.at(JulianDay.from(year: 2026, month: 6, day: 21.5), place: place)
        XCTAssertTrue(moment.uv.isClearSkyModel)
        XCTAssertTrue(moment.irradiance.isClearSkyModel)
    }

    func testCityIndexAndTerrainTypesAreReachable() {
        XCTAssertEqual(HorizonProfile.flat.altitude(atAzimuth: 123), 0, accuracy: 1e-12)
        XCTAssertNil(Shadow.cast(objectHeight: 1, solarAltitude: -1, solarAzimuth: 180))
        let cast = Shadow.cast(objectHeight: 1, solarAltitude: 45, solarAzimuth: 180)
        XCTAssertEqual(cast?.length ?? 0, 1.0, accuracy: 1e-9)
    }
}
