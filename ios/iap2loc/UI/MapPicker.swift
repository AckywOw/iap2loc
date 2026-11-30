import SwiftUI
import MapKit

/// MKMapView wrapped for SwiftUI: tap to pick, long-press to delete a route vertex, and a polyline
/// for path mode. The newer SwiftUI Map API cannot report arbitrary taps on iOS 16.
struct MapPicker: UIViewRepresentable {
    @Environment(\.colorScheme) private var colorScheme
    var target: CLLocationCoordinate2D
    var route: [CLLocationCoordinate2D]
    var mode: TargetMode
    /// False after the user clears the target: keep the camera, hide the pin.
    var showsTarget = true
    var reportedLocation: ReportedLocation? = nil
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
        map.overrideUserInterfaceStyle = colorScheme == .dark ? .dark : .light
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
        mapView.overrideUserInterfaceStyle = colorScheme == .dark ? .dark : .light
        mapView.isUserInteractionEnabled = allowsSelection

        if context.coordinator.lastRecenterToken != recenterToken {
            context.coordinator.lastRecenterToken = recenterToken
            mapView.setRegion(MKCoordinateRegion(center: target, latitudinalMeters: 4000, longitudinalMeters: 4000),
                              animated: !UIAccessibility.isReduceMotionEnabled)
        }

        context.coordinator.rebuild(on: mapView, target: target, route: route, mode: mode,
                                    showsTarget: showsTarget)
        context.coordinator.updateReported(on: mapView, fix: reportedLocation)
    }

    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        var parent: MapPicker
        weak var mapView: MKMapView?
        var lastRecenterToken = 0
        private var drawnRoute: [CLLocationCoordinate2D] = []
        private var drawnTarget: CLLocationCoordinate2D?
        private var drawnMode: TargetMode = .point
        private var drawnShowsTarget = true
        private var drawnReported: ReportedLocation?
        private var reportedAnnotation: ReportedAnnotation?
        private var accuracyCircle: MKCircle?

        init(_ parent: MapPicker) {
            self.parent = parent
        }

        private func canSelect(at point: CGPoint) -> Bool {
            parent.allowsSelection && (parent.selectionBounds?.contains(point) ?? false) &&
                !parent.excludedRegions.contains { $0.contains(point) }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            var hitView = touch.view
            while let view = hitView {
                if view is MKAnnotationView { return false }
                hitView = view.superview
            }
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

            let annotations = mapView.annotations.filter { $0 is TargetAnnotation }
            mapView.removeAnnotations(annotations)
            mapView.removeOverlays(mapView.overlays.filter { $0 is MKPolyline })

            if showsTarget {
                let pin = TargetAnnotation()
                pin.coordinate = target
                pin.title = mode == .path ? "路径起点" : "目标"
                mapView.addAnnotation(pin)
            }

            if showsTarget && mode == .path && route.count >= 2 {
                let polyline = MKPolyline(coordinates: route, count: route.count)
                mapView.addOverlay(polyline)
            }

            drawnTarget = target
            drawnRoute = route
            drawnMode = mode
            drawnShowsTarget = showsTarget
            updateOverlap(on: mapView)
        }

        func updateReported(on mapView: MKMapView, fix: ReportedLocation?) {
            let visible = fix.flatMap { $0.isVisible(at: Date()) ? $0 : nil }
            guard visible != drawnReported else { updateOverlap(on: mapView); return }
            if let circle = accuracyCircle { mapView.removeOverlay(circle); accuracyCircle = nil }
            if let fix = visible {
                let annotation = reportedAnnotation ?? ReportedAnnotation()
                annotation.coordinate = fix.coordinate
                annotation.title = "系统定位"
                annotation.subtitle = String(format: "精度 ±%.0f m", fix.accuracy)
                if reportedAnnotation == nil { mapView.addAnnotation(annotation) }
                reportedAnnotation = annotation
                let circle = MKCircle(center: fix.coordinate, radius: fix.accuracy)
                accuracyCircle = circle
                mapView.addOverlay(circle, level: .aboveRoads)
            } else if let annotation = reportedAnnotation {
                mapView.removeAnnotation(annotation)
                reportedAnnotation = nil
            }
            drawnReported = visible
            updateOverlap(on: mapView)
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) { updateOverlap(on: mapView) }

        private func updateOverlap(on mapView: MKMapView) {
            for target in mapView.annotations.compactMap({ $0 as? TargetAnnotation }) {
                guard let view = mapView.view(for: target) as? TargetAnnotationView else { continue }
                let targetPoint = mapView.convert(target.coordinate, toPointTo: mapView)
                let overlaps = reportedAnnotation.map {
                    let reportedPoint = mapView.convert($0.coordinate, toPointTo: mapView)
                    return hypot(reportedPoint.x - targetPoint.x, reportedPoint.y - targetPoint.y) < 22
                } ?? false
                view.showsReportedCentre = overlaps
            }
        }


        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let circle = overlay as? MKCircle {
                let renderer = MKCircleRenderer(circle: circle)
                renderer.fillColor = UIColor.systemBlue.withAlphaComponent(0.09)
                renderer.strokeColor = UIColor.systemBlue.withAlphaComponent(0.35)
                renderer.lineWidth = 1
                return renderer
            }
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
            if annotation is ReportedAnnotation {
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: "reported")
                    ?? ReportedAnnotationView(annotation: annotation, reuseIdentifier: "reported")
                view.annotation = annotation
                view.canShowCallout = true
                view.accessibilityIdentifier = "console.reported.marker"
                view.accessibilityLabel = "系统定位"
                view.accessibilityValue = annotation.subtitle ?? ""
                view.displayPriority = .required
                view.zPriority = .max
                return view
            }
            let identifier = "target"
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: identifier) as? TargetAnnotationView
                ?? TargetAnnotationView(annotation: annotation, reuseIdentifier: identifier)
            view.annotation = annotation
            view.canShowCallout = false
            view.accessibilityLabel = annotation.title ?? "目标位置"
            view.accessibilityIdentifier = "console.target.marker"
            DispatchQueue.main.async { [weak self, weak mapView] in
                if let mapView { self?.updateOverlap(on: mapView) }
            }
            return view
        }
    }
}

