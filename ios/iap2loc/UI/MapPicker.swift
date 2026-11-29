import SwiftUI
import MapKit

/// MKMapView wrapped for SwiftUI: tap to pick, long-press to delete a route vertex, and a polyline
/// for path mode. The newer SwiftUI Map API cannot report arbitrary taps on iOS 16.
struct MapPicker: UIViewRepresentable {
    var target: CLLocationCoordinate2D
    var route: [CLLocationCoordinate2D]
    var mode: TargetMode
    /// Increment to ask the map to centre on the target again.
    var recenterToken: Int
    var onTap: (CLLocationCoordinate2D) -> Void
    var onLongPress: (CLLocationCoordinate2D) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView(frame: .zero)
        map.delegate = context.coordinator
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        map.showsCompass = false
        map.pointOfInterestFilter = .excludingAll

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.numberOfTapsRequired = 1
        map.addGestureRecognizer(tap)

        let press = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLongPress(_:)))
        press.minimumPressDuration = 0.5
        map.addGestureRecognizer(press)

        context.coordinator.mapView = map
        context.coordinator.lastRecenterToken = recenterToken
        map.setRegion(MKCoordinateRegion(center: target, latitudinalMeters: 4000, longitudinalMeters: 4000), animated: false)
        return map
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        context.coordinator.parent = self

        if context.coordinator.lastRecenterToken != recenterToken {
            context.coordinator.lastRecenterToken = recenterToken
            mapView.setRegion(MKCoordinateRegion(center: target, latitudinalMeters: 4000, longitudinalMeters: 4000),
                              animated: true)
        }

        context.coordinator.rebuild(on: mapView, target: target, route: route, mode: mode)
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: MapPicker
        weak var mapView: MKMapView?
        var lastRecenterToken = 0
        private var drawnRoute: [CLLocationCoordinate2D] = []
        private var drawnTarget: CLLocationCoordinate2D?
        private var drawnMode: TargetMode = .point

        init(_ parent: MapPicker) {
            self.parent = parent
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard let mapView, recognizer.state == .ended else { return }
            let point = recognizer.location(in: mapView)
            parent.onTap(mapView.convert(point, toCoordinateFrom: mapView))
        }

        @objc func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
            guard let mapView, recognizer.state == .began else { return }
            let point = recognizer.location(in: mapView)
            parent.onLongPress(mapView.convert(point, toCoordinateFrom: mapView))
        }

        func rebuild(on mapView: MKMapView, target: CLLocationCoordinate2D,
                     route: [CLLocationCoordinate2D], mode: TargetMode) {
            let targetMoved = drawnTarget == nil ||
                abs((drawnTarget?.latitude ?? 0) - target.latitude) > 1e-9 ||
                abs((drawnTarget?.longitude ?? 0) - target.longitude) > 1e-9
            let routeChanged = route.count != drawnRoute.count || mode != drawnMode

            guard targetMoved || routeChanged else { return }

            let annotations = mapView.annotations.filter { !($0 is MKUserLocation) }
            mapView.removeAnnotations(annotations)
            mapView.removeOverlays(mapView.overlays)

            let pin = MKPointAnnotation()
            pin.coordinate = target
            pin.title = mode == .path ? "路径起点" : "目标"
            mapView.addAnnotation(pin)

            if route.count >= 2 {
                let polyline = MKPolyline(coordinates: route, count: route.count)
                mapView.addOverlay(polyline)
            }

            drawnTarget = target
            drawnRoute = route
            drawnMode = mode
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let polyline = overlay as? MKPolyline {
                let renderer = MKPolylineRenderer(polyline: polyline)
                renderer.strokeColor = UIColor.systemBlue
                renderer.lineWidth = 4
                renderer.lineJoin = .round
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard !(annotation is MKUserLocation) else { return nil }
            let identifier = "target"
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: identifier) as? MKMarkerAnnotationView
                ?? MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: identifier)
            view.annotation = annotation
            view.markerTintColor = .systemRed
            view.canShowCallout = false
            view.animatesWhenAdded = false
            return view
        }
    }
}

extension CLLocationCoordinate2D {
    var isValid: Bool { CLLocationCoordinate2DIsValid(self) }
}
