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
}

/// Diagnostic observation only. The screen anchor is inverse-projected from the native blue view;
/// it is never a location fix and must never feed the accessory or adoption state.
struct MapLocationObservation: Equatable {
    let fix: ReportedLocation
    let markerPoint: GeoPoint?

    init?(location: CLLocation?, markerCoordinate: CLLocationCoordinate2D?, now: Date = Date()) {
        guard let location, let fix = ReportedLocation(location, now: now) else { return nil }
        self.fix = fix
        markerPoint = markerCoordinate.flatMap { coordinate in
            CLLocationCoordinate2DIsValid(coordinate) ? GeoPoint(coordinate.latitude, coordinate.longitude) : nil
        }
    }
}

/// Bounded foreground observation history, used to pair MapKit's slower updates by timestamp.
struct LocationFixHistory {
    private(set) var fixes: [ReportedLocation] = []
    mutating func record(_ observations: [ReportedLocation], now: Date = Date()) {
        fixes.removeAll { !$0.isFresh(at: now) }
        for fix in observations where fix.isFresh(at: now) && !fixes.contains(fix) { fixes.append(fix) }
        fixes.sort { $0.timestamp < $1.timestamp }
        if fixes.count > 512 { fixes.removeFirst(fixes.count - 512) }
    }
    mutating func clear() { fixes.removeAll() }
}
