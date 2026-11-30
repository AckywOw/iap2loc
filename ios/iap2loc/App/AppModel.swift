import Foundation
import Combine
import CoreLocation

struct SessionSnapshot: Identifiable {
    var id: String
    var label: String
    var stage: SessionStage
    var link: String
    var sent: Int
    var error: String?
    var hasIdentity: Bool
    var identification: IdentificationState?
    var authenticationFailed: Bool
    var subscribed: Bool
    var authenticated: Bool
}

/// What the editor shows. Text fields keep strings so a half-typed number never moves the target.
struct TargetDraft {
    var mode: TargetMode = .point
    var latitude = "31.2304"
    var longitude = "121.4737"
    var altitude = ""
    var accuracy = ""
    var speed = ""
    var bearing = ""
    var jitter = "0"
    var jitterAccuracy = false
    var accuracyMin = "3"
    var accuracyMax = "12"
    var jitterAltitude = false
    var altitudeMin = "5"
    var altitudeMax = "20"
    var quality = 1
    var satellites = 8
    var rate = 250
    var pathSpeedKmh = "5"
    var pathLoop = true

    init() {}

    init(from state: TargetState, rate: Int) {
        mode = state.mode
        latitude = String(format: "%.6f", state.latitude)
        longitude = String(format: "%.6f", state.longitude)
        altitude = state.altitude.map { String(format: "%.1f", $0) } ?? ""
        accuracy = state.accuracy.map { String(format: "%.1f", $0) } ?? ""
        speed = state.speed.map { String(format: "%.2f", $0) } ?? ""
        bearing = state.bearing.map { String(format: "%.1f", $0) } ?? ""
        jitter = String(format: "%.0f", state.jitterMeters)
        jitterAccuracy = state.jitterAccuracy
        accuracyMin = String(format: "%.1f", state.accuracyMin)
        accuracyMax = String(format: "%.1f", state.accuracyMax)
        jitterAltitude = state.jitterAltitude
        altitudeMin = String(format: "%.1f", state.altitudeMin)
        altitudeMax = String(format: "%.1f", state.altitudeMax)
        quality = state.quality
        satellites = state.satellites
        self.rate = rate
        pathSpeedKmh = String(format: "%.1f", state.pathSpeedMps * 3.6)
        pathLoop = state.pathLoop
    }
}

/// The process-wide model: owns the config, the session manager and every piece of UI state the
/// screens share. Everything here is touched on the main thread.
@MainActor
final class AppModel: ObservableObject {
    let settings: AppSettings
    let identity: IdentityStore
    let config: AppConfig
    let manager: SessionManager
    let reporter: LocationReporter

    @Published var draft = TargetDraft()
    @Published var route: [RouteVertex] = []
    @Published var routeDirty = false
    @Published var target: TargetState
    @Published var sessions: [SessionSnapshot] = []
    @Published var favorites: [Favorite] = []
    @Published var toast: String?

    @Published var endpointAvailable = VirtualAccessory.isAvailable
    @Published var endpointDiagnostics = VirtualAccessory.diagnostics
    @Published var placeQuery = ""
    @Published var places: [Place] = []
    @Published var searching = false
    @Published var searchError: String?

    private var refreshTimer: Timer?
    private var toastWork: DispatchWorkItem?
    private var homeApplied = false
    private var userMovedTarget = false

    deinit {
        refreshTimer?.invalidate()
    }

    var hasRunningSession: Bool { sessions.contains { $0.stage == .streaming || $0.stage == .waitingSubscription } }

    /// The one session the minimal screen talks about. iOS can only publish a single virtual
    /// connection, so the first entry is the only one.
    var primarySession: SessionSnapshot? { sessions.first }

    var isConnected: Bool { primarySession?.stage == .streaming }

    /// One line for the status indicator. Kept free of protocol jargon: the point of the minimal
    /// screen is that registering the accessory is invisible.
    var connectionTitle: String {
        guard endpointAvailable else { return "本机不支持" }
        guard let session = primarySession else { return "正在启动…" }
        switch session.stage {
        case .streaming: return "已连接"
        case .failed: return "未连接"
        case .stopped: return "已停止"
        case .waitingSubscription: return "已连接"
        default: return "正在连接…"
        }
    }

