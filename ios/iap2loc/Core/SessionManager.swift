import Foundation

/// Owns every running session. All of them share one target, so the map moves them together.
final class SessionManager {
    private let gate = NSLock()
    private var sessions: [RunSession] = []
    private var nextId = 0
    private let config: AppConfig

    let target: LocationTarget

    var profile: AccessoryProfile { config.effectiveProfile }

    init(latitude: Double, longitude: Double, config: AppConfig) {
        self.config = config
        self.target = LocationTarget(latitude: latitude, longitude: longitude)
    }

    func rotateIdentity(localAdapter: Bytes?) -> AccessoryProfile {
        config.rotateIdentity(localAdapter: localAdapter)
    }

    /// Creates the session and starts it on a worker thread: connecting blocks for seconds.
    @discardableResult
    func add(_ request: RunRequest) -> RunSession {
        gate.lock()
        nextId += 1
        var request = request
        if request.profile == .standard { request.profile = profile }
        let session = RunSession(id: "s\(nextId)", request: request, target: target)
        sessions.append(session)
        gate.unlock()

        DispatchQueue.global(qos: .userInitiated).async {
            session.start()
        }
        return session
    }

    func find(_ id: String) -> RunSession? {
        gate.lock()
        defer { gate.unlock() }
        return sessions.first { $0.id == id }
    }

    func list() -> [RunSession] {
        gate.lock()
        defer { gate.unlock() }
        return sessions
    }

    @discardableResult
    func remove(_ id: String) -> Bool {
        gate.lock()
        guard let index = sessions.firstIndex(where: { $0.id == id }) else {
            gate.unlock()
            return false
        }
        let session = sessions.remove(at: index)
        gate.unlock()

        DispatchQueue.global(qos: .userInitiated).async {
            session.stop()
            session.close()
        }
        return true
    }

    func stopAll() {
        gate.lock()
        let all = sessions
        sessions.removeAll()
        gate.unlock()

        for session in all {
            session.stop()
            session.close()
        }
    }

    func applyTarget(_ update: TargetUpdate, rate: Int?) {
        target.apply(update)
        guard let rate else { return }
        for session in list() { session.setInterval(rate) }
    }
}
