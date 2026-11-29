import Foundation
import Combine

/// App-only settings. The accessory identity and favorites stay in iap2loc.json, like on the desktop.
final class AppSettings: ObservableObject {
    private enum Key {
        static let verbose = "verboseLog"
        static let probe = "endpointProbe"
        static let transportComponent = "transportComponent"
        static let connectionType = "connectionType"
        static let transportType = "transportType"
        static let protocolType = "protocolType"
        static let keepAlive = "keepAlive"
        static let datum = "datum"
        static let rate = "defaultRate"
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

    /// "usb" declares transport component 16, "bluetooth" declares component 17.
    @Published var transportComponent: String {
        didSet { store.set(transportComponent, forKey: Key.transportComponent) }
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

    /// "wgs" sends the picked coordinate as is, "gcj" applies the GCJ-02 offset first.
    @Published var datum: String {
        didSet { store.set(datum, forKey: Key.datum) }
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
        endpointProbe = store.object(forKey: Key.probe) as? Bool ?? true
        transportComponent = store.string(forKey: Key.transportComponent) ?? "usb"
        connectionType = store.object(forKey: Key.connectionType) as? Int ?? 0
        transportType = store.object(forKey: Key.transportType) as? Int ?? 5
        protocolType = store.object(forKey: Key.protocolType) as? Int ?? 4
        keepAlive = store.object(forKey: Key.keepAlive) as? Bool ?? true
        datum = store.string(forKey: Key.datum) ?? "wgs"
        defaultRate = store.object(forKey: Key.rate) as? Int ?? 250
        onboardingDone = store.bool(forKey: Key.onboardingDone)
        disclaimerAccepted = store.bool(forKey: Key.disclaimerAccepted)
        Log.verbose = verboseLog
    }

    /// The identification's transport component: USB for a virtual endpoint, or Bluetooth with the
    /// address the config reports.
    func transportComponent(adapter: Bytes?) -> AccessoryTransportComponent {
        guard transportComponent == "bluetooth" else { return .usb }
        return .bluetooth(adapter ?? [0x3C, 0x22, 0xFB, 0x01, 0x02, 0x03])
    }

    var virtualAccessoryOptions: VirtualAccessoryOptions {
        var options = VirtualAccessoryOptions()
        options.connectionType = connectionType
        options.transportType = transportType
        options.protocolType = protocolType
        options.probe = endpointProbe
        return options
    }
}
