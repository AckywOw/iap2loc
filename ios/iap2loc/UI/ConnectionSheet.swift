import SwiftUI

/// Where the two states become visible side by side: the location the user asked for, and the
/// accessory link that makes it possible. Also the only place to retry or read endpoint diagnostics.
struct ConnectionSheet: View {
    @ObservedObject var model: AppModel
    @Binding var tab: Int
    @Environment(\.dismiss) private var dismiss
    @State private var detent: PresentationDetent = .large

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("当前状态") {
                        StatusPill(text: model.locationStatus.title, color: locationColor,
                                   symbol: model.locationStatus.symbol)
                    }
                    LabeledContent("运行", value: model.locationState.title)
                    LabeledContent("坐标策略", value: MapDatum.policyDescription)
                    LabeledContent("系统采纳") {
                        Text(model.verificationText)
                            .font(.footnote)
                            .foregroundStyle(AppTheme.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                    if let fix = model.reporter.fix {
                        LabeledContent("最近定位精度", value: String(format: "±%.0f m", fix.accuracy))
                        if !fix.isFresh(at: Date()) {
                            Text("系统定位已过期，等待新数据。")
                                .font(.caption).foregroundStyle(AppTheme.secondary)
                        } else if !fix.isVisible(at: Date()) {
                            Text("定位精度不足，系统位置暂不显示在地图上。")
                                .font(.caption).foregroundStyle(AppTheme.secondary)
                        }
                    }
                    if let distance = model.distanceToDevice {
                        LabeledContent("系统定位距目标", value: distance.distanceText)
                    }
                } header: {
                    Text("定位状态")
                } footer: {
                    Text("配件已连接并运行，且有效系统定位来自配件时显示「已生效」。")
                }

                Section {
                    LabeledContent("连接") {
                        StatusPill(text: model.accessoryState.title, color: linkColor)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("虚拟配件连接")
                    .accessibilityValue(model.accessoryState.title)
                    .accessibilityIdentifier("connection.link")
                    if let session = model.sessions.first {
                        LabeledContent("阶段", value: session.stage.text)
                        LabeledContent("链路", value: session.link)
                        LabeledContent("已发送", value: "\(session.sent)")
                        LabeledContent("认证", value: authenticationText(session))
                        if let error = session.error {
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(AppTheme.error)
                        }
                    } else if model.locationState == .idle {
                        Text("启动定位时会自动注册并连接虚拟配件，不需要手动操作。")
                            .font(.footnote)
                            .foregroundStyle(AppTheme.secondary)
                    }
                    if let diagnostic = model.accessoryDiagnostic {
                        Text(diagnostic)
                            .font(.caption)
                            .foregroundStyle(AppTheme.warning)
                    }
                } header: {
                    Text("虚拟配件")
                } footer: {
                    Text("iOS 只允许 App 在明确的后台模式下继续工作。锁屏或切到后台后能否保持连接，取决于「运行偏好」里的后台保活和系统调度。")
                }

                Section {
                    if case .failed = model.locationState {
                        Button {
                            model.retryAccessory()
                        } label: {
                            Label("重新连接虚拟配件", systemImage: "arrow.clockwise")
                        }
                        .disabled(!model.endpointAvailable || !model.targetSelected)
                        .accessibilityIdentifier("connection.retry")
                    }

                    Button {
                        dismiss()
                        tab = 1
                    } label: {
                        Label("查看日志", systemImage: "terminal")
                    }

                    NavigationLink {
                        endpointDiagnostics
                    } label: {
                        Label("端点诊断", systemImage: "stethoscope")
                    }
                }

                if !model.endpointAvailable {
                    Section("不可用原因") {
                        Text(VirtualAccessory.loadError ?? "CoreAccessories 无法加载")
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
            }
            .navigationTitle("定位状态")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
    }

    private var endpointDiagnostics: some View {
        ScrollView {
            Text(model.endpointDiagnostics)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .background(AppTheme.background)
        .navigationTitle("端点诊断")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var locationColor: Color {
        switch model.locationStatus {
        case .effective: return AppTheme.success
        case .ineffective: return AppTheme.warning
        case .unauthenticated: return AppTheme.error
        case .stopped: return AppTheme.secondary
        }
    }

    private var linkColor: Color {
        switch model.accessoryState {
        case .ready: return AppTheme.success
        case .connecting: return AppTheme.warning
        case .failed, .unavailable: return AppTheme.error
        case .idle: return AppTheme.secondary
        }
    }

    private func authenticationText(_ session: SessionSnapshot) -> String {
        if session.authenticated { return "已认证" }
        if session.authenticationFailed { return "被拒绝" }
        return session.hasIdentity ? "待认证" : "未配置 MFi 身份"
    }
}
