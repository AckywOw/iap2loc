import XCTest
@testable import iap2loc

/// Proves the test bundle is hosted by the app and can reach its symbols.
final class SmokeTests: XCTestCase {
    func testTheAppModuleIsLinked() {
        // Bundle.main is the host app, so this also proves the test bundle runs inside it.
        XCTAssertEqual(Bundle.main.bundleIdentifier, "io.github.d1ngtalk.iap2loc")
        XCTAssertNotNil(Bundle(for: AppModel.self))
    }
}