    var connectionDetail: String? {
        guard endpointAvailable else {
            return VirtualAccessory.loadError ?? "当前系统不支持虚拟配件端点"
        }
        guard let session = primarySession else { return nil }

        switch session.stage {
        case .failed:
            return session.error ?? "连接中断"
        case .streaming:
            if session.authenticationFailed { return "认证未通过：位置可能不会被采纳" }
            if !session.hasIdentity { return "未导入 MFi 身份：认证不会通过" }
            return "iPhone 正在使用本配件的位置"
        case .stopped:
            return "轻点重新连接"
        case .waitingSubscription:
            return "配件已就绪，等待 iPhone 订阅定位"
        default:
            return "首次连接约需 2 秒"
        }
    }

    /// Registers the accessory at launch and on every foreground: the user should never have to
    /// press "start". A session that failed (the endpoint was reclaimed while suspended) is rebuilt;
    /// a running one is left alone.
    func startIfNeeded() {
        guard endpointAvailable else { return }
        if settings.keepAlive {
            reporter.requestPermission()
            reporter.start()
        }

        if let session = primarySession {
            guard session.stage == .failed || session.stage == .stopped else { return }
            manager.stopAll()
        }
        startSession()
    }

    /// Tapping the status when it is not green: tear the old endpoint down and build a new one.
    func retryConnection() {
        guard endpointAvailable else { return }
        // Only a dead or stopped session is worth rebuilding: tapping during the two-second
        // handshake must not throw away the endpoint that is about to come up.
        if let session = primarySession, session.stage != .failed, session.stage != .stopped {
            return
        }
        if !sessions.isEmpty { manager.stopAll() }
        startSession()
    }

    /// The target the user configured, without jitter or path sampling: what the UI should show.
    var configuredPoint: GeoPoint {
        GeoPoint(target.latitude, target.longitude)
    }

    /// The target as the accessory streams it.
    var targetPoint: GeoPoint {
        GeoPoint(target.resolvedLatitude, target.resolvedLongitude)
    }

    /// The target drawn on Apple Maps: same place, expressed in the map's datum.
    var targetOnMap: CLLocationCoordinate2D {
        MapDatum.map(targetPoint)
    }

    /// How far the phone's own fix is from the target. CoreLocation reports GCJ-02 in China, so the
    /// comparison happens in that datum; mixing the two would show a constant ~500 m error.
    var distanceToDevice: Double? {
        guard let location = reporter.lastLocation else { return nil }
        let shown = Gcj02.fromWgs(targetPoint)
        return Geo.distance(shown, GeoPoint(location.coordinate.latitude, location.coordinate.longitude))
    }

    var identityWarning: String? { identity.warning }

    var verificationText: String {
        guard let produced = reporter.producedByAccessory else {
            return "等待定位数据…"
        }
        return produced ? "系统当前定位来自本配件" : "系统当前定位不是本配件"
    }

