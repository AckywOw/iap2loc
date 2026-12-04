import ActivityKit
import SwiftUI
import WidgetKit

@main
struct LocationActivityBundle: WidgetBundle {
    var body: some Widget { LocationActivityWidget() }
}

struct LocationActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LocationActivityAttributes.self) { context in
            let status = context.state.status(at: Date(), stale: context.isStale)
            HStack(spacing: 14) {
                Image(systemName: status.symbol).font(.title2).foregroundStyle(color(status))
                VStack(alignment: .leading, spacing: 4) {
                    Text("iap2loc").font(.caption).foregroundStyle(.secondary)
                    Text(status.title).font(.headline)
                }
                Spacer()
                if context.isStale { Text("等待更新").font(.caption).foregroundStyle(.secondary) }
            }
            .padding(18)
            .activityBackgroundTint(Color(uiColor: .secondarySystemBackground))
            .activitySystemActionForegroundColor(Color.primary)
            .widgetURL(URL(string: "iap2loc://console"))
        } dynamicIsland: { context in
            let status = context.state.status(at: Date(), stale: context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("iap2loc", systemImage: status.symbol).font(.headline).foregroundStyle(color(status))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(status.title).font(.headline).foregroundStyle(color(status))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.isStale ? "等待应用更新定位状态" : "虚拟定位")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } compactLeading: {
                Image(systemName: status.symbol).foregroundStyle(color(status))
            } compactTrailing: {
                Text(status.title).font(.caption2.weight(.semibold)).foregroundStyle(color(status))
            } minimal: {
                Image(systemName: status.symbol).foregroundStyle(color(status))
            }
            .widgetURL(URL(string: "iap2loc://console"))
            .keylineTint(color(status))
        }
    }

    private func color(_ status: LocationStatus) -> Color {
        switch status {
        case .effective: return .green
        case .ineffective: return .orange
        case .stopped: return .secondary
        case .unauthenticated: return .red
        }
    }
}
