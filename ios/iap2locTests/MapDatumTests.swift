import XCTest
import CoreLocation
@testable import iap2loc

final class MapDatumTests: XCTestCase {
    /// Native APIs expose WGS-84 even when the system renders regional map data.
    func testNativeMapAndDeviceCoordinatesStayUnchangedInEveryRegion() {
        for point in [GeoPoint(39.9087, 116.3975), GeoPoint(31.2304, 121.4737),
                      GeoPoint(22.3193, 114.1694), GeoPoint(51.5074, -0.1278)] {
            let native = MapDatum.map(point)
            XCTAssertEqual(native.latitude, point.latitude)
            XCTAssertEqual(native.longitude, point.longitude)
            let tap = MapDatum.wgs(fromMap: native)
            XCTAssertEqual(tap.latitude, point.latitude)
            XCTAssertEqual(tap.longitude, point.longitude)
            let fix = CLLocation(latitude: point.latitude, longitude: point.longitude)
            let device = MapDatum.wgs(fromDevice: fix)
            XCTAssertEqual(device.latitude, point.latitude)
            XCTAssertEqual(device.longitude, point.longitude)
        }
    }
    func testRepeatedNativeRoundTripsDoNotAccumulateAnOffset() {
        var point = GeoPoint(31.2304, 121.4737)
        for _ in 0..<100 { point = MapDatum.wgs(fromMap: MapDatum.map(point)) }
        XCTAssertEqual(point.latitude, 31.2304)
        XCTAssertEqual(point.longitude, 121.4737)
    }
    /// Retain the explicit transform for tagged external data; it is never applied to native fixes.
    func testExplicitGcjTransformRemainsAvailable() {
        let gcj = Gcj02.fromWgs(GeoPoint(39.9087, 116.3975))
        XCTAssertEqual(gcj.latitude, 39.910103499, accuracy: 1e-9)
        XCTAssertEqual(gcj.longitude, 116.403743573, accuracy: 1e-9)
    }
}
