import Foundation
import XCTest
@testable import iap2loc

final class LocationTargetTests: XCTestCase {
    func testRandomParametersNeverRewriteTheSelectedCoordinates() {
        var roll = 0
        let target = LocationTarget(latitude: 31.2304, longitude: 121.4737, clock: { 0 }, random: {
            roll += 1
            return Double(roll % 8 + 1) / 10
        })
        let selected = GeoPoint(31.2304, 121.4737)
        for update in [TargetUpdate(jitterMeters: 50),
                       TargetUpdate(jitterAltitude: true, altitudeMin: 5, altitudeMax: 20),
                       TargetUpdate(jitterAccuracy: true, accuracyMin: 3, accuracyMax: 12)] {
            target.apply(update)
            let state = target.snapshot()
            XCTAssertEqual(state.latitude, selected.latitude)
            XCTAssertEqual(state.longitude, selected.longitude)
            let sent = target.next()
            XCTAssertEqual(sent.latitude, state.resolvedLatitude)
            XCTAssertEqual(sent.longitude, state.resolvedLongitude)
            let distance = Geo.distance(selected, GeoPoint(sent.latitude, sent.longitude))
            XCTAssertGreaterThan(distance, 0)
            XCTAssertLessThanOrEqual(distance, 50.1)
        }
    }

    func testPointOffsetUsesOneRandomVectorPerExplicitStart() {
        var draws = 0
        let target = LocationTarget(latitude: 31, longitude: 121, clock: { 0 }, random: {
            draws += 1
            return Double(draws % 8 + 1) / 10
        })
        target.apply(TargetUpdate(jitterMeters: 50))
        target.rerollPointOffset()
        XCTAssertEqual(draws, 4)
        let first = target.next()
        target.apply(TargetUpdate(altitude: 25, accuracy: 8))
        XCTAssertEqual(draws, 4)
        XCTAssertEqual(target.next().latitude, first.latitude)
        XCTAssertEqual(target.next().longitude, first.longitude)
        target.apply(TargetUpdate(jitterMeters: 30))
        XCTAssertEqual(draws, 4, "radius edits resize the same vector without choosing another location")
        let resized = target.next()
        let origin = GeoPoint(31, 121)
        XCTAssertEqual(Geo.distance(origin, GeoPoint(resized.latitude, resized.longitude)) /
                       Geo.distance(origin, GeoPoint(first.latitude, first.longitude)), 0.6, accuracy: 0.001)
        target.rerollPointOffset()
        XCTAssertEqual(draws, 6)
        let second = target.next()
        XCTAssertNotEqual(second.latitude, resized.latitude)
        XCTAssertLessThanOrEqual(Geo.distance(origin, GeoPoint(second.latitude, second.longitude)), 30.01)
        XCTAssertEqual(target.next().latitude, second.latitude)
        XCTAssertEqual(target.snapshot().latitude, 31)
        XCTAssertEqual(target.snapshot().longitude, 121)
    }

    func testAutomaticAccuracyCanClearAPreviouslyFixedValue() {
        let target = LocationTarget(latitude: 31, longitude: 121)
        target.apply(TargetUpdate(accuracy: 42))
        XCTAssertEqual(target.next().accuracyMeters, 42)
        target.apply(TargetUpdate(clearAccuracy: true))
        XCTAssertNil(target.snapshot().accuracy)
        XCTAssertNil(target.next().accuracyMeters)
    }

    func testJitterIsRolledOncePerChange() {
        let target = LocationTarget(latitude: 10, longitude: 20, clock: { 0 }, random: { 0.5 })
        target.apply(TargetUpdate(
            jitterMeters: 50,
            jitterAccuracy: true,
            accuracyMin: 3,
            accuracyMax: 12,
            jitterAltitude: true,
            altitudeMin: 5,
            altitudeMax: 20
        ))

        let first = target.next()
        let second = target.next()
        XCTAssertEqual(first.latitude, second.latitude)
        XCTAssertEqual(first.longitude, second.longitude)
        XCTAssertNotEqual(first.latitude, 10)
        XCTAssertNotNil(first.accuracyMeters)

        // Re-sending identical values must not re-roll behind the user's back.
        target.apply(TargetUpdate(jitterMeters: 50, jitterAccuracy: true))
        let third = target.next()
        XCTAssertEqual(first.latitude, third.latitude)
    }

    func testPathAdvancesWithTheClock() {
        var now: Int64 = 0
        let target = LocationTarget(latitude: 0, longitude: 0, clock: { now }, random: { 0.5 })
        target.apply(TargetUpdate(
            mode: .path,
            route: [RouteVertex(GeoPoint(0, 0)), RouteVertex(GeoPoint(0, 0.01))],
            pathSpeedMps: 10,
            pathLoop: false
        ))

        target.setPathActive(true)
        let start = target.next()
        XCTAssertEqual(start.longitude, 0, accuracy: 1e-6)

        now = 30_000 // 30 s at 10 m/s is about 300 m, i.e. 0.0027 degrees at the equator
        let moved = target.next()
        XCTAssertGreaterThan(moved.longitude, 0.001)
        XCTAssertEqual(moved.bearingDegrees ?? 0, 90, accuracy: 1)
        XCTAssertEqual(moved.speedMetersPerSecond ?? 0, 10, accuracy: 0.001)

        // Past the end the fix stays at the last vertex.
        now = 600_000
        let end = target.next()
        XCTAssertEqual(end.longitude, 0.01, accuracy: 1e-6)
    }

