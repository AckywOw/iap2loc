import Foundation
import Combine

/// Temporary stand-in for the engine owner; the real implementation lands with the protocol port.
@MainActor
final class AppModel: ObservableObject {
    @Published var ready = true
}
