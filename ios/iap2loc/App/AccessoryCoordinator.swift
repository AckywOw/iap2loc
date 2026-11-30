import Foundation
import Combine

/// What the user asked the location engine to do. This is deliberately separate from
/// `AccessoryLinkState`: a running location can outlive a broken accessory for a few seconds while
/// the coordinator rebuilds the endpoint, and the console must not call that "location stopped".
enum LocationRunState: Equatable {
    case idle
    case preparing
    case running
    case stopping
    case failed(String)

    var title: String {
        switch self {
        case .idle: return "未启动"
        case .preparing: return "启动中"
        case .running: return "定位中"
        case .stopping: return "停止中"
        case .failed: return "连接异常"
        }
    }

    var isDesired: Bool {
        switch self {
        case .idle, .failed: return false
        case .preparing, .running, .stopping: return true
        }
    }
}

/// How the virtual accessory is doing. Only the diagnostics sheet and the logs need this; the
/// main screen stays on `LocationRunState`.
enum AccessoryLinkState: Equatable {
    case unavailable(String)
    case idle
    case connecting(SessionStage)
    case ready
    case failed(String)

    var title: String {
        switch self {
        case .unavailable: return "端点不可用"
        case .idle: return "未连接"
        case let .connecting(stage): return stage == .connecting ? "连接中" : stage.text
        case .ready: return "已连接"
        case .failed: return "连接失败"
        }
    }

    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }
}

/// Pure state mapping, kept out of the coordinator so the rules are testable without an endpoint.
enum AccessoryStateResolver {
    static func resolve(desired: Bool,
                        unavailable: String?,
                        snapshots: [SessionSnapshot]) -> AccessoryLinkState {
        if let unavailable, !unavailable.isEmpty { return .unavailable(unavailable) }
        guard let first = snapshots.first else {
            return desired ? .connecting(.connecting) : .idle
        }
        switch first.stage {
        case .failed:
            return .failed(first.error ?? "链路中断")
        case .streaming, .waitingSubscription:
            return .ready
        case .stopped:
            return desired ? .connecting(.connecting) : .idle
        case .connecting, .link, .identifying, .authenticating:
            return .connecting(first.stage)
        }
    }
}

/// Owns the virtual accessory from the first launch to the last teardown.
///
/// The console no longer has a "register accessory" button: starting a location asks this object
/// for a connection, and it creates the endpoint, keeps the link alive, retries a bounded number
/// of times when the link dies, and releases everything when the user stops.
@MainActor
final class AccessoryCoordinator: ObservableObject {
    static let maxRetries = 3

    @Published private(set) var location: LocationRunState = .idle
    @Published private(set) var link: AccessoryLinkState = .idle
    /// A human-readable line for the diagnostics sheet, e.g. "连接失败，正在重试（2/3）".
    @Published private(set) var diagnostic: String?
    @Published private(set) var retryCount = 0

    private let manager: SessionManager
    private let settings: AppSettings
    private let reporter: LocationReporter
    private let profile: () -> AccessoryProfile

    private var wantsLocation = false
    private var retryScheduled = false
    private var gaveUp = false
    private var retryTask: DispatchWorkItem?
    private var rate = 250

    init(manager: SessionManager,
         settings: AppSettings,
         reporter: LocationReporter,
         profile: @escaping () -> AccessoryProfile) {
        self.manager = manager
        self.settings = settings
        self.reporter = reporter
        self.profile = profile
    }

    var isLocationDesired: Bool { wantsLocation }

    var endpointAvailable: Bool { VirtualAccessory.isAvailable }

    // MARK: - Intent

    func startLocation(rate: Int) {
        self.rate = rate
        guard !wantsLocation else { return }
        wantsLocation = true
        retryCount = 0
        gaveUp = false
        diagnostic = nil

        guard endpointAvailable else {
            let reason = VirtualAccessory.loadError ?? "当前系统不支持虚拟配件端点"
            link = .unavailable(reason)
            location = .failed(reason)
            diagnostic = reason
            wantsLocation = false
            Log.error("[配件管理] 无法启动：\(reason)")
            return
        }

        // Location updates keep the process alive while it streams; the endpoint itself cannot
        // outlive a suspended app, and iOS gives no general background execution. The setting is
        // honoured because a user may prefer to keep the app in the foreground only.
        if settings.keepAlive { reporter.start() }
        openSession()
    }

