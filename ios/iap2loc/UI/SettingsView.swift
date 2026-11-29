import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    @State private var showImporter = false
    @State private var showOnboarding = false
    @State private var showHelp = false
    @State private var showDiagnostics = false
    @State private var adapterDraft = ""
    @State private var randomizeIdentity = true
    @State private var randomizeAdapter = true
    @State private var advanced = false
    @State private var importMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                identitySection
                mfiSection
                endpointSection
                runtimeSection
                supportSection
                aboutSection
            }
            .navigationTitle("设置")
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
            .sheet(isPresented: $showDiagnostics) {
                NavigationStack {
                    ScrollView {
                        Text(model.endpointDiagnostics)
                            .font(.system(.caption, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                    }
                    .navigationTitle("端点诊断")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("关闭") { showDiagnostics = false }
                        }
                    }
                }
            }
            .onAppear(perform: sync)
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
        adapterDraft = model.profile.adapterAddress ?? ""
        randomizeIdentity = model.config.randomizeIdentity
        randomizeAdapter = model.config.randomizeAdapter
        model.refreshIdentity()
    }

    // MARK: - Identity

    private var identitySection: some View {
        Section {
            ValueRow(label: "序列号", value: model.profile.serial, mono: true)
            ValueRow(label: "名称", value: model.profile.name)
            ValueRow(label: "型号", value: model.profile.model)
            ValueRow(label: "厂商", value: model.profile.manufacturer)

            HStack {
                Text("上报的蓝牙地址").font(.subheadline)
                Spacer()
                TextField("本机（未改写）", text: $adapterDraft)
                    .multilineTextAlignment(.trailing)
                    .font(.system(.footnote, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.characters)
                    .onSubmit {
                        model.config.update(adapterAddress: adapterDraft)
                        model.showToast("地址已保存，对之后新建的会话生效")
                    }
            }

            Toggle("每次启动更换配件身份", isOn: $randomizeIdentity)
                .onChange(of: randomizeIdentity) { value in
                    model.config.update(randomizeIdentity: value)
                }
            Toggle("上报随机蓝牙地址", isOn: $randomizeAdapter)
                .onChange(of: randomizeAdapter) { value in
                    model.config.update(randomizeAdapter: value)
                }

            Button {
                model.rotateIdentity()
                adapterDraft = model.profile.adapterAddress ?? ""
            } label: {
                Label("立即更换身份与地址", systemImage: "arrow.triangle.2.circlepath")
            }
        } header: {
            Text("配件身份")
        } footer: {
            Text("iOS 会按配件记住上次的位置，换一个序列号能避免它沿用旧定位。更换后对之后新建的会话生效。")
        }
    }

    // MARK: - MFi

    private var mfiSection: some View {
        Section {
            if let warning = model.identity.warning {
                Text(warning)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            if let report = model.identity.report {
                ValueRow(label: "密钥", value: "P-256 · \(report.keyBits) bit", mono: true)
                ValueRow(label: "证书", value: "\(report.certificates.count) 张")
                ValueRow(label: "私钥匹配", value: matchText(report.keyMatchesCertificate))
                ForEach(report.certificates.indices, id: \.self) { index in
                    let info = report.certificates[index]
                    VStack(alignment: .leading, spacing: 2) {
                        Text(info.subject)
                            .font(.caption)
                        Text("签发者 \(info.issuer)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(validityText(info))
                            .font(.caption2)
                            .foregroundStyle(info.isValid() ? Color.secondary : Color.red)
                    }
                }
            } else if let error = model.identity.reportError {
                Text(error).font(.caption).foregroundStyle(.red)
            }

            Button {
                showImporter = true
            } label: {
                Label("导入 identity.pk8 与 certificate.p7b", systemImage: "square.and.arrow.down")
            }

            if model.identity.isComplete {
                Button(role: .destructive) {
                    model.identity.delete()
                } label: {
                    Label("删除已导入的身份", systemImage: "trash")
                }
            }

            if let importMessage {
                Text(importMessage)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("MFi 身份")
        } footer: {
            Text("也可以把两个文件放进「文件」App → 我的 iPhone → iap2loc → identity 目录。仓库不提供任何密钥；没有合法取得的身份，认证必然失败。")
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
                Text(model.endpointAvailable ? "可用" : "不可用")
                    .foregroundStyle(model.endpointAvailable ? Color.green : Color.red)
            }

            Picker("传输组件", selection: setting(\.transportComponent)) {
                Text("USB（16）").tag("usb")
                Text("蓝牙（17）").tag("bluetooth")
            }

            Toggle("端点探测（等待 FF55 回显）", isOn: setting(\.endpointProbe))

            DisclosureGroup("高级：私有接口枚举值", isExpanded: $advanced) {
                Stepper("连接类型 \(model.settings.connectionType)", value: setting(\.connectionType), in: 0...8)
                Stepper("传输类型 \(model.settings.transportType)", value: setting(\.transportType), in: 0...16)
                Stepper("协议类型 \(model.settings.protocolType)", value: setting(\.protocolType), in: 0...8)
                Text("这些整数没有公开文档，随系统版本变化。识别被拒（0x1D03）时先换传输组件，再考虑调整这里。")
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
            Text("端点通过 CoreAccessories 的私有接口在进程内注册，不经过蓝牙，也不需要系统配对。")
        }
    }

    // MARK: - Runtime

    private var runtimeSection: some View {
        Section {
            Toggle("后台保活（定位后台模式）", isOn: setting(\.keepAlive))
            Toggle("详细协议日志", isOn: setting(\.verboseLog))
            Picker("坐标系", selection: setting(\.datum)) {
                Text("WGS-84（默认）").tag("wgs")
                Text("GCJ-02（高德）").tag("gcj")
            }
            Stepper("默认周期 \(model.settings.defaultRate) ms",
                    value: setting(\.defaultRate), in: 10...5000, step: 10)
        } header: {
            Text("运行")
        } footer: {
            Text("后台保活需要「定位」权限：没有它，App 进入后台几分钟后会被挂起，端点随之失效。坐标系只影响应用修改时是否加 GCJ-02 偏移。")
        }
    }

    // MARK: - Support

    private var supportSection: some View {
        Section("帮助") {
            Button {
                showOnboarding = true
            } label: {
                Label("新手引导", systemImage: "sparkles")
            }
            Button {
                showHelp = true
            } label: {
                Label("使用说明", systemImage: "book")
            }
            ShareLink(item: Log.exportText()) {
                Label("导出日志", systemImage: "square.and.arrow.up")
            }
        }
    }

    private var aboutSection: some View {
        Section {
            ValueRow(label: "版本", value: AppModel.version, mono: true)
            ValueRow(label: "配置", value: model.config.file.lastPathComponent)
            Text("仅在自有设备上用于协议研究与合规测试。虚拟配件的私有接口可能随系统更新失效；本项目不提供 MFi 身份材料，也不保证定位一定被系统采纳。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        } header: {
            Text("关于")
        }
    }
}
