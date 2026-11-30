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
        self.init(coordinate: location.coordinate, accuracy: location.horizontalAccuracy,
                  timestamp: location.timestamp,
                  producedByAccessory: location.sourceInformation?.isProducedByAccessory,
                  simulatedBySoftware: location.sourceInformation?.isSimulatedBySoftware, now: now)
    }

    init?(coordinate: CLLocationCoordinate2D, accuracy: Double, timestamp: Date,
          producedByAccessory: Bool?, simulatedBySoftware: Bool? = nil, now: Date = Date()) {
        guard CLLocationCoordinate2DIsValid(coordinate), accuracy.isFinite, accuracy >= 0,
              timestamp.timeIntervalSince(now) <= 5 else { return nil }
        latitude = coordinate.latitude
        longitude = coordinate.longitude
        self.accuracy = accuracy
        self.timestamp = timestamp
        self.producedByAccessory = producedByAccessory
        self.simulatedBySoftware = simulatedBySoftware
    }

    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
    var point: GeoPoint { GeoPoint(latitude, longitude) }
    var expiresAt: Date { timestamp.addingTimeInterval(Self.lifetime) }
    func isFresh(at now: Date) -> Bool { timestamp.timeIntervalSince(now) <= 5 && now < expiresAt }
    func isVisible(at now: Date) -> Bool { isFresh(at: now) && accuracy <= 500 }
    func isReliable(at now: Date) -> Bool { isFresh(at: now) && accuracy <= 100 }
}
