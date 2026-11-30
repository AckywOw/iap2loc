import Foundation
import Combine

/// App-only settings. The accessory identity and favorites stay in iap2loc.json, like on the desktop.
final class AppSettings: ObservableObject {
    private enum Key {
        static let verbose = "verboseLog"
        static let probe = "endpointProbe"
        static let probeRequired = "probeRequired"
        static let strictABI = "strictABI"
        static let connectionType = "connectionType"
        static let transportType = "transportType"
        static let protocolType = "protocolType"
        static let keepAlive = "keepAlive"
        static let rate = "defaultRate"
        static let lastLatitude = "lastLatitude"
        static let lastLongitude = "lastLongitude"
        static let lastAltitude = "lastAltitude"
        static let onboardingDone = "onboardingDone"
        static let disclaimerAccepted = "disclaimerAccepted"
    }

    private let store = UserDefaults.standard

    @Published var verboseLog: Bool {
        didSet {
            store.set(verboseLog, forKey: Key.verbose)
            Log.verbose = verboseLog
        }
    }

    /// Send the FF 55 02 00 EE 10 detect sequence and wait for the echo before using an endpoint.
    @Published var endpointProbe: Bool {
        didSet { store.set(endpointProbe, forKey: Key.probe) }
    }

    /// Abort the session when the detect sequence gets no echo. Off by default: the link's own
    /// detect phase repeats the check with a longer window and reports what actually arrived.
    @Published var probeRequired: Bool {
        didSet { store.set(probeRequired, forKey: Key.probeRequired) }
    }

    /// Compare the private client's runtime type encodings with the ones the shim calls with.
    @Published var strictABI: Bool {
        didSet { store.set(strictABI, forKey: Key.strictABI) }
    }

    @Published var connectionType: Int {
        didSet { store.set(connectionType, forKey: Key.connectionType) }
    }

    @Published var transportType: Int {
        didSet { store.set(transportType, forKey: Key.transportType) }
    }

    @Published var protocolType: Int {
        didSet { store.set(protocolType, forKey: Key.protocolType) }
    }

    /// Keep location updates running so iOS does not suspend the app while it streams.
    @Published var keepAlive: Bool {
        didSet { store.set(keepAlive, forKey: Key.keepAlive) }
    }

    @Published var defaultRate: Int {
        didSet { store.set(defaultRate, forKey: Key.rate) }
    }

    @Published var onboardingDone: Bool {
        didSet { store.set(onboardingDone, forKey: Key.onboardingDone) }
    }

    @Published var disclaimerAccepted: Bool {
        didSet { store.set(disclaimerAccepted, forKey: Key.disclaimerAccepted) }
    }

    init() {
        verboseLog = store.bool(forKey: Key.verbose)
        // Off by default: the link's detect() owns the marker exchange (doc §13.2).
        endpointProbe = store.object(forKey: Key.probe) as? Bool ?? false
        probeRequired = store.object(forKey: Key.probeRequired) as? Bool ?? false
        strictABI = store.object(forKey: Key.strictABI) as? Bool ?? true
        connectionType = store.object(forKey: Key.connectionType) as? Int ?? 0
        transportType = store.object(forKey: Key.transportType) as? Int ?? 5
        protocolType = store.object(forKey: Key.protocolType) as? Int ?? 4
        keepAlive = store.object(forKey: Key.keepAlive) as? Bool ?? true
        defaultRate = store.object(forKey: Key.rate) as? Int ?? 250
        onboardingDone = store.bool(forKey: Key.onboardingDone)
        disclaimerAccepted = store.bool(forKey: Key.disclaimerAccepted)
        Log.verbose = verboseLog
    }

    // MARK: - Last target

    /// The place the user picked last time. Without it a relaunch would silently jump back to the
    /// phone's own position, which defeats the point of a one-button app.
    var rememberedTarget: GeoPoint? {
        guard let latitude = store.object(forKey: Key.lastLatitude) as? Double,
              let longitude = store.object(forKey: Key.lastLongitude) as? Double,
              latitude.isFinite, longitude.isFinite,
              abs(latitude) <= 90, abs(longitude) <= 180 else { return nil }
        return GeoPoint(latitude, longitude, store.object(forKey: Key.lastAltitude) as? Double)
    }

    func rememberTarget(_ point: GeoPoint) {
        store.set(point.latitude, forKey: Key.lastLatitude)
        store.set(point.longitude, forKey: Key.lastLongitude)
        if let altitude = point.altitude {
            store.set(altitude, forKey: Key.lastAltitude)
        } else {
            store.removeObject(forKey: Key.lastAltitude)
        }
    }

    var virtualAccessoryOptions: VirtualAccessoryOptions {
        var options = VirtualAccessoryOptions()
        options.connectionType = connectionType
        options.transportType = transportType
        options.protocolType = protocolType
        options.strictSignature = strictABI
        options.probe = endpointProbe
        options.probeRequired = probeRequired
        return options
    }
}
