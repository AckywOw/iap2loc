import XCTest
import CoreLocation
@testable import iap2loc

/// Apple Maps in mainland China is GCJ-02, the accessory streams WGS-84. These tests pin the
/// direction of that conversion in both directions: a swapped pair would put the pin ~500 m away
/// from where the phone actually shows the fix.
final class MapDatumTests: XCTestCase {
    /// Reference value produced by the same algorithm outside this code base.
    func testForwardTransformMatchesTheReference() {
        let gcj = Gcj02.fromWgs(GeoPoint(39.9087, 116.3975))
        XCTAssertEqual(gcj.latitude, 39.910103499, accuracy: 1e-9)
        XCTAssertEqual(gcj.longitude, 116.403743573, accuracy: 1e-9)
    }

    func testATapAndThePinAgreeAfterARoundTrip() {
        for point in [GeoPoint(39.9087, 116.3975), GeoPoint(31.2304, 121.4737)] {
            let onMap = MapDatum.map(point)
            let back = MapDatum.wgs(fromMap: onMap)
            XCTAssertEqual(back.latitude, point.latitude, accuracy: 1e-6)
            XCTAssertEqual(back.longitude, point.longitude, accuracy: 1e-6)
        }
    }

    /// Beijing sits north-east of its WGS-84 value, Shanghai south-east: a sign error would show up
    /// on one of them.
    func testTheOffsetKeepsItsSign() {
        let beijing = GeoPoint(39.9087, 116.3975)
        let beijingMap = MapDatum.map(beijing)
        XCTAssertGreaterThan(beijingMap.latitude, beijing.latitude)
        XCTAssertGreaterThan(beijingMap.longitude, beijing.longitude)

        let shanghai = GeoPoint(31.2304, 121.4737)
        let shanghaiMap = MapDatum.map(shanghai)
        XCTAssertLessThan(shanghaiMap.latitude, shanghai.latitude)
        XCTAssertGreaterThan(shanghaiMap.longitude, shanghai.longitude)
    }

    /// A tap is a map coordinate, so the app has to convert it: without this the target would be
    /// off by the same ~500 m it is being converted by.
    func testATapIsNotTakenLiterally() {
        let tapped = MapDatum.map(GeoPoint(31.2304, 121.4737))
        let target = MapDatum.wgs(fromMap: tapped)
        XCTAssertNotEqual(target.latitude, tapped.latitude, accuracy: 1e-4)
        XCTAssertNotEqual(target.longitude, tapped.longitude, accuracy: 1e-4)
    }

    func testOutsideChinaNothingMoves() {
        let london = GeoPoint(51.5074, -0.1278)
        let onMap = MapDatum.map(london)
        XCTAssertEqual(onMap.latitude, london.latitude, accuracy: 1e-12)
        XCTAssertEqual(onMap.longitude, london.longitude, accuracy: 1e-12)
        XCTAssertEqual(MapDatum.wgs(fromMap: onMap).latitude, london.latitude, accuracy: 1e-12)
    }
}
