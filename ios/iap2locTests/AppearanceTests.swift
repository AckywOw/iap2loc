import XCTest
@testable import iap2loc

final class AppearanceTests: XCTestCase {
    func testDefaultFollowsSystemAndSelectionSurvivesSettingsReload() throws {
        let suite = "iap2loc.appearance.tests." + UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let settings = AppSettings(store: store)
        XCTAssertEqual(settings.appearance, .system)
        XCTAssertNil(settings.appearance.colorScheme)
        settings.appearance = .light
        XCTAssertEqual(AppSettings(store: store).appearance, .light)
        settings.appearance = .dark
        XCTAssertEqual(AppSettings(store: store).appearance, .dark)
        settings.appearance = .system
        XCTAssertEqual(AppSettings(store: store).appearance, .system)
    }
}
