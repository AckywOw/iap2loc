import Foundation

/// A WGS-84 point. Altitude is optional because most GPX waypoints carry none.
struct GeoPoint: Equatable {
    var latitude: Double
    var longitude: Double
    var altitude: Double?

    init(_ latitude: Double, _ longitude: Double, _ altitude: Double? = nil) {
        self.latitude = latitude
        self.longitude = longitude
        self.altitude = altitude
    }
}

enum Geo {
    static let earthRadiusMeters = 6_371_000.0
    static let metresPerDegree = 111_320.0

    /// Great-circle distance in metres.
    static func distance(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let lat1 = a.latitude * .pi / 180
        let lat2 = b.latitude * .pi / 180
        let deltaLat = (b.latitude - a.latitude) * .pi / 180
        let deltaLon = (b.longitude - a.longitude) * .pi / 180

        let sinLat = sin(deltaLat / 2)
        let sinLon = sin(deltaLon / 2)
        let h = sinLat * sinLat + cos(lat1) * cos(lat2) * sinLon * sinLon
        return 2 * earthRadiusMeters * asin(min(1.0, sqrt(h)))
    }

    /// Initial bearing in degrees, 0 = north, clockwise.
    static func bearing(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let lat1 = a.latitude * .pi / 180
        let lat2 = b.latitude * .pi / 180
        let deltaLon = (b.longitude - a.longitude) * .pi / 180

        let y = sin(deltaLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(deltaLon)
        let degrees = atan2(y, x) * 180 / .pi
        return (degrees + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Moves a point by a distance and an angle, good enough for the tens of metres jitter uses.
    static func offset(_ origin: GeoPoint, distance: Double, angle: Double) -> GeoPoint {
        let deltaLatitude = distance * cos(angle) / metresPerDegree
        let deltaLongitude = distance * sin(angle) /
            (metresPerDegree * max(0.01, cos(origin.latitude * .pi / 180)))
        return GeoPoint(origin.latitude + deltaLatitude, origin.longitude + deltaLongitude, origin.altitude)
    }

    /// Clamps latitude to the poles; a non-finite value falls back to the equator.
    static func normalizeLatitude(_ latitude: Double) -> Double {
        guard latitude.isFinite else { return 0 }
        return min(90, max(-90, latitude))
    }

    /// Wraps longitude into -180..180. NMEA rejects anything beyond that range.
    static func normalizeLongitude(_ longitude: Double) -> Double {
        guard longitude.isFinite else { return 0 }
        var wrapped = longitude.truncatingRemainder(dividingBy: 360)
        if wrapped > 180 { wrapped -= 360 }
        if wrapped < -180 { wrapped += 360 }
        return wrapped
    }

    static func normalize(_ point: GeoPoint) -> GeoPoint {
        GeoPoint(normalizeLatitude(point.latitude), normalizeLongitude(point.longitude), point.altitude)
    }
}

/// GCJ-02 ("Mars coordinates") conversion, matching the web console's 高德 mode.
enum Gcj02 {
    private static let a = 6_378_245.0
    private static let ee = 0.00669342162296594323
    private static let xPi = Double.pi * 3000.0 / 180.0

    static func outOfChina(_ latitude: Double, _ longitude: Double) -> Bool {
        longitude < 72.004 || longitude > 137.8347 || latitude < 0.8293 || latitude > 55.8271
    }

    private static func transformLat(_ x: Double, _ y: Double) -> Double {
        var ret = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        ret += (20.0 * sin(y * .pi) + 40.0 * sin(y / 3.0 * .pi)) * 2.0 / 3.0
        ret += (160.0 * sin(y / 12.0 * .pi) + 320 * sin(y * .pi / 30.0)) * 2.0 / 3.0
        return ret
    }

    private static func transformLon(_ x: Double, _ y: Double) -> Double {
        var ret = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        ret += (20.0 * sin(x * .pi) + 40.0 * sin(x / 3.0 * .pi)) * 2.0 / 3.0
        ret += (150.0 * sin(x / 12.0 * .pi) + 300.0 * sin(x / 30.0 * .pi)) * 2.0 / 3.0
        return ret
    }

    /// WGS-84 → GCJ-02. Values outside China come back unchanged.
    static func fromWgs(_ point: GeoPoint) -> GeoPoint {
        if outOfChina(point.latitude, point.longitude) { return point }

        let x = point.longitude - 105.0
        let y = point.latitude - 35.0
        var deltaLat = transformLat(x, y)
        var deltaLon = transformLon(x, y)
        let radLat = point.latitude / 180.0 * .pi
        var magic = sin(radLat)
        magic = 1 - ee * magic * magic
        let sqrtMagic = sqrt(magic)
        deltaLat = (deltaLat * 180.0) / ((a * (1 - ee)) / (magic * sqrtMagic) * .pi)
        deltaLon = (deltaLon * 180.0) / (a / sqrtMagic * cos(radLat) * .pi)
        return GeoPoint(point.latitude + deltaLat, point.longitude + deltaLon, point.altitude)
    }

    /// GCJ-02 → WGS-84, by iterating the forward transform twice.
    static func toWgs(_ point: GeoPoint) -> GeoPoint {
        if outOfChina(point.latitude, point.longitude) { return point }

        var wgs = point
        for _ in 0..<2 {
            let gcj = fromWgs(wgs)
            wgs = GeoPoint(wgs.latitude + (point.latitude - gcj.latitude),
                           wgs.longitude + (point.longitude - gcj.longitude),
                           point.altitude)
        }
        return wgs
    }
}
