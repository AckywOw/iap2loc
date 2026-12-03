import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    @State private var showImporter = false
    @State private var showOnboarding = false
    @State private var showHelp = false
    @State private var showDiagnostics = false
    @State private var randomizeIdentity = true
    @State private var advanced = false
    @State private var importMessage: String?
    @State private var confirmDelete = false
    @State private var showDisclaimer = false

    var body: some View {
        NavigationStack {
            // A native grouped list instead of stacked custom cards: section headers, row insets and
            // separators all follow the system. Version and usage information live at the bottom.
            List {

                Section("配件") {
                    NavigationLink {
                        SettingsDetailForm(model: model) { identitySection }.navigationTitle("配件身份")
                    } label: {
                        SettingsLinkLabel(title: "配件身份", detail: "\(model.profile.name) · 序列号与轮换策略", symbol: "cpu")
                    }
                    .accessibilityIdentifier("settings.identity")

                    NavigationLink {
                        SettingsDetailForm(model: model) { mfiSection; identityRemovalSection }.navigationTitle("MFi 身份")
                    } label: {
                        SettingsLinkLabel(title: "MFi 身份", detail: "私钥、证书与匹配检查", symbol: "checkmark.shield",
                                          status: mfiStatus, statusColor: mfiColor)
                    }
                    .accessibilityIdentifier("settings.mfi")
                }

                Section("运行") {
                    NavigationLink {
                        SettingsDetailForm(model: model) { endpointSection }.navigationTitle("虚拟配件端点")
                    } label: {
                        SettingsLinkLabel(title: "虚拟配件端点", detail: "接口校验、探测与诊断", symbol: "cable.connector",
                                          status: model.endpointAvailable ? "可用" : "不可用",
                                          statusColor: model.endpointAvailable ? AppTheme.success : AppTheme.warning)
                    }
                    .accessibilityIdentifier("settings.endpoint")

                    NavigationLink {
                        RuntimeSettings(settings: model.settings).navigationTitle("运行偏好")
                    } label: {
                        SettingsLinkLabel(title: "运行偏好", detail: "后台保活、日志与默认周期", symbol: "slider.horizontal.3")
                    }
                    .accessibilityIdentifier("settings.runtime")
                }

                Section("配置") {
                    NavigationLink { ConfigTransferView(model: model) } label: {
                        SettingsLinkLabel(title: "配置文件", detail: "导入或导出桌面版兼容 JSON", symbol: "doc.badge.gearshape")
                    }
                    .accessibilityIdentifier("settings.config")
                }

                Section("外观") {
                    NavigationLink {
                        AppearanceSettings(settings: model.settings)
                    } label: {
                        SettingsLinkLabel(title: "外观", detail: model.settings.appearance.title, symbol: "circle.lefthalf.filled")
                    }
                    .accessibilityIdentifier("settings.appearance")
                }

                Section("支持") {
                    Button { showOnboarding = true } label: {
                        SettingsLinkLabel(title: "新手引导", detail: "从导入身份到验证定位", symbol: "sparkles")
                    }
                    .accessibilityIdentifier("settings.onboarding")
                    Button { showHelp = true } label: {
                        SettingsLinkLabel(title: "使用说明", detail: "连接流程与常见问题", symbol: "book")
                    }
                    ShareLink(item: Log.exportText()) {
                        SettingsLinkLabel(title: "导出日志", detail: "分享完整事件记录", symbol: "square.and.arrow.up")
                    }
                }
                Section {
                    BrandFooter(onDisclaimer: { showDisclaimer = true })
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .buttonStyle(.plain)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.large)
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [.data, .item],
                          allowsMultipleSelection: true) { result in
                switch result {
                case let .success(urls):
                    let outcome = model.identity.importFiles(urls)
                    var parts: [String] = []
                    if outcome.keyImported { parts.append("私钥已导入") }
                    if outcome.certificateImported { parts.append("证书已导入") }
                    parts.append(contentsOf: outcome.problems)
                    importMessage = parts.isEmpty ? "没有可导入的文件" : parts.joined(separator: "\n")
                    if outcome.keyImported || outcome.certificateImported {
                        model.applyImportedIdentity()
                    }
                    model.showToast(importMessage ?? "导入完成")
                case let .failure(error):
                    importMessage = error.localizedDescription
                }
            }
            .sheet(isPresented: $showOnboarding) {
                OnboardingView(onFinish: {
                    model.settings.onboardingDone = true
                    showOnboarding = false
                })
            }
            .sheet(isPresented: $showHelp) { HelpView() }
            .sheet(isPresented: $showDisclaimer) {
                DisclaimerView { model.settings.disclaimerReadDigest = DisclaimerDocument.revision }
            }
            .sheet(isPresented: $showDiagnostics) {
                NavigationStack {
                    ScrollView {
                        Text(model.endpointDiagnostics)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                    }
                    .background(AppTheme.background)
                    .navigationTitle("端点诊断")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("关闭") { showDiagnostics = false }
                        }
                    }
                }
            }
            .onAppear(perform: sync)
            .confirmationDialog("删除已导入的 MFi 身份？", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("删除私钥与证书", role: .destructive) {
                    model.identity.delete()
                    importMessage = "已删除导入的私钥与证书"
                    model.showToast("已删除 MFi 身份")
                }
            } message: {
                Text(model.identity.hasProvisionedIdentity ? "删除后将恢复使用内置身份，也可以随时重新导入。"
                     : "删除后，新建会话将无法进行 MFi 认证。你可以随时重新导入。")
            }
        }
    }

    /// Settings live on a `let` property of the model, so bindings are built explicitly.
    private func setting<T>(_ keyPath: ReferenceWritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(
            get: { model.settings[keyPath: keyPath] },
            set: { model.settings[keyPath: keyPath] = $0 }
        )
    }

    private func sync() {
        randomizeIdentity = model.config.randomizeIdentity
        model.refreshIdentity()
    }

    // MARK: - Identity

    private var mfiStatus: String {
        if model.identity.usingProvisioned && model.identity.hasValidCredentials() { return "使用内置身份" }
        if model.identity.report?.keyMatchesCertificate == false { return "不匹配" }
        if model.identity.reportError != nil { return "需检查" }
        if model.identity.report?.keyMatchesCertificate == true { return "已匹配" }
        if model.identity.isComplete { return "文件齐全" }
        return model.identity.hasKey || model.identity.hasCertificate ? "待补全" : "待导入"
    }

    private var mfiColor: Color {
        if model.identity.report?.keyMatchesCertificate == false || model.identity.reportError != nil { return AppTheme.error }
        return model.identity.report?.keyMatchesCertificate == true ? AppTheme.success : AppTheme.warning
    }

    @ViewBuilder private var identitySection: some View {
        Section {
            ValueRow(label: "序列号", value: model.profile.serial, mono: true)
            ValueRow(label: "名称", value: model.profile.name)
            ValueRow(label: "型号", value: model.profile.model)
            ValueRow(label: "厂商", value: model.profile.manufacturer)

        } header: {
            Text("当前配件")
        }
        .listRowBackground(AppTheme.surface)
        Section {
            Toggle("每次启动更换配件身份", isOn: $randomizeIdentity)
                .onChange(of: randomizeIdentity) { value in
                    model.config.update(randomizeIdentity: value)
                }

            Button {
                model.rotateIdentity()
            } label: {
                Label("立即更换配件身份", systemImage: "arrow.triangle.2.circlepath")
            }
        } header: {
            Text("身份轮换")
        } footer: {
            Text("iOS 会按配件记住上次的位置，换一个序列号能避免它沿用旧定位。定位启动期间更换身份会自动重建连接。iOS 只创建虚拟端点，不声明蓝牙地址。")
        }
        .listRowBackground(AppTheme.surface)
    }

    // MARK: - MFi

    @ViewBuilder private var mfiSection: some View {
        if model.identity.usingProvisioned {
            Section {
                LabeledContent("当前身份", value: "使用内置身份")
                if let description = model.identity.provisionedDescription {
                    Text(description).font(.footnote).foregroundStyle(AppTheme.secondary)
                }
            }
        }
        Section {
            HStack {
                Text("认证材料")
                Spacer()
                StatusPill(text: mfiStatus, color: mfiColor)
            }
            ValueRow(label: "私钥文件", value: model.identity.hasKey ? "已导入" : "未导入")
            ValueRow(label: "证书文件", value: model.identity.hasCertificate ? "已导入" : "未导入")
            if let warning = model.identity.warning {
                Text(warning)
                    .font(.caption)
                    .foregroundStyle(AppTheme.warning)
            }

            if let report = model.identity.report {
                ValueRow(label: "密钥", value: "P-256 · \(report.keyBits) bit", mono: true)
                ValueRow(label: "证书", value: "\(report.certificates.count) 张")
                HStack {
                    Text("私钥匹配").foregroundStyle(AppTheme.secondary)
                    Spacer()
                    StatusPill(text: matchText(report.keyMatchesCertificate), color: mfiColor)
                }
                ForEach(report.certificates.indices, id: \.self) { index in
                    let info = report.certificates[index]
                    DisclosureGroup {
                        Text(info.subject).font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                        Text("签发者 \(info.issuer)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(validityText(info))
                            .font(.caption2)
                            .foregroundStyle(info.isValid() ? Color.secondary : Color.red)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("证书 \(index + 1)").font(.subheadline.weight(.medium))
                            Text(info.subject).font(.caption).foregroundStyle(AppTheme.secondary).lineLimit(2)
                        }
                    }
                }
            } else if let error = model.identity.reportError {
                Text(error).font(.caption).foregroundStyle(.red)
            }

            Button {
                showImporter = true
            } label: {
                Label("导入私钥与证书", systemImage: "square.and.arrow.down")
            }
            .accessibilityIdentifier("settings.importIdentity")

            if let importMessage {
                Text(importMessage)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("MFi 身份")
        } footer: {
            Text("选择 identity.pk8（私钥）与 certificate.p7b（证书链），或放入「文件」App → 我的 iPhone → iap2loc → identity。材料仅保存在本机，需使用合法取得的身份。")
        }
        .listRowBackground(AppTheme.surface)
    }

    @ViewBuilder private var identityRemovalSection: some View {
        if model.identity.hasKey || model.identity.hasCertificate {
            Section {
                Button(role: .destructive) { confirmDelete = true } label: {
                    Label("删除已导入的身份", systemImage: "trash")
                        .foregroundStyle(AppTheme.error)
                }
            } header: {
                Text("移除材料")
            } footer: {
                Text("删除本机保存的导入文件，之后可重新导入。")
            }
            .listRowBackground(AppTheme.error.opacity(0.07))
        }
    }

    private func matchText(_ value: Bool?) -> String {
        switch value {
        case .some(true): return "匹配"
        case .some(false): return "不匹配"
        case .none: return "无法判断"
        }
    }

    private func validityText(_ info: CertificateInfo) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let from = info.notBefore.map { formatter.string(from: $0) } ?? "?"
        let to = info.notAfter.map { formatter.string(from: $0) } ?? "?"
        return "\(from) → \(to)" + (info.isValid() ? "" : "（已过期或未生效）")
    }

    // MARK: - Endpoint

    private var endpointSection: some View {
        Section {
            HStack {
                Text("虚拟配件端点")
                Spacer()
                StatusPill(text: model.endpointAvailable ? "可用" : "不可用",
                           color: model.endpointAvailable ? AppTheme.success : AppTheme.error)
            }

            Toggle("严格 ABI 校验", isOn: setting(\.strictABI))
            Toggle("端点探测（仅诊断，需关闭会话）", isOn: setting(\.endpointProbe))
            Toggle("探测失败即中止", isOn: setting(\.probeRequired))

            DisclosureGroup("高级：私有接口枚举值", isExpanded: $advanced) {
                Stepper("连接类型 \(model.settings.connectionType)", value: setting(\.connectionType), in: 0...8)
                Stepper("传输类型 \(model.settings.transportType)", value: setting(\.transportType), in: 0...16)
                Stepper("协议类型 \(model.settings.protocolType)", value: setting(\.protocolType), in: 0...8)
                Text("连接 0 / 传输 5（Generic）/ 协议 4（iAP2）是虚拟端点唯一的组合，没有公开文档且随系统版本变化。createConnection 返回空时先核对这三个数。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Button {
                model.refreshIdentity()
                showDiagnostics = true
            } label: {
                Label("查看端点诊断", systemImage: "stethoscope")
            }
        } header: {
            Text("虚拟配件端点")
        } footer: {
            Text("端点通过 CoreAccessories 的私有接口在进程内注册，走 Generic 传输，不经过 USB 或蓝牙，也不需要系统配对。识别里声明的 USB 组件（16）只是 iOS 的必填项。\n\n标记交换只做一次：默认交给 iAP2 链路的 detect（15 秒窗口，每秒重发），端点的独立探测保持关闭。两个都开会把回显读走，链路的 Detect 就等不到 marker。")
        }
        .listRowBackground(AppTheme.surface)
    }


}