    init() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())

        let settings = AppSettings()
        let config = AppConfig.load(documents.appendingPathComponent("iap2loc.json"))
        let identity = IdentityStore(directory: documents.appendingPathComponent("identity", isDirectory: true))

        self.settings = settings
        self.config = config
        self.identity = identity
        self.manager = SessionManager(latitude: 31.2304, longitude: 121.4737, config: config)
        self.reporter = LocationReporter()
        self.target = manager.target.snapshot()
        self.favorites = config.favoritesSnapshot

        IdentitySource.provider = identity
        IdentitySource.prime()

        // Pick up where the last run left off: the saved target wins over the built-in default and
        // over the phone's own position, which would otherwise overwrite it on the first fix.
        if let saved = settings.rememberedTarget {
            var update = TargetUpdate()
            update.latitude = saved.latitude
            update.longitude = saved.longitude
            update.altitude = saved.altitude
            manager.applyTarget(update, rate: nil)
            target = manager.target.snapshot()
            userMovedTarget = true
        }

        draft = TargetDraft(from: target, rate: settings.defaultRate)

        // The virtual endpoint never declares a Bluetooth transport, so the reported adapter address
        // is meaningless here: keep it out of the profile and out of iap2loc.json.
        config.useAdapterOverride = false
        config.prepareForRun(localAdapter: nil)

        // Resolve the private client off the main thread: sharedClient opens the XPC connection.
        DispatchQueue.global(qos: .utility).async { VirtualAccessory.warmUp() }

        Log.info("iap2loc iOS \(Self.version) 启动")
        Log.info("虚拟配件端点：\(endpointAvailable ? "可用" : "不可用（\(VirtualAccessory.loadError ?? "未知原因")）")")
        startRefresh()

    }

    static var version: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        return "\(version) (\(build))"
    }

    // MARK: - Polling

    private func startRefresh() {
        let timer = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
            Task { [weak self] in
                await MainActor.run { self?.refresh() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    func refresh() {
        target = manager.target.snapshot()
        sessions = manager.list().map { session in
            SessionSnapshot(
                id: session.id,
                label: session.label,
                stage: session.stage,
                link: session.linkState,
                sent: session.sent,
                error: session.lastError,
                hasIdentity: session.hasIdentity,
                identification: session.identification,
                authenticationFailed: session.authenticationFailed,
                subscribed: session.subscribed,
                authenticated: session.authenticated
            )
        }

        // Start at the phone's own position, the way the Android build does, until the user moves it.
        if !homeApplied, !userMovedTarget, let location = reporter.lastLocation {
            homeApplied = true
            let home = MapDatum.wgs(fromDevice: location)
            draft.latitude = String(format: "%.6f", home.latitude)
            draft.longitude = String(format: "%.6f", home.longitude)
            applyDraft(quiet: true)
        }
    }

    // MARK: - Sessions

    func startSession() {
        guard endpointAvailable else {
            showToast("虚拟配件端点不可用：\(VirtualAccessory.loadError ?? "当前系统不支持")")
            return
        }

        let options = settings.virtualAccessoryOptions
        // iOS only has the virtual endpoint, so the identification always declares the USB
        // component: iOS rejects 0x1D01 when neither 16 nor 17 is present.
        let profile = config.effectiveProfile

        // Two published connections in one process kick each other off the iAP2 engine
        // (ios-iap2-virtual-endpoint.md §13.1(5)), and both would drive the same system location,
        // so starting a session replaces the running one instead of adding a second endpoint.
        if !sessions.isEmpty {
            manager.stopAll()
        }

        let request = RunRequest(
            label: "虚拟配件 1",
            rate: draft.rate,
            identityDirectory: nil,
            transportComponent: .usb,
            profile: profile,
            makeTransport: {
                try VirtualAccessory.makeTransport(options: options)
            }
        )

        manager.add(request)
        if settings.keepAlive { reporter.start() }
        showToast("正在创建虚拟配件端点…")
        refreshLater()
    }

    func stopSession(_ id: String) {
        manager.remove(id)
        if sessions.count <= 1 { reporter.stop() }
        refreshLater()
    }

    func stopAll() {
        manager.stopAll()
        reporter.stop()
        refreshLater()
    }

    private func refreshLater() {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            await MainActor.run { self?.refresh() }
        }
    }

    func rotateIdentity() {
        let profile = manager.rotateIdentity(localAdapter: nil)
        Log.ok("配件身份已更换：\(profile.serial)")
        showToast("已更换配件身份：\(profile.serial)")
    }

    var profile: AccessoryProfile { config.effectiveProfile }

    // MARK: - Target

    func applyDraft(quiet: Bool = false) {
        guard let latitude = Double(draft.latitude), let longitude = Double(draft.longitude),
              abs(latitude) <= 90, abs(longitude) <= 180 else {
            if !quiet { showToast("经纬度格式不正确") }
            return
        }

        var update = TargetUpdate()
        update.mode = draft.mode
        // Everything inside the app is WGS-84; the map boundary (MapDatum) converts to and from
        // GCJ-02. Converting here as well would shift a mainland target twice.
        let point = GeoPoint(latitude, longitude)
        update.latitude = point.latitude
        update.longitude = point.longitude
        update.altitude = optional(draft.altitude)
        update.accuracy = optional(draft.accuracy)
        update.speed = optional(draft.speed)
        update.bearing = optional(draft.bearing)
        update.jitterMeters = optional(draft.jitter) ?? 0
        update.jitterAccuracy = draft.jitterAccuracy
        update.accuracyMin = optional(draft.accuracyMin) ?? 3
        update.accuracyMax = optional(draft.accuracyMax) ?? 12
        update.quality = draft.quality
        update.satellites = draft.satellites
        update.jitterAltitude = draft.jitterAltitude
        update.altitudeMin = optional(draft.altitudeMin) ?? 5
        update.altitudeMax = optional(draft.altitudeMax) ?? 20
        update.pathSpeedMps = (optional(draft.pathSpeedKmh) ?? 5) / 3.6
        update.pathLoop = draft.pathLoop
        if routeDirty { update.route = route }

        manager.applyTarget(update, rate: draft.rate)
        routeDirty = false

        if draft.mode == .point {
            settings.rememberTarget(GeoPoint(point.latitude, point.longitude, update.altitude))
        }

        target = manager.target.snapshot()
        if draft.mode == .point { userMovedTarget = true }
        if !quiet { showToast("已应用修改") }
    }

    /// Used by the map, favorites and place search: everything applies immediately.
    /// A tap on the map: the coordinate is GCJ-02 there, the target has to be WGS-84.
    func setPoint(fromMap latitude: Double, longitude: Double) {
        let point = MapDatum.wgs(fromMap: latitude, longitude)
        setPoint(latitude: point.latitude, longitude: point.longitude)
    }

    func addRoutePoint(fromMap latitude: Double, longitude: Double) {
        let point = MapDatum.wgs(fromMap: latitude, longitude)
        addRoutePoint(latitude: point.latitude, longitude: point.longitude)
    }

    func setPoint(latitude: Double, longitude: Double, altitude: Double? = nil) {
        draft.latitude = String(format: "%.6f", latitude)
        draft.longitude = String(format: "%.6f", longitude)
        if let altitude { draft.altitude = String(format: "%.1f", altitude) }
        draft.mode = .point
        userMovedTarget = true
        applyDraft(quiet: true)
    }

    func setMode(_ mode: TargetMode) {
        draft.mode = mode
        if mode == .path && route.isEmpty {
            route = [RouteVertex(GeoPoint(target.latitude, target.longitude))]
            routeDirty = true
        }
        applyDraft(quiet: true)
    }

    // MARK: - Route

    func addRoutePoint(latitude: Double, longitude: Double) {
        route.append(RouteVertex(GeoPoint(latitude, longitude)))
        if route.count > LocationTarget.maxRoutePoints { route.removeFirst() }
        routeDirty = true
        draft.mode = .path
        userMovedTarget = true
        applyDraft(quiet: true)
    }

    func removeRoutePoint(at index: Int) {
        guard route.indices.contains(index) else { return }
        route.remove(at: index)
        routeDirty = true
        applyDraft(quiet: true)
    }

    func clearRoute() {
        route.removeAll()
        routeDirty = true
        applyDraft(quiet: true)
    }

    func importGPX(_ url: URL) {
        do {
            let vertices = try GPX.parse(url: url)
            route = vertices
            routeDirty = true
            draft.mode = .path
            userMovedTarget = true
            applyDraft(quiet: true)
            showToast("已导入 \(vertices.count) 个路径点")
            Log.ok("导入 GPX：\(url.lastPathComponent)，\(vertices.count) 个点")
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func undoRoutePoint() {
        guard !route.isEmpty else { return }
        route.removeLast()
        routeDirty = true
        applyDraft(quiet: true)
    }

    // MARK: - Favorites

    func addFavorite(name: String) {
        guard let latitude = Double(draft.latitude), let longitude = Double(draft.longitude) else {
            showToast("经纬度格式不正确")
            return
        }
        config.addFavorite(name: name, latitude: latitude, longitude: longitude,
                           altitude: optional(draft.altitude), accuracy: optional(draft.accuracy))
        favorites = config.favoritesSnapshot
        showToast("已收藏")
    }

    func removeFavorite(_ id: String) {
        config.removeFavorite(id: id)
        favorites = config.favoritesSnapshot
    }

    func useFavorite(_ favorite: Favorite) {
        setPoint(latitude: favorite.latitude, longitude: favorite.longitude, altitude: favorite.altitude)
        if let accuracy = favorite.accuracy { draft.accuracy = String(format: "%.1f", accuracy) }
        applyDraft(quiet: true)
    }

    // MARK: - Search

    func searchPlaces() {
        guard !searching else { return }
        searching = true
        searchError = nil
        PlaceSearchService.search(placeQuery, near: GeoPoint(target.latitude, target.longitude)) { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                self.searching = false
                switch result {
                case let .success(places):
                    self.places = places
                    if places.isEmpty { self.searchError = "没有找到匹配的地点" }
                case let .failure(error):
                    self.searchError = error.localizedDescription
                    self.places = []
                }
            }
        }
    }

    func usePlace(_ place: Place) {
        setPoint(latitude: place.latitude, longitude: place.longitude)
        placeQuery = place.name
        places = []
    }

    // MARK: - Identity

    func refreshIdentity() {
        identity.refresh()
        endpointDiagnostics = VirtualAccessory.diagnostics
    }

    /// Called after a successful import. A session that started without material cannot
    /// authenticate, so it is rebuilt here: the silent flow has no "restart" button to find.
    func applyImportedIdentity() {
        IdentitySource.prime()
        refreshIdentity()
        guard let session = primarySession, !session.hasIdentity else { return }
        manager.stopAll()
        startSession()
    }

    // MARK: - Helpers

    private func optional(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        return Double(trimmed)
    }

    func showToast(_ message: String) {
        toastWork?.cancel()
        self.toast = message
        let work = DispatchWorkItem { [weak self] in self?.toast = nil }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4, execute: work)
    }
}