    func testPointModeIgnoresTheRoute() {
        let target = LocationTarget(latitude: 35, longitude: 139, clock: { 0 }, random: { 0.5 })
        target.apply(TargetUpdate(
            mode: .point,
            route: [RouteVertex(GeoPoint(0, 0)), RouteVertex(GeoPoint(0, 1))],
            latitude: 31.2304,
            longitude: 121.4737
        ))

        let fix = target.next()
        XCTAssertEqual(fix.latitude, 31.2304, accuracy: 1e-9)
        XCTAssertEqual(fix.longitude, 121.4737, accuracy: 1e-9)
    }

    func testCoordinatesAreClamped() {
        let target = LocationTarget(latitude: 200, longitude: 540, clock: { 0 }, random: { 0.5 })
        let fix = target.next()
        XCTAssertEqual(fix.latitude, 90, accuracy: 1e-9)
        XCTAssertEqual(fix.longitude, 180, accuracy: 1e-9)
    }
}

final class AppConfigTests: XCTestCase {
    func testConfigRoundTrip() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("iap2loc-tests-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let url = directory.appendingPathComponent("iap2loc.json")
        let config = AppConfig.load(url)
        XCTAssertEqual(config.effectiveProfile.serial, AccessoryProfile.standard.serial)

        config.prepareForRun(localAdapter: [0x3C, 0x22, 0xFB, 0x01, 0x02, 0x03])
        let serial = config.effectiveProfile.serial
        XCTAssertTrue(serial.hasPrefix("LC"))
        XCTAssertEqual(serial.count, 14)
        XCTAssertNotNil(config.effectiveProfile.adapterAddress)

        config.addFavorite(name: "家", latitude: 31.2304, longitude: 121.4737, altitude: 10, accuracy: 5)
        XCTAssertEqual(config.favoritesSnapshot.count, 1)

        let reloaded = AppConfig.load(url)
        XCTAssertEqual(reloaded.effectiveProfile.serial, serial)
        XCTAssertEqual(reloaded.favoritesSnapshot.count, 1)
        XCTAssertEqual(reloaded.favoritesSnapshot[0].name, "家")
        XCTAssertEqual(reloaded.favoritesSnapshot[0].latitude, 31.2304, accuracy: 1e-9)

        let id = try XCTUnwrap(reloaded.favoritesSnapshot.first?.id)
        XCTAssertTrue(reloaded.removeFavorite(id: id))
        XCTAssertTrue(reloaded.favoritesSnapshot.isEmpty)
    }

    func testBrokenFileFallsBackToDefaults() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("iap2loc-tests-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let url = directory.appendingPathComponent("iap2loc.json")
        try Data("not json".utf8).write(to: url)
        let config = AppConfig.load(url)
        XCTAssertEqual(config.effectiveProfile.serial, AccessoryProfile.standard.serial)
    }

    func testDesktopConfigurationExportImportAndInvalidImportAreAtomic() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let original = AppConfig.load(directory.appendingPathComponent("first.json"))
        original.addFavorite(name: "办公室", latitude: 31.2, longitude: 121.4, altitude: 20, accuracy: nil)
        original.update(randomizeIdentity: false, randomizeAdapter: true)
        let data = try original.exportData()
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(root.keys), ["randomizeIdentity", "randomizeAdapter", "accessory", "favorites"])
        let imported = AppConfig.load(directory.appendingPathComponent("second.json"))
        try imported.importData(data)
        XCTAssertEqual(imported.favoritesSnapshot, original.favoritesSnapshot)
        XCTAssertFalse(imported.randomizeIdentity)
        XCTAssertEqual(try imported.exportData(), data)
        let saved = try Data(contentsOf: imported.file)
        XCTAssertThrowsError(try imported.importData(Data("{\"favorites\":[]}".utf8)))
        XCTAssertEqual(try Data(contentsOf: imported.file), saved)
        XCTAssertEqual(imported.favoritesSnapshot, original.favoritesSnapshot)
    }

    func testAddressParsing() {
        XCTAssertEqual(AccessoryProfile.parseAddress("AA:BB:CC:DD:EE:FF"), [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF])
        XCTAssertNil(AccessoryProfile.parseAddress("AA:BB:CC"))
        XCTAssertNil(AccessoryProfile.parseAddress("GG:BB:CC:DD:EE:FF"))
        XCTAssertNil(AccessoryProfile.parseAddress(""))
    }
}