/// Bottom brand signature: the formal icon beside the name, running version and disclaimer.
private struct BrandFooter: View {
    var onDisclaimer: () -> Void
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image("BrandMark")
                .resizable()
                .scaledToFit()
                .frame(width: 60, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .accessibilityLabel("iap2loc 标志")

            VStack(alignment: .leading, spacing: 3) {
                Text("iap2loc")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(AppTheme.text)
                Text("版本 \(AppModel.version)")
                    .font(.footnote.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.secondary)
                    .accessibilityIdentifier("settings.version")
                Button(action: onDisclaimer) {
                    (Text("使用本软件表示您已阅读并接受 ").foregroundColor(AppTheme.secondary) +
                     Text("免责声明").foregroundColor(AppTheme.accent).underline())
                        .fixedSize(horizontal: false, vertical: true)
                }
                    .font(.caption2)
                    .foregroundStyle(AppTheme.accent)
                    .accessibilityIdentifier("settings.disclaimer")
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
    }
}

/// Navigation destinations must observe the nested stores themselves: AppModel owns them as `let`
/// references, so a settings or identity publication does not propagate through its publisher.
private struct SettingsDetailForm<Content: View>: View {
    @ObservedObject private var model: AppModel
    @ObservedObject private var settings: AppSettings
    @ObservedObject private var identity: IdentityStore
    private let content: () -> Content

