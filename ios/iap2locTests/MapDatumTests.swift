import XCTest
import CoreLocation
@testable import iap2loc

final class MapDatumTests: XCTestCase {
    private let point = GeoPoint(39.9087, 116.3975)
    private func fix(_ point: GeoPoint, time: Date, now: Date, accuracy: Double = 5,
                     accessory: Bool? = true) -> ReportedLocation {
        ReportedLocation(coordinate: CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude),
                         accuracy: accuracy, timestamp: time, producedByAccessory: accessory, now: now)!
    }
    private func verified(_ projection: MapDatum.Projection, now: Date = Date()) -> MapDatum {
        var datum = MapDatum()
        let system = fix(point, time: now, now: now)
        let map = fix(projection == .gcj02 ? Gcj02.fromWgs(point) : point, time: now, now: now)
        XCTAssertTrue(datum.observe(system: system, map: map, now: now))
        return datum
    }

    func testUnverifiedMapDoesNotInferItsProjectionFromTheRegion() {
        let datum = MapDatum()
        for point in [GeoPoint(39.9087, 116.3975), GeoPoint(31.2304, 121.4737),
                      GeoPoint(22.3193, 114.1694), GeoPoint(51.5074, -0.1278)] {
            let native = datum.map(point)
            XCTAssertEqual(native.latitude, point.latitude)
            XCTAssertEqual(native.longitude, point.longitude)
            XCTAssertEqual(datum.wgs(fromMap: native), point)
            let device = CLLocation(latitude: point.latitude, longitude: point.longitude)
            XCTAssertEqual(MapDatum.wgs(fromDevice: device), point)
        }
        XCTAssertNil(datum.confirmedProjection)
    }

    func testStationaryAccessoryPairIdentifiesGcjMap() {
        let now = Date()
        let mapTime = now.addingTimeInterval(-16)
        let system = fix(point, time: now, now: now)
        let observed = GeoPoint(39.910103499, 116.403743573)
        let map = fix(observed, time: mapTime, now: now)
        var datum = MapDatum()
        // Unsynchronised observations alone are not evidence of a coordinate transform.
        XCTAssertFalse(datum.observe(system: system, map: map, now: now))
        XCTAssertTrue(datum.observe(system: system, map: map,
            stationaryTargetSince: now.addingTimeInterval(-20), now: now))
        XCTAssertEqual(datum.confirmedProjection, .gcj02)
        let rendered = datum.map(point)
        XCTAssertLessThan(Geo.distance(GeoPoint(rendered.latitude, rendered.longitude), observed), 1)
        XCTAssertLessThan(Geo.distance(datum.wgs(fromMap: map.coordinate), point), 1)
        // Rendering must not convert the independent device observation or NMEA input.
        let device = CLLocation(latitude: point.latitude, longitude: point.longitude)
        XCTAssertEqual(MapDatum.wgs(fromDevice: device), point)
        let nmea = Nmea.encode(latitude: point.latitude, longitude: point.longitude, altitudeMeters: nil,
            bearingDegrees: nil, speedMetersPerSecond: nil, accuracyMeters: 5, quality: 1, satellites: 8, utc: now)
        XCTAssertTrue(nmea.contains(",3954.5220,N,11623.8500,E,"))
    }

    func testNearlySimultaneousGpsObservationsCanVerifyTheMapBeforeStreaming() {
        let now = Date()
        var datum = MapDatum()
        XCTAssertTrue(datum.observe(
            system: fix(point, time: now, now: now, accessory: false),
            map: fix(Gcj02.fromWgs(point), time: now.addingTimeInterval(-1), now: now, accessory: false), now: now))
        XCTAssertEqual(datum.confirmedProjection, .gcj02)
    }

    func testStaleInvisibleAndDifferentSourcePairsNeverSelectAProjection() {
        let now = Date()
        let system = fix(point, time: now, now: now)
        let shifted = Gcj02.fromWgs(point)
        for map in [fix(shifted, time: now.addingTimeInterval(-31), now: now),
                    fix(shifted, time: now, now: now, accuracy: 1000),
                    fix(shifted, time: now, now: now, accessory: false),
                    fix(shifted, time: now.addingTimeInterval(-10), now: now)] {
            var datum = MapDatum()
            XCTAssertFalse(datum.observe(system: system, map: map, now: now))
            XCTAssertNil(datum.confirmedProjection)
        }
        var datum = MapDatum()
        XCTAssertFalse(datum.observe(system: system,
            map: fix(shifted, time: now.addingTimeInterval(-16), now: now),
            stationaryTargetSince: now.addingTimeInterval(-10), now: now), "old target observations must not calibrate a new target")
    }

    func testUnrelatedLocationMismatchDoesNotSelectGcj() {
        let now = Date()
        var datum = MapDatum()
        XCTAssertFalse(datum.observe(system: fix(point, time: now, now: now),
            map: fix(GeoPoint(40.0, 116.6), time: now, now: now), now: now))
        XCTAssertNil(datum.confirmedProjection)
    }

    func testProjectionCanReturnToWgsWhenNewObservationsConfirmIt() {
        let now = Date()
        var datum = verified(.gcj02, now: now)
        let system = fix(point, time: now, now: now)
        XCTAssertTrue(datum.observe(system: system, map: system, now: now))
        XCTAssertEqual(datum.confirmedProjection, .wgs84)
        XCTAssertEqual(datum.map(point).latitude, point.latitude)
        XCTAssertEqual(datum.map(point).longitude, point.longitude)
    }

    func testMapPicksAndRoutesRoundTripWithoutRepeatedConversion() {
        let datum = verified(.gcj02)
        for point in [point, GeoPoint(31.2304, 121.4737, 12), GeoPoint(51.5074, -0.1278)] {
            let native = datum.map(point)
            let selected = NativeMapSelection(native: GeoPoint(native.latitude, native.longitude, point.altitude), applied: point)
            for _ in 0..<100 {
                let resolved = selected.resolved(in: datum)
                XCTAssertLessThan(Geo.distance(resolved, point), 0.1)
                XCTAssertEqual(resolved.altitude, point.altitude)
                let displayed = datum.map(resolved)
                XCTAssertEqual(displayed.latitude, native.latitude, accuracy: 1e-7)
                XCTAssertEqual(displayed.longitude, native.longitude, accuracy: 1e-7)
            }
        }
    }

    func testNativeSelectionMadeBeforeVerificationKeepsTheSelectedMapPlace() {
        let unknown = MapDatum()
        let verified = verified(.gcj02)
        let native = verified.map(point)
        let raw = GeoPoint(native.latitude, native.longitude)
        var selection = NativeMapSelection(native: raw, applied: unknown.wgs(fromMap: raw))
        XCTAssertGreaterThan(Geo.distance(selection.applied, point), 500)
        selection.applied = selection.resolved(in: verified)
        XCTAssertLessThan(Geo.distance(selection.applied, point), 0.1)
        XCTAssertEqual(selection.native, raw)
    }

    func testExplicitGcjTransformMatchesTheExistingReference() {
        let gcj = Gcj02.fromWgs(GeoPoint(39.9087, 116.3975))
        XCTAssertEqual(gcj.latitude, 39.910103499, accuracy: 1e-9)
        XCTAssertEqual(gcj.longitude, 116.403743573, accuracy: 1e-9)
    }
    func testSwitchBackToGcjBeforeStreamingUsesHistoricalGpsSample() {
        let now = Date()
        let sampled = now.addingTimeInterval(-16)
        let moved = GeoPoint(point.latitude + 0.01, point.longitude + 0.01)
        let history = [fix(point, time: sampled, now: now, accessory: false),
                       fix(moved, time: now, now: now, accessory: false)]
        let map = fix(Gcj02.fromWgs(point), time: sampled, now: now, accessory: false)
        var datum = verified(.wgs84, now: now)
        // The latest location is different; only the timestamp-matched GPS fix is relevant.
        XCTAssertTrue(datum.observe(systemHistory: history, map: map, now: now))
        XCTAssertEqual(datum.confirmedProjection, .gcj02)
        XCTAssertLessThan(Geo.distance(datum.wgs(fromMap: map.coordinate), point), 0.1)
    }

    func testStillGpsHistoryBridgesUnequalSamplingCadenceWithoutStartingLocation() {
        let now = Date()
        let history = [10.0, 5.0, 0.0].map {
            fix(point, time: now.addingTimeInterval(-$0), now: now, accessory: false)
        }
        let map = fix(Gcj02.fromWgs(point), time: now.addingTimeInterval(-7.5), now: now, accessory: false)
        var datum = verified(.wgs84, now: now)
        XCTAssertTrue(datum.observe(systemHistory: history, map: map, now: now))
        XCTAssertEqual(datum.confirmedProjection, .gcj02)
    }

    func testMovingOrUncoveredGpsHistoryDoesNotGuessProjection() {
        let now = Date()
        let map = fix(Gcj02.fromWgs(point), time: now.addingTimeInterval(-7.5), now: now, accessory: false)
        let moved = GeoPoint(point.latitude + 0.01, point.longitude + 0.01)
        let moving = [fix(point, time: now.addingTimeInterval(-10), now: now, accessory: false),
                      fix(moved, time: now.addingTimeInterval(-5), now: now, accessory: false),
                      fix(moved, time: now, now: now, accessory: false)]
        var datum = MapDatum()
        XCTAssertFalse(datum.observe(systemHistory: moving, map: map, now: now))
        XCTAssertFalse(datum.observe(systemHistory: [fix(point, time: now, now: now, accessory: false)], map: map, now: now))
        XCTAssertNil(datum.confirmedProjection)
    }

    func testLocationHistoryIsBoundedAndExpires() {
        let now = Date()
        var history = LocationFixHistory()
        let samples = (0..<600).map { fix(point, time: now.addingTimeInterval(-Double($0) / 100), now: now) }
        history.record(samples, now: now)
        XCTAssertEqual(history.fixes.count, 512)
        history.record([samples[0]], now: now)
        XCTAssertEqual(history.fixes.count, 512)
        XCTAssertEqual(history.fixes.last, samples[0])
        history.record([], now: now.addingTimeInterval(31))
        XCTAssertTrue(history.fixes.isEmpty)
    }

    func testCoarseGpsWithMissingMapMetadataCanVerifyGcjBeforeStreaming() {
        let now = Date()
        let system = fix(point, time: now, now: now, accuracy: 65, accessory: false)
        let map = fix(Gcj02.fromWgs(point), time: now, now: now, accuracy: 65, accessory: nil)
        var datum = verified(.wgs84, now: now)
        XCTAssertTrue(datum.observe(systemHistory: [system], map: map, now: now))
        XCTAssertEqual(datum.confirmedProjection, .gcj02)
        // Coordinate-frame verification never changes or invents accessory provenance.
        XCTAssertEqual(system.producedByAccessory, false)
        XCTAssertNil(map.producedByAccessory)
    }

}
