import CoreLocation
import MapKit

/// MapKit's regional coordinate plane is verified against independent raw Core Location fixes.
/// No inference from language, SIM, time zone or a geographic bounding box selects a projection.
/// Unverified maps retain the public WGS-84 contract. Only native map boundaries are converted;
/// device fixes, manual coordinates, favorites, GPX and NMEA stay WGS-84.
struct MapDatum: Equatable {
    enum Projection: String { case wgs84 = "WGS-84", gcj02 = "GCJ-02" }
    private(set) var confirmedProjection: Projection?
    var projection: Projection { confirmedProjection ?? .wgs84 }
    var policyDescription: String {
        confirmedProjection.map { "自动（已验证 \($0.rawValue)）" } ?? "自动（等待地图坐标验证）"
    }

    /// Pair near-simultaneous fixes. A stationary accessory target also permits MapKit's slower
    /// update cadence, provided its observation was taken after that target was selected.
    @discardableResult
    mutating func observe(system: ReportedLocation?, map: ReportedLocation?,
                          stationaryTargetSince: Date? = nil, now: Date = Date()) -> Bool {
        guard let system, let map, system.isFresh(at: now), map.isFresh(at: now),
              system.accuracy <= 25, map.accuracy <= 25,
              system.producedByAccessory == map.producedByAccessory else { return false }
        let simultaneous = abs(system.timestamp.timeIntervalSince(map.timestamp)) <= 2
        let stationary = stationaryTargetSince.map {
            system.producedByAccessory == true && map.producedByAccessory == true &&
                min(system.timestamp, map.timestamp) >= $0
        } ?? false
        guard simultaneous || stationary else { return false }
        let directError = Geo.distance(system.point, map.point)
        let shifted = Gcj02.fromWgs(system.point)
        // Where both representations coincide there is no evidence to change an existing policy.
        guard Geo.distance(system.point, shifted) >= 100 else { return false }
        let shiftedError = Geo.distance(shifted, map.point)
        let candidate: Projection
        if shiftedError <= 8 && directError >= 100 { candidate = .gcj02 }
        else if directError <= 8 && shiftedError >= 100 { candidate = .wgs84 }
        else { return false }
        guard candidate != confirmedProjection else { return false }
        confirmedProjection = candidate
        return true
    }

    func wgs(fromMap coordinate: CLLocationCoordinate2D) -> GeoPoint {
        wgs(fromMap: GeoPoint(coordinate.latitude, coordinate.longitude))
    }
    func wgs(fromMap latitude: Double, _ longitude: Double) -> GeoPoint {
        wgs(fromMap: GeoPoint(latitude, longitude))
    }
    func wgs(fromMap point: GeoPoint) -> GeoPoint {
        projection == .gcj02 ? Gcj02.toWgs(point) : point
    }
    func map(_ point: GeoPoint) -> CLLocationCoordinate2D {
        let projected = projection == .gcj02 ? Gcj02.fromWgs(point) : point
        return CLLocationCoordinate2D(latitude: projected.latitude, longitude: projected.longitude)
    }
    func map(latitude: Double, longitude: Double) -> CLLocationCoordinate2D {
        map(GeoPoint(latitude, longitude))
    }
    static func wgs(fromDevice location: CLLocation) -> GeoPoint {
        GeoPoint(location.coordinate.latitude, location.coordinate.longitude)
    }
}

/// Keep the original map selection until its coordinate plane has been verified. Reprojection is
/// always derived from that original, so repeated policy updates cannot accumulate conversions.
struct NativeMapSelection {
    let native: GeoPoint
    var applied: GeoPoint
    func resolved(in datum: MapDatum) -> GeoPoint { datum.wgs(fromMap: native) }
}