    init(model: AppModel, @ViewBuilder content: @escaping () -> Content) {
        self.model = model
        self.settings = model.settings
        self.identity = model.identity
        self.content = content
    }

    var body: some View {
        Form { content() }.settingsCanvas()
    }
}

private struct SettingsLinkLabel: View {
    let title: String
    let detail: String
    let symbol: String
    var status: String? = nil
    var statusColor: Color = AppTheme.cyan

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(AppTheme.cyan)
                .frame(width: 36, height: 36)
                .background(AppTheme.cyan.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(AppTheme.text)
                Text(detail).font(.caption).foregroundStyle(AppTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let status { StatusPill(text: status, color: statusColor) }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Own the bindings in the destination so SwiftUI observes the store at each control.
private struct RuntimeSettings: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        Form { runtimeSection }.settingsCanvas()
    }

    private var runtimeSection: some View {
        Section {
            Toggle("后台保活（定位后台模式）", isOn: $settings.keepAlive)
            Toggle("详细协议日志", isOn: $settings.verboseLog)
                .toggleStyle(.switch)
                .accessibilityIdentifier("settings.verbose")
            Toggle("实时活动", isOn: $settings.liveActivities)
            Stepper("默认周期 \(settings.defaultRate) ms",
                    value: $settings.defaultRate, in: 10...5000, step: 10)
        } header: {
            Text("运行")
        } footer: {
            Text("后台保活需要「定位」权限：没有它，App 进入后台几分钟后会被挂起，端点随之失效。地图遵循系统 MapKit 坐标约定，内部与手动输入均使用 WGS-84。实时活动需要 iOS 16.2 或以上，并在系统设置中允许。")
        }
        .listRowBackground(AppTheme.surface)
    }
}
