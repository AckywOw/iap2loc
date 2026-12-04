import XCTest
@testable import iap2loc

/// Proves the test bundle is hosted by the app and can reach its symbols.
final class SmokeTests: XCTestCase {
    func testTheAppModuleIsLinked() {
        // Bundle.main is the host app, so this also proves the test bundle runs inside it.
        XCTAssertEqual(Bundle.main.bundleIdentifier, "io.github.d1ngtalk.iap2loc")
        XCTAssertNotNil(Bundle(for: AppModel.self))
    }

    /// ios-iap2-virtual-endpoint.md §13.2: the detect marker may be exchanged only once. The app's
    /// own probe would consume the echo and leave Iap2Link's Detect waiting for a second marker, so
    /// it must stay off unless someone deliberately turns it on for diagnosis.
    func testTheEndpointProbeIsOffByDefault() {
        let options = VirtualAccessoryOptions()
        XCTAssertFalse(options.probe)
        XCTAssertFalse(options.probeRequired)
    }

    /// The three enum values the document calls "empirical": connection 0, transport 5, protocol 4.
    func testTheVirtualEndpointUsesTheDocumentedEnumValues() {
        let options = VirtualAccessoryOptions()
        XCTAssertEqual(options.connectionType, 0)
        XCTAssertEqual(options.transportType, 5)
        XCTAssertEqual(options.protocolType, 4)
    }
}
