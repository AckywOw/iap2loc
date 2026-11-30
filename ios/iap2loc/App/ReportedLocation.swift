import CoreLocation

/// A separate, unchanged system fix, never derived from the virtual target.
struct ReportedLocation: Equatable {
    static let lifetime: TimeInterval = 30
    let latitude: Double
    let longitude: Double
    let accuracy: Double
    let timestamp: Date
    let producedByAccessory: Bool?
    let simulatedBySoftware: Bool?

    init?(_ location: CLLocation, now: Date = Date()) {
        guard CLLocationCoordinate2DIsValid(location.coordinate),
              location.horizontalAccuracy.isFinite, location.horizontalAccuracy >= 0,
              location.timestamp.timeIntervalSince(now) <= 5 else { return nil }
        latitude = location.coordinate.latitude
        longitude = location.coordinate.longitude
        accuracy = location.horizontalAccuracy
        timestamp = location.timestamp
        producedByAccessory = location.sourceInformation?.isProducedByAccessory
        simulatedBySoftware = location.sourceInformation?.isSimulatedBySoftware
    }

    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
    var point: GeoPoint { GeoPoint(latitude, longitude) }
    var expiresAt: Date { timestamp.addingTimeInterval(Self.lifetime) }
    func isFresh(at now: Date) -> Bool { timestamp.timeIntervalSince(now) <= 5 && now < expiresAt }
    func isVisible(at now: Date) -> Bool { isFresh(at: now) && accuracy <= 500 }
    func isReliable(at now: Date) -> Bool { isFresh(at: now) && accuracy <= 100 }
}
