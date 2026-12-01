import XCTest
import MapKit
@testable import iap2loc

@MainActor
final class MapOverlayTests: XCTestCase {
    private func polylines(_ map: MKMapView) -> [MKPolyline] {
        map.overlays.compactMap { $0 as? MKPolyline }
    }

    private func accuracyCircles(_ map: MKMapView) -> [AccuracyCircle] {
        map.overlays.compactMap { $0 as? AccuracyCircle }
    }

    func testRouteDisappearsInPointModeAndReappearsFromRetainedData() {
        let point = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
        let route = [point, CLLocationCoordinate2D(latitude: 31.2314, longitude: 121.4757)]
        let picker = MapPicker(target: point, route: route, mode: .path, recenterToken: 0, onTap: { _ in }, onLongPress: { _ in })
        let coordinator = picker.makeCoordinator()
        let map = MKMapView()
        for _ in 0..<5 {
            coordinator.rebuild(on: map, target: point, route: route, mode: .path, showsTarget: true)
            XCTAssertEqual(polylines(map).count, 1)
            coordinator.rebuild(on: map, target: point, route: route, mode: .point, showsTarget: true)
            XCTAssertTrue(polylines(map).isEmpty)
            XCTAssertEqual(map.annotations.filter { $0 is TargetAnnotation }.count, 1)
        }
        coordinator.rebuild(on: map, target: point, route: [point], mode: .path, showsTarget: true)
        XCTAssertTrue(polylines(map).isEmpty)
    }

    /// The precision ring is geographic, so its radius is the configured accuracy in metres rather
    /// than a fixed number of points. That is what makes it follow the camera and the config.
    func testAccuracyCircleUsesTheConfiguredRadiusAndIsReplaced() {
        let point = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
        let picker = MapPicker(target: point, route: [], mode: .point, recenterToken: 0, onTap: { _ in }, onLongPress: { _ in })
        let coordinator = picker.makeCoordinator()
        let map = MKMapView()

        coordinator.rebuild(on: map, target: point, route: [], mode: .point, showsTarget: true, accuracyMeters: 12)
        let first = accuracyCircles(map)
        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(first.first?.radius ?? 0, 12, accuracy: 0.001)
        XCTAssertEqual(first.first?.coordinate.latitude ?? 0, point.latitude, accuracy: 1e-9)

        // A new configured accuracy must resize the single ring, not stack a second one.
        coordinator.rebuild(on: map, target: point, route: [], mode: .point, showsTarget: true, accuracyMeters: 40)
        XCTAssertEqual(accuracyCircles(map).map(\.radius), [40])

        // Geographic bounds stay the same across camera zooms; their screen projection changes.
        let ring = accuracyCircles(map)[0]
        map.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        map.setRegion(MKCoordinateRegion(center: point, latitudinalMeters: 1000, longitudinalMeters: 1000), animated: false)
        let near = map.convert(MKCoordinateRegion(ring.boundingMapRect), toRectTo: map).width
        map.setRegion(MKCoordinateRegion(center: point, latitudinalMeters: 10000, longitudinalMeters: 10000), animated: false)
        let far = map.convert(MKCoordinateRegion(ring.boundingMapRect), toRectTo: map).width
        XCTAssertGreaterThan(near, far * 3)
        XCTAssertEqual(ring.radius, 40, accuracy: 0.001)

        // An unset accuracy removes the ring instead of leaving the previous radius behind.
        coordinator.rebuild(on: map, target: point, route: [], mode: .point, showsTarget: true, accuracyMeters: nil)
        XCTAssertTrue(accuracyCircles(map).isEmpty)

        // A cleared target must not keep a ring around a position that is no longer streamed.
        coordinator.rebuild(on: map, target: point, route: [], mode: .point, showsTarget: true, accuracyMeters: 8)
        XCTAssertEqual(accuracyCircles(map).count, 1)
        coordinator.rebuild(on: map, target: point, route: [], mode: .point, showsTarget: false, accuracyMeters: 8)
        XCTAssertTrue(accuracyCircles(map).isEmpty)
    }

