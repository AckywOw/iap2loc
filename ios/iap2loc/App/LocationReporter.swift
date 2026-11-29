import Foundation
import CoreLocation
import Combine

/// CoreLocation seen from the app: where the phone is, and whether the fix the system hands out is
/// produced by the accessory we registered. The second part is the only way to confirm the iPhone
/// actually adopted the streamed position.
final class LocationReporter: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var status: CLAuthorizationStatus = .notDetermined
    @Published private(set) var lastLocation: CLLocation?
    @Published private(set) var producedByAccessory: Bool?
    @Published private(set) var detail: String?

    private let manager = CLLocationManager()
    private var running = false

    var isAuthorized: Bool {
        status == .authorizedWhenInUse || status == .authorizedAlways
    }

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 1
        status = manager.authorizationStatus
    }

    func requestPermission() {
        manager.requestWhenInUseAuthorization()
    }

    /// Keeps the app alive while it streams: without location updates iOS suspends the process and
    /// the accessory endpoint goes silent.
    func start() {
        guard !running else { return }
        running = true
        if isAuthorized {
            manager.allowsBackgroundLocationUpdates = true
            manager.pausesLocationUpdatesAutomatically = false
            manager.startUpdatingLocation()
        }
    }

    func stop() {
        guard running else { return }
        running = false
        manager.allowsBackgroundLocationUpdates = false
        manager.stopUpdatingLocation()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        status = manager.authorizationStatus
        if running && isAuthorized {
            manager.allowsBackgroundLocationUpdates = true
            manager.pausesLocationUpdatesAutomatically = false
            manager.startUpdatingLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        lastLocation = location
        producedByAccessory = location.sourceInformation?.isProducedByAccessory
        detail = nil
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        detail = error.localizedDescription
    }
}
