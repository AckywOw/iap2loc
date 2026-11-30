import CoreLocation
import MapKit

/// Apple Maps draws mainland China in GCJ-02, while an iAP2 accessory must stream WGS-84 (the
/// system applies its own GCJ-02 shift when it shows the fix). Crossing the MapKit boundary is
/// therefore a conversion, not a copy, and it is the only place in the app that thinks about
/// datums.
///
///     map  → app   GCJ-02 → WGS-84   (map taps, search results, the phone's own fix)
///     app  → map   WGS-84 → GCJ-02   (pin, polyline, region centre)
///
/// Everything stored inside the app — target, route, favourites, GPX, manually typed numbers —
/// stays WGS-84. Outside China both directions are the identity.
enum MapDatum {
    /// A coordinate the user touched on the map, or one MapKit handed back.
    static func wgs(fromMap coordinate: CLLocationCoordinate2D) -> GeoPoint {
        wgs(fromMap: coordinate.latitude, coordinate.longitude)
    }

    static func wgs(fromMap latitude: Double, _ longitude: Double) -> GeoPoint {
        Gcj02.toWgs(GeoPoint(latitude, longitude))
    }

    /// Where a WGS-84 point has to be drawn so it sits on the right spot of the map.
    static func map(_ point: GeoPoint) -> CLLocationCoordinate2D {
        let gcj = Gcj02.fromWgs(point)
        return CLLocationCoordinate2D(latitude: gcj.latitude, longitude: gcj.longitude)
    }

    static func map(latitude: Double, longitude: Double) -> CLLocationCoordinate2D {
        map(GeoPoint(latitude, longitude))
    }

    /// CoreLocation hands apps GCJ-02 inside China as well, so the phone's own fix is converted the
    /// same way before it becomes a target.
    static func wgs(fromDevice location: CLLocation) -> GeoPoint {
        wgs(fromMap: location.coordinate)
    }
}