    func testTargetMarkerUsesANativeDotSizedFootprint() throws {
        let point = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
        let picker = MapPicker(target: point, route: [], mode: .point, recenterToken: 0,
                               onTap: { _ in }, onLongPress: { _ in })
        let coordinator = picker.makeCoordinator()
        let map = MKMapView()
        let pin = TargetAnnotation()
        pin.coordinate = point
        let view = try XCTUnwrap(coordinator.mapView(map, viewFor: pin))
        XCTAssertEqual(view.bounds.width, 22)
        XCTAssertEqual(view.bounds.height, 22)
    }

    func testSystemLocationUsesTheNativeViewWithoutFabricatingAFix() throws {
        let point = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
        let picker = MapPicker(target: point, route: [], mode: .point, recenterToken: 0, onTap: { _ in }, onLongPress: { _ in })
        let coordinator = picker.makeCoordinator()
        let map = MKMapView()
        let view = try XCTUnwrap(coordinator.mapView(map, viewFor: map.userLocation))
        XCTAssertTrue(view is MKUserLocationView)
        XCTAssertFalse(view.canShowCallout)
        XCTAssertFalse(view.isEnabled, "tapping a system dot must not open the avatar")
        XCTAssertEqual(view.accessibilityIdentifier, "console.reported.marker")
        XCTAssertTrue(view.isHidden, "no native fix means no invented user marker")
        XCTAssertNil(map.userLocation.location)
        XCTAssertEqual(map.userTrackingMode, .none, "showing a system dot must not force camera tracking")
    }
    func testMapDiagnosticsKeepNativeFixSeparateFromItsRenderedPosition() throws {
        let now = Date()
        let coordinate = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
        let location = CLLocation(coordinate: coordinate, altitude: 0, horizontalAccuracy: 5,
                                  verticalAccuracy: 5, timestamp: now)
        let marker = CLLocationCoordinate2D(latitude: 31.2274, longitude: 121.4787)
        let sample = try XCTUnwrap(MapLocationObservation(location: location, markerCoordinate: marker, now: now))
        XCTAssertEqual(sample.fix.latitude, coordinate.latitude)
        XCTAssertEqual(sample.fix.longitude, coordinate.longitude)
        XCTAssertEqual(sample.fix.timestamp, now)
        XCTAssertEqual(sample.markerPoint, GeoPoint(marker.latitude, marker.longitude))
        XCTAssertEqual(Geo.distance(GeoPoint(coordinate.latitude, coordinate.longitude), sample.fix.point), 0)
        XCTAssertGreaterThan(Geo.distance(sample.fix.point, try XCTUnwrap(sample.markerPoint)), 400)
    }

    func testMapDiagnosticsNeverInventAnUnavailableLocation() throws {
        XCTAssertNil(MapLocationObservation(location: nil, markerCoordinate: nil))
        let location = CLLocation(latitude: 31.2304, longitude: 121.4737)
        let sample = try XCTUnwrap(MapLocationObservation(location: location,
            markerCoordinate: CLLocationCoordinate2D(latitude: 1000, longitude: 1000)))
        XCTAssertNil(sample.markerPoint)
        XCTAssertEqual(sample.fix.latitude, 31.2304)
    }

    func testCameraRecenterPreservesTargetAndZoom() throws {
        let target = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
        let system = CLLocationCoordinate2D(latitude: 31.24, longitude: 121.49)
        let picker = MapPicker(target: target, route: [], mode: .point, recenterToken: 0,
                               onTap: { _ in }, onLongPress: { _ in })
        let coordinator = picker.makeCoordinator()
        let map = MKMapView(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        coordinator.rebuild(on: map, target: target, route: [], mode: .point, showsTarget: true)
        map.setRegion(MKCoordinateRegion(center: target, latitudinalMeters: 2000, longitudinalMeters: 2000), animated: false)
        let span = map.region.span.longitudeDelta
        coordinator.recenter(on: map, target: target, cameraCenter: system, animated: false)
        XCTAssertEqual(map.centerCoordinate.latitude, system.latitude, accuracy: 1e-5)
        XCTAssertEqual(map.centerCoordinate.longitude, system.longitude, accuracy: 1e-5)
        XCTAssertEqual(map.region.span.longitudeDelta, span, accuracy: 1e-5)
        let pin = try XCTUnwrap(map.annotations.first { $0 is TargetAnnotation })
        XCTAssertEqual(pin.coordinate.latitude, target.latitude)
        XCTAssertEqual(pin.coordinate.longitude, target.longitude)
    }

}
