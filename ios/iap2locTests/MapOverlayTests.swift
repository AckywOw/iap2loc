import XCTest
import MapKit
@testable import iap2loc

@MainActor
final class MapOverlayTests: XCTestCase {
    func testRouteDisappearsInPointModeAndReappearsFromRetainedData() {
        let point = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
        let route = [point, CLLocationCoordinate2D(latitude: 31.2314, longitude: 121.4757)]
        let picker = MapPicker(target: point, route: route, mode: .path, recenterToken: 0, onTap: { _ in }, onLongPress: { _ in })
        let coordinator = picker.makeCoordinator()
        let map = MKMapView()
        for _ in 0..<5 {
            coordinator.rebuild(on: map, target: point, route: route, mode: .path, showsTarget: true)
            XCTAssertEqual(map.overlays.filter { $0 is MKPolyline }.count, 1)
            coordinator.rebuild(on: map, target: point, route: route, mode: .point, showsTarget: true)
            XCTAssertTrue(map.overlays.isEmpty)
            XCTAssertEqual(map.annotations.filter { $0 is TargetAnnotation }.count, 1)
        }
        coordinator.rebuild(on: map, target: point, route: [point], mode: .path, showsTarget: true)
        XCTAssertTrue(map.overlays.isEmpty)
    }
    func testReportedPinSurvivesTargetAndRouteChangesWithoutCoordinateOffsets() throws {
        let point = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
        let picker = MapPicker(target: point, route: [], mode: .point, recenterToken: 0, onTap: { _ in }, onLongPress: { _ in })
        let coordinator = picker.makeCoordinator()
        let map = MKMapView()
        let location = CLLocation(coordinate: point, altitude: 0, horizontalAccuracy: 10, verticalAccuracy: 1, timestamp: Date())
        coordinator.updateReported(on: map, fix: ReportedLocation(location))
        coordinator.rebuild(on: map, target: point, route: [], mode: .point, showsTarget: true)
        let reported = try XCTUnwrap(map.annotations.first { $0 is ReportedAnnotation })
        XCTAssertEqual(reported.coordinate.latitude, point.latitude)
        XCTAssertEqual(reported.coordinate.longitude, point.longitude)
        XCTAssertEqual(map.annotations.count, 2)
        let changed = CLLocationCoordinate2D(latitude: 40, longitude: 116)
        coordinator.rebuild(on: map, target: changed, route: [point, changed], mode: .path, showsTarget: true)
        XCTAssertEqual(map.annotations.filter { $0 is ReportedAnnotation }.count, 1)
        XCTAssertEqual(reported.coordinate.latitude, point.latitude)
        XCTAssertEqual(map.overlays.filter { $0 is MKCircle }.count, 1)
        coordinator.rebuild(on: map, target: changed, route: [point, changed], mode: .point, showsTarget: false)
        XCTAssertEqual(map.annotations.count, 1)
        XCTAssertEqual(map.overlays.filter { $0 is MKCircle }.count, 1)
        XCTAssertEqual(map.overlays.filter { $0 is MKPolyline }.count, 0)
        coordinator.updateReported(on: map, fix: nil)
        XCTAssertTrue(map.annotations.isEmpty)
        XCTAssertTrue(map.overlays.isEmpty)
    }
}
