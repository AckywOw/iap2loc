import XCTest
@testable import iap2loc

final class ManufacturerTests: XCTestCase {
    func testLegacyConfigMigratesOnlyManufacturerAndWirePayloadUsesIt() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("config.json")
        let accessory: [String: Any] = ["name": "My Device", "model": "Custom1,2", "manufacturer": "carplay-loc",
                                      "serial": "KEEP123", "firmware": "2.3", "hardware": "4.5"]
        try JSONSerialization.data(withJSONObject: ["accessory": accessory, "randomizeIdentity": false]).write(to: file)
        let config = AppConfig.load(file)
        let profile = config.effectiveProfile
        XCTAssertEqual(profile.manufacturer, "iap2loc")
        XCTAssertEqual(profile.name, "My Device")
        XCTAssertEqual(profile.serial, "KEEP123")
        XCTAssertEqual(profile.model, "Custom1,2")
        XCTAssertEqual(profile.firmware, "2.3")
        XCTAssertEqual(profile.hardware, "4.5")
        XCTAssertEqual(AppConfig.load(file).effectiveProfile, profile)
        let payload = Identification.buildVirtual(profile.toIdentity())
        let parameters = try Csm.parseParams(payload, start: 0, count: payload.count)
        XCTAssertEqual(String(bytes: (parameters[2] ?? []).dropLast(), encoding: .utf8), "iap2loc")
    }
}
