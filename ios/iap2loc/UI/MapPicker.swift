import SwiftUI
import MapKit

/// MKMapView wrapped for SwiftUI: tap to pick, long-press to delete a route vertex, and a polyline
/// for path mode. The newer SwiftUI Map API cannot report arbitrary taps on iOS 16.
struct MapPicker: UIViewRepresentable {
    var target: CLLocationCoordinate2D
    var route: [CLLocationCoordinate2D]
    var mode: TargetMode
    /// False after the user clears the target: keep the camera, hide the pin.
    var showsTarget = true
    /// Increment to ask the map to centre on the target again.
    var recenterToken: Int
    /// SwiftUI glass surfaces render above the map. Never treat their touches as map selection.
    var allowsSelection = true
    var selectionBounds: CGRect?
    var excludedRegions: [CGRect] = []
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
        map.overrideUserInterfaceStyle = .dark
        map.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        map.tintColor = UIColor(AppTheme.cyan)
        map.accessibilityIdentifier = "console.map"

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.numberOfTapsRequired = 1
        tap.delegate = context.coordinator
        tap.cancelsTouchesInView = false
        map.addGestureRecognizer(tap)

        let press = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLongPress(_:)))
        press.minimumPressDuration = 0.5
        press.delegate = context.coordinator
        map.addGestureRecognizer(press)

        context.coordinator.mapView = map
        context.coordinator.lastRecenterToken = recenterToken
        map.setRegion(MKCoordinateRegion(center: target, latitudinalMeters: 4000, longitudinalMeters: 4000), animated: false)
        return map
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        context.coordinator.parent = self
        mapView.isUserInteractionEnabled = allowsSelection

        if context.coordinator.lastRecenterToken != recenterToken {
            context.coordinator.lastRecenterToken = recenterToken
            mapView.setRegion(MKCoordinateRegion(center: target, latitudinalMeters: 4000, longitudinalMeters: 4000),
                              animated: !UIAccessibility.isReduceMotionEnabled)
        }

        context.coordinator.rebuild(on: mapView, target: target, route: route, mode: mode,
                                    showsTarget: showsTarget)
    }

    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        var parent: MapPicker
        weak var mapView: MKMapView?
        var lastRecenterToken = 0
        private var drawnRoute: [CLLocationCoordinate2D] = []
        private var drawnTarget: CLLocationCoordinate2D?
        private var drawnMode: TargetMode = .point
        private var drawnShowsTarget = true

        init(_ parent: MapPicker) {
            self.parent = parent
        }

        private func canSelect(at point: CGPoint) -> Bool {
            parent.allowsSelection && (parent.selectionBounds?.contains(point) ?? false) &&
                !parent.excludedRegions.contains { $0.contains(point) }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let window = mapView?.window else { return false }
            return canSelect(at: touch.location(in: window))
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard let mapView, let window = mapView.window, recognizer.state == .ended,
                  canSelect(at: recognizer.location(in: window)) else { return }
            let point = recognizer.location(in: mapView)
            parent.onTap(mapView.convert(point, toCoordinateFrom: mapView))
        }

        @objc func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
            guard let mapView, let window = mapView.window, recognizer.state == .began,
                  canSelect(at: recognizer.location(in: window)) else { return }
            let point = recognizer.location(in: mapView)
            parent.onLongPress(mapView.convert(point, toCoordinateFrom: mapView))
        }

        func rebuild(on mapView: MKMapView, target: CLLocationCoordinate2D,
                     route: [CLLocationCoordinate2D], mode: TargetMode, showsTarget: Bool) {
            let targetMoved = drawnTarget == nil ||
                abs((drawnTarget?.latitude ?? 0) - target.latitude) > 1e-9 ||
                abs((drawnTarget?.longitude ?? 0) - target.longitude) > 1e-9
            let routeChanged = route.count != drawnRoute.count || mode != drawnMode ||
                zip(route, drawnRoute).contains { abs($0.latitude - $1.latitude) > 1e-9 || abs($0.longitude - $1.longitude) > 1e-9 }
            let visibilityChanged = showsTarget != drawnShowsTarget

            guard targetMoved || routeChanged || visibilityChanged else { return }

            let annotations = mapView.annotations.filter { !($0 is MKUserLocation) }
            mapView.removeAnnotations(annotations)
            mapView.removeOverlays(mapView.overlays)

            if showsTarget {
                let pin = MKPointAnnotation()
                pin.coordinate = target
                pin.title = mode == .path ? "路径起点" : "目标"
                mapView.addAnnotation(pin)
            }

            if route.count >= 2 {
                let polyline = MKPolyline(coordinates: route, count: route.count)
                mapView.addOverlay(polyline)
            }

            drawnTarget = target
            drawnRoute = route
            drawnMode = mode
            drawnShowsTarget = showsTarget
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let polyline = overlay as? MKPolyline {
                let renderer = MKPolylineRenderer(polyline: polyline)
                renderer.strokeColor = UIColor(AppTheme.cyan)
                renderer.lineWidth = 5
                renderer.lineJoin = .round
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard !(annotation is MKUserLocation) else { return nil }
            let identifier = "target"
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: identifier) as? TargetAnnotationView
                ?? TargetAnnotationView(annotation: annotation, reuseIdentifier: identifier)
            view.annotation = annotation
            view.canShowCallout = false
            view.accessibilityLabel = annotation.title ?? "目标位置"
            view.accessibilityIdentifier = "console.target.marker"
            return view
        }
    }
}

/// The centre of the reticle is the exact map coordinate; no continuous animation.
private final class TargetAnnotationView: MKAnnotationView {
    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 64, height: 64)
        isAccessibilityElement = true
        let halo = UIView(frame: bounds)
        halo.backgroundColor = UIColor(AppTheme.cyan).withAlphaComponent(0.10)
        halo.layer.cornerRadius = 32
        halo.layer.borderWidth = 1
        halo.layer.borderColor = UIColor(AppTheme.cyan).withAlphaComponent(0.45).cgColor
        halo.isUserInteractionEnabled = false
        addSubview(halo)
        let core = UIView(frame: CGRect(x: 17, y: 17, width: 30, height: 30))
        core.backgroundColor = UIColor(AppTheme.accent)
        core.layer.cornerRadius = 15
        core.layer.borderColor = UIColor.white.cgColor
        core.layer.borderWidth = 2.5
        core.layer.shadowColor = UIColor(AppTheme.accent).cgColor
        core.layer.shadowOpacity = 0.6
        core.layer.shadowRadius = 10
        core.isUserInteractionEnabled = false
        addSubview(core)
        let dot = UIView(frame: CGRect(x: 28, y: 28, width: 8, height: 8))
        dot.backgroundColor = .white
        dot.layer.cornerRadius = 4
        dot.isUserInteractionEnabled = false
        addSubview(dot)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

extension CLLocationCoordinate2D {
    var isValid: Bool { CLLocationCoordinate2DIsValid(self) }
}