    func stopLocation() {
        wantsLocation = false
        cancelRetry()
        gaveUp = false
        diagnostic = nil

        guard location != .idle || !manager.list().isEmpty else {
            link = .idle
            return
        }

        location = .stopping
        manager.stopAll()
        reporter.stop()
        link = .idle
        location = .idle
        Log.info("[配件管理] 定位已停止，虚拟配件已释放")
    }

    /// Called by the status sheet. Also usable after the automatic retries are exhausted.
    func retryNow() {
        retryCount = 0
        gaveUp = false
        cancelRetry()
        wantsLocation = true

        guard endpointAvailable else {
            let reason = VirtualAccessory.loadError ?? "当前系统不支持虚拟配件端点"
            link = .unavailable(reason)
            location = .failed(reason)
            diagnostic = reason
            wantsLocation = false
            return
        }

        if settings.keepAlive { reporter.start() }
        openSession()
    }

    /// Rebuilds the session after the user imports MFi material: a session that started without a
    /// signer can never authenticate, and waiting for a manual restart is poor feedback.
    func restartAfterIdentityChange() {
        guard wantsLocation else { return }
        retryCount = 0
        gaveUp = false
        cancelRetry()
        openSession()
    }

    /// iOS can suspend the process while it is in the background. When it comes back, rebuild the
    /// endpoint if the session did not survive instead of silently showing a stale "running".
    func resumeIfNeeded() {
        guard wantsLocation, !retryScheduled else { return }
        let stages = manager.list().map { $0.stage }
        if stages.isEmpty || stages.contains(.failed) || stages.contains(.stopped) {
            openSession()
        }
    }

    // MARK: - Session

    private func openSession() {
        guard wantsLocation else { return }
        retryScheduled = false
        location = .preparing
        diagnostic = nil

        // One published endpoint per process: replacing the old session is the only safe sequence.
        manager.stopAll()

        let options = settings.virtualAccessoryOptions
        let accessoryProfile = profile()
        let interval = rate
        let request = RunRequest(
            label: "虚拟配件",
            rate: interval,
            identityDirectory: nil,
            transportComponent: .usb,
            profile: accessoryProfile,
            makeTransport: { try VirtualAccessory.makeTransport(options: options) }
        )
        manager.add(request)
        Log.info("[配件管理] 创建虚拟配件连接（尝试 \(retryCount + 1)）")
    }

    // MARK: - Observation

    /// Fed by `AppModel.refresh` on the main thread, once every 400 ms.
    func refresh(snapshots: [SessionSnapshot]) {
        let unavailable = endpointAvailable
            ? nil
            : (VirtualAccessory.loadError ?? "当前系统不支持虚拟配件端点")
        let resolved = AccessoryStateResolver.resolve(desired: wantsLocation,
                                                      unavailable: unavailable,
                                                      snapshots: snapshots)
        if resolved != link { link = resolved }

        switch resolved {
        case .ready:
            retryCount = 0
            gaveUp = false
            if wantsLocation { location = .running }

        case let .failed(message):
            if wantsLocation { scheduleRetry(after: message) }

        case let .unavailable(message):
            if wantsLocation {
                wantsLocation = false
                location = .failed(message)
                diagnostic = message
            }

        case .connecting:
            if wantsLocation, location != .stopping { location = .preparing }

        case .idle:
            if wantsLocation, !retryScheduled {
                openSession()
            } else if !wantsLocation, location != .stopping {
                location = .idle
            }
        }
    }

    private func scheduleRetry(after message: String) {
        guard wantsLocation, !retryScheduled, !gaveUp else { return }

        guard retryCount < Self.maxRetries else {
            gaveUp = true
            location = .failed(message)
            diagnostic = "虚拟配件连接失败：\(message)"
            Log.error("[配件管理] 重试 \(Self.maxRetries) 次后仍失败：\(message)")
            return
        }

        retryCount += 1
        retryScheduled = true
        location = .preparing
        diagnostic = "连接失败，正在重试（\(retryCount)/\(Self.maxRetries)）"
        Log.warn("[配件管理] \(diagnostic ?? "")：\(message)")

        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.retryScheduled = false
                guard self.wantsLocation, !self.gaveUp else { return }
                self.openSession()
            }
        }
        retryTask = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(retryCount) * 1.5, execute: work)
    }

    private func cancelRetry() {
        retryTask?.cancel()
        retryTask = nil
        retryScheduled = false
    }
}
