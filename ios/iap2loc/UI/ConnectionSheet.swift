import SwiftUI
import UIKit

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
                    LabeledContent("坐标策略", value: model.mapDatum.policyDescription)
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
                        CoordinateDiagnostics(model: model)
                    } label: {
                        Label("定位坐标诊断", systemImage: "scope")
                    }
                    .accessibilityIdentifier("connection.coordinates")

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

private struct CoordinateDiagnostics: View {
    @ObservedObject var model: AppModel
    @State private var copied = false

    private func coordinate(_ point: GeoPoint) -> String {
        String(format: "%.8f, %.8f", point.latitude, point.longitude)
    }

    private func observation(_ fix: ReportedLocation?) -> String {
        guard let fix else { return "暂无数据" }
        let source = fix.producedByAccessory.map { $0 ? "配件" : "非配件" } ?? "未知"
        return coordinate(fix.point) + "\n精度 ±\(fix.accuracy) m · 来源：\(source)"
            + "\n时间：" + ISO8601DateFormatter().string(from: fix.timestamp)
    }

    private var report: String {
        var lines = ["iap2loc \(AppModel.version) 定位坐标诊断",
                     "模式：\(model.target.mode.rawValue)",
                     "地图坐标：" + model.mapDatum.policyDescription,
                     "发送位置地图坐标：" + coordinate(GeoPoint(model.targetOnMap.latitude, model.targetOnMap.longitude)),
                     "选点：" + coordinate(GeoPoint(model.target.latitude, model.target.longitude)),
                     "实际发送坐标：" + coordinate(model.targetPoint),
                     "随机偏移半径：\(model.target.jitterMeters) m",
                     "随机精度：\(model.target.jitterAccuracy)",
                     "Core Location：\n" + observation(model.reporter.fix),
                     "MapKit 蓝点：\n" + observation(model.mapLocationObservation?.fix)]
        if let point = model.mapLocationObservation?.markerPoint {
            lines.append("蓝点屏幕位置反算：" + coordinate(point))
        }
        if let fix = model.mapLocationObservation?.fix {
            lines.append("地图蓝点原始坐标距实际发送坐标：\(Geo.distance(model.targetPoint, fix.point)) m")
            lines.append("地图蓝点换算后距实际发送坐标：\(Geo.distance(model.targetPoint, model.mapDatum.wgs(fromMap: fix.coordinate))) m")
        }
        return lines.joined(separator: "\n\n")
    }

    var body: some View {
        List {
            Section("目标") {
                coordinateRow("选点坐标", value: coordinate(GeoPoint(model.target.latitude, model.target.longitude)))
                coordinateRow("实际发送坐标", value: coordinate(model.targetPoint))
                LabeledContent("随机偏移半径", value: "\(model.target.jitterMeters) m")
                LabeledContent("随机精度", value: model.target.jitterAccuracy ? "开启" : "关闭")
                if model.target.mode == .path {
                    Text("路径模式下，实际发送坐标为起点；逐帧发送位置请核对协议日志。")
                        .font(.footnote).foregroundStyle(AppTheme.secondary)
                }
            }
            Section("系统回报 · Core Location") {
                Text(observation(model.reporter.fix))
                    .font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
            }
            Section("地图蓝点 · MapKit") {
                Text(observation(model.mapLocationObservation?.fix))
                    .font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                if let fix = model.mapLocationObservation?.fix {
                    LabeledContent("蓝点原始坐标距目标", value: Geo.distance(model.targetPoint, fix.point).distanceText)
                    LabeledContent("蓝点换算后距目标", value: Geo.distance(model.targetPoint,
                        model.mapDatum.wgs(fromMap: fix.coordinate)).distanceText)
                }
                if let point = model.mapLocationObservation?.markerPoint {
                    coordinateRow("屏幕位置反算", value: coordinate(point))
                }
            }
            Section {
                Button {
                    UIPasteboard.general.string = report
                    copied = true
                } label: {
                    Label(copied ? "已复制定位诊断" : "复制定位诊断",
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .accessibilityIdentifier("connection.copyCoordinates")
            } footer: {
                Text("屏幕反算坐标仅用于核对蓝点的显示投影，不会用于定位下发或「已生效」判定。")
            }
        }
        .settingsCanvas()
        .navigationTitle("定位坐标诊断")
    }

    private func coordinateRow(_ title: String, value: String) -> some View {
        LabeledContent(title) {
            Text(value).font(.system(.footnote, design: .monospaced))
                .multilineTextAlignment(.trailing).textSelection(.enabled)
        }
    }
}
