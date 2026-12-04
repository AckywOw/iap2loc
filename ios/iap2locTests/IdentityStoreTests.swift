import XCTest
@testable import iap2loc

final class IdentityStoreTests: XCTestCase {
    private final class Provider: ProvisionedIdentityProvider {
        let name = "test-provider"
        let warning: String? = nil
        let report: IdentityReport? = nil
        let statusDescription = "test"
        var resolutions = 0
        func prime() {}
        func resolve(_ directory: String?) throws -> ResolvedIdentity {
            resolutions += 1
            return ResolvedIdentity(signer: nil, description: "test-provider")
        }
    }

    func testPublicBuildContainsNoProvisionedIdentity() { XCTAssertNil(ProvisionedIdentity.load()) }

    func testImportedFilesTakePrecedenceAndPartialImportsNeverMixProviders() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let provider = Provider()
        let store = IdentityStore(directory: directory, provisioned: provider)
        XCTAssertTrue(store.usingProvisioned)
        XCTAssertFalse(store.hasValidCredentials(), "no certificate report must never appear authenticated")
        _ = try store.resolve(nil)
        XCTAssertEqual(provider.resolutions, 1)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: store.keyURL)
        store.refresh()
        XCTAssertFalse(store.usingProvisioned)
        XCTAssertNil(try store.resolve(nil).signer)
        XCTAssertEqual(provider.resolutions, 1)
        try Data([4, 5, 6]).write(to: store.certificateURL)
        store.refresh()
        XCTAssertThrowsError(try store.resolve(nil), "invalid imported files must not silently fall back")
        XCTAssertEqual(provider.resolutions, 1)
        store.delete()
        XCTAssertTrue(store.usingProvisioned)
        _ = try store.resolve(nil)
        XCTAssertEqual(provider.resolutions, 2)
    }
}
