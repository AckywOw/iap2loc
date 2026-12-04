import ActivityKit

@available(iOS 16.2, *)
struct LocationActivityAttributes: ActivityAttributes {
    typealias ContentState = LocationStatusSnapshot
    var name: String = "iap2loc"
}
