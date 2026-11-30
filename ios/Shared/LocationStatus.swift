import Foundation

/// The same four states are consumed by the app and its Live Activity extension.
enum LocationStatus: String, Codable, CaseIterable {
    case effective, ineffective, stopped, unauthenticated
    var title: String {
        switch self {
        case .effective: return "已生效"
        case .ineffective: return "未生效"
        case .stopped: return "未启动"
        case .unauthenticated: return "未认证"
        }
    }
    var symbol: String {
        switch self {
        case .effective: return "location.fill"
        case .ineffective: return "location.slash"
        case .stopped: return "pause.circle"
        case .unauthenticated: return "exclamationmark.shield"
        }
    }
}

struct LocationStatusSnapshot: Codable, Hashable {
    var status: LocationStatus
    var observedAt: Date
    var validUntil: Date?

    /// A suspended process cannot promise continued adoption. Expire the confirmation on the
    /// lock screen even when no further app callback can execute.
    func status(at now: Date, stale: Bool = false) -> LocationStatus {
        guard status == .effective else { return status }
        if stale || validUntil.map({ now >= $0 }) != false { return .ineffective }
        return .effective
    }
}
