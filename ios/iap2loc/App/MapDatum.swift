import CoreLocation
import MapKit

/// Public MapKit and Core Location coordinates follow CLLocationCoordinate2D's WGS-84 contract.
/// The system chooses regional map data and handles its rendering. There is no public provider
/// coordinate-system switch to infer from language, time zone or the device's GPS location.
/// Gcj02 remains available for explicitly tagged external data, never native system coordinates.
enum MapDatum {
    static let policyDescription = "自动（系统 MapKit）"

    static func wgs(fromMap coordinate: CLLocationCoordinate2D) -> GeoPoint {
        GeoPoint(coordinate.latitude, coordinate.longitude)
    }

    static func wgs(fromMap latitude: Double, _ longitude: Double) -> GeoPoint {
        GeoPoint(latitude, longitude)
    }

    static func map(_ point: GeoPoint) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
    }

    static func map(latitude: Double, longitude: Double) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    static func wgs(fromDevice location: CLLocation) -> GeoPoint { wgs(fromMap: location.coordinate) }
}