/// The centre of the reticle is the exact map coordinate; no continuous animation.
final class TargetAnnotation: MKPointAnnotation {}
final class ReportedAnnotation: MKPointAnnotation {}

private final class ReportedAnnotationView: MKAnnotationView {
    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 18, height: 18)
        backgroundColor = .systemBlue
        layer.cornerRadius = 9
        layer.borderColor = UIColor.white.cgColor
        layer.borderWidth = 3
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.2
        layer.shadowRadius = 4
        isAccessibilityElement = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

private final class TargetAnnotationView: MKAnnotationView {
    private let core = UIView(frame: CGRect(x: 17, y: 17, width: 30, height: 30))
    private let dot = UIView(frame: CGRect(x: 28, y: 28, width: 8, height: 8))
    var showsReportedCentre = false {
        didSet {
            core.backgroundColor = showsReportedCentre ? .clear : UIColor(AppTheme.accent)
            core.layer.borderColor = (showsReportedCentre ? UIColor(AppTheme.accent) : .white).cgColor
            dot.isHidden = showsReportedCentre
        }
    }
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
        core.backgroundColor = UIColor(AppTheme.accent)
        core.layer.cornerRadius = 15
        core.layer.borderColor = UIColor.white.cgColor
        core.layer.borderWidth = 2.5
        core.layer.shadowColor = UIColor(AppTheme.accent).cgColor
        core.layer.shadowOpacity = 0.6
        core.layer.shadowRadius = 10
        core.isUserInteractionEnabled = false
        addSubview(core)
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
