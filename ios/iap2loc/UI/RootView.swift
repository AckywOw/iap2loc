import SwiftUI

/// The whole front end: connection state and one button. Registering the virtual accessory happens
/// at launch and on every foreground, so there is nothing to set up and nothing to start.
///
/// The full console (identity import, path mode, diagnostics, log) is still there — long-press the
/// status for 1.2 s. It is deliberately invisible: it exists for troubleshooting, not for daily use.
struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    /// One sheet binding instead of two: SwiftUI only honours a single `.sheet` per view in some
    /// versions, and two of them silently swallow the first.
    private enum Destination: Int, Identifiable {
        case picker
        case advanced

        var id: Int { rawValue }
    }

    @State private var destination: Destination?

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            status
                .contentShape(Rectangle())
                .onTapGesture { model.retryConnection() }
                .onLongPressGesture(minimumDuration: 1.2) {
                    destination = .advanced
                }

            Spacer()

            VStack(spacing: 10) {
                Button {
                    destination = .picker
                } label: {
                    Label("修改定位", systemImage: "mappin.and.ellipse")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Text(String(format: "%.5f, %.5f",
                            model.configuredPoint.latitude, model.configuredPoint.longitude))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 30)
        }
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        .sheet(item: $destination) { item in
            switch item {
            case .picker: QuickLocationView()
            case .advanced: AdvancedView()
            }
        }
        .onAppear { model.startIfNeeded() }
        .onChange(of: scenePhase) { phase in
            // Coming back from the background: iOS may have reclaimed the endpoint meanwhile.
            if phase == .active { model.startIfNeeded() }
        }
    }

    private var status: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(indicatorColor.opacity(0.18))
                    .frame(width: 46, height: 46)
                Circle()
                    .fill(indicatorColor)
                    .frame(width: 14, height: 14)
            }

            Text(model.connectionTitle)
                .font(.title3.weight(.semibold))

            if let detail = model.connectionDetail {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: model.connectionTitle)
    }

    private var indicatorColor: Color {
        guard model.endpointAvailable else { return .red }
        guard let session = model.primarySession else { return .orange }
        switch session.stage {
        case .streaming, .waitingSubscription:
            return session.authenticationFailed ? .orange : .green
        case .failed:
            return .red
        case .stopped:
            return .gray
        default:
            return .orange
        }
    }
}

/// Everything that used to be the app, reachable only by long-pressing the status.
struct AdvancedView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("高级")
                    .font(.headline)
                Spacer()
                Button("完成") { dismiss() }
                    .fontWeight(.semibold)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.bar)

            Divider()

            TabView {
                ConsoleView()
                    .tabItem { Label("控制台", systemImage: "location.circle") }

                LogView()
                    .tabItem { Label("日志", systemImage: "text.alignleft") }

                SettingsView()
                    .tabItem { Label("设置", systemImage: "gearshape") }
            }
        }
    }
}
