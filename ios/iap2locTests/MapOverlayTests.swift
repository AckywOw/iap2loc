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
    func testSystemLocationUsesTheNativeViewWithoutFabricatingAFix() throws {
        let point = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
        let picker = MapPicker(target: point, route: [], mode: .point, recenterToken: 0, onTap: { _ in }, onLongPress: { _ in })
        let coordinator = picker.makeCoordinator()
        let map = MKMapView()
        let view = try XCTUnwrap(coordinator.mapView(map, viewFor: map.userLocation))
        XCTAssertTrue(view is MKUserLocationView)
        XCTAssertEqual(view.accessibilityIdentifier, "console.reported.marker")
        XCTAssertTrue(view.isHidden, "no native fix means no invented user marker")
        XCTAssertNil(map.userLocation.location)
        XCTAssertEqual(map.userTrackingMode, .none, "showing a system dot must not force camera tracking")
    }
}
