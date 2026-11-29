import XCTest
@testable import iap2loc

/// Proves the test bundle is hosted by the app and can reach its symbols.
final class SmokeTests: XCTestCase {
    func testTestBundleIsHostedByTheApp() {
        XCTAssertEqual(Bundle.main.bundleIdentifier, "io.github.d1ngtalk.iap2locTests")
    }

    func testAppModuleIsImportable() {
        XCTAssertNotNil(Bundle(for: AppModel.self))
    }
}
