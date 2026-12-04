import XCTest
@testable import iap2loc

/// Proves the test bundle is hosted by the app and can reach its symbols.
final class SmokeTests: XCTestCase {
    func testLanguageResolutionAndPersistence() throws {
        let suite = "iap2loc.language.tests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppLanguageStore(defaults: defaults)
        XCTAssertEqual(settings.selection, .system)
        XCTAssertEqual(AppLanguage.system.resolvedCode(preferredLanguages: ["en-US"]), "en")
        XCTAssertEqual(AppLanguage.system.resolvedCode(preferredLanguages: ["zh-Hant-TW", "en"]), "zh-Hans")
        XCTAssertEqual(AppLanguage.system.resolvedCode(preferredLanguages: ["fr-FR"]), "en")
        XCTAssertEqual(AppLanguage.system.resolvedCode(preferredLanguages: []), "en")
        settings.selection = .english
        XCTAssertEqual(AppLanguageStore(defaults: defaults).selection, .english)
        XCTAssertEqual(AppLanguage.english.resolvedCode(preferredLanguages: ["zh-Hans"]), "en")
        settings.selection = .simplifiedChinese
        XCTAssertEqual(AppLanguageStore(defaults: defaults).selection, .simplifiedChinese)
        settings.selection = .system
        XCTAssertEqual(AppLanguageStore(defaults: defaults).selection, .system)
    }

    func testLocalizedResourcesAndRuntimeValues() {
        XCTAssertEqual(L10n.text("控制台", languageCode: "en"), "Console")
        XCTAssertEqual(L10n.text("控制台", languageCode: "zh-Hans"), "控制台")
        XCTAssertEqual(L10n.text("控制台", languageCode: "unsupported"), "Console")
        let name = "User's {1} place 中文"
        XCTAssertEqual(L10n.text("定位到\(name)", languageCode: "en"), "Set target to " + name)
        XCTAssertEqual(L10n.text("配置已导入，共 \(3) 个收藏位置", languageCode: "en"),
                       "Configuration imported with 3 favorites")
        XCTAssertEqual(LocationStatus.effective.localizedTitle(languageCode: "en"), "Effective")
    }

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
