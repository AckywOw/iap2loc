import Foundation

/// Coordinate input is always WGS-84. Reject the whole input if any token is invalid.
enum CoordinateInput {
    static func parse(_ text: String) -> GeoPoint? {
        let parts = text.split { $0.isWhitespace || $0 == "," || $0 == "，" }
        guard parts.count == 2, let latitude = Double(parts[0]), let longitude = Double(parts[1]),
              latitude.isFinite, longitude.isFinite,
              abs(latitude) <= 90, abs(longitude) <= 180 else { return nil }
        return GeoPoint(latitude, longitude)
    }
}
