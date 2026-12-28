import XCTest
@testable import Sunlit

final class LocalizationTests: XCTestCase {
    func testEveryLanguageIncludesPermissionsAndDistinctTwilightLabels() throws {
        let bundle = Bundle.main
        let languages = bundle.localizations.filter { $0 != "Base" }
        XCTAssertEqual(languages.count, 47)
        for code in languages {
            let path = try XCTUnwrap(bundle.path(forResource: code, ofType: "lproj"), code)
            let localized = try XCTUnwrap(Bundle(path: path))
            func text(_ key: String, table: String? = nil) -> String {
                let value = localized.localizedString(forKey: key, value: nil, table: table)
                XCTAssertNotEqual(value, key, "\(code): \(key)")
                XCTAssertFalse(value.isEmpty, "\(code): \(key)")
                return value
            }
            _ = text("NSUserTrackingUsageDescription", table: "InfoPlist")
            _ = text("openAppStore", table: "Promotions")
            XCTAssertNotEqual(text("sky.event.firstLight"), text("widget.event.firstLight"), code)
            XCTAssertNotEqual(text("sky.event.lastLight"), text("widget.event.lastLight"), code)
            XCTAssertTrue(String(format: text("date.zone"), "Tokyo").contains("Tokyo"), code)
        }
    }

    func testScrubbingOverridesLiveAndNoonLabelsEvenAtMidnight() {
        for today in [true, false] {
            for seconds in [0.0, 56_580.0] {
                let selected = MapPlanView.SunTime(isToday: today, scrubSeconds: seconds)
                XCTAssertEqual(selected, .selected)
                XCTAssertNotEqual(selected.title, MapPlanView.SunTime.now.title)
                XCTAssertNotEqual(selected.title, MapPlanView.SunTime.noon.title)
            }
        }
        XCTAssertEqual(MapPlanView.SunTime(isToday: true, scrubSeconds: nil), .now)
        XCTAssertEqual(MapPlanView.SunTime(isToday: false, scrubSeconds: nil), .noon)
    }
}
