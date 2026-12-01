import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel
    var onFinish: () -> Void
    @State private var page = 0
    @State private var accepted = false
    @State private var showImporter = false
    @State private var importMessage: String?
    private let total = 3

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TabView(selection: $page) {
                    welcome.tag(0)
                    identityPage.tag(1)
                    devicePage.tag(2)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                footer
            }
            .background(AppTheme.background)
            .navigationTitle("新手引导 \(page + 1)/\(total)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭", action: onFinish)
                }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.data, .item],
                          allowsMultipleSelection: true) { result in
                switch result {
                case let .success(urls):
                    let outcome = model.identity.importFiles(urls)
                    var parts: [String] = []
                    if outcome.keyImported { parts.append("私钥已导入") }
                    if outcome.certificateImported { parts.append("证书已导入") }
                    parts.append(contentsOf: outcome.problems)
                    importMessage = parts.joined(separator: "\n")
                    if outcome.keyImported || outcome.certificateImported { model.applyImportedIdentity() }
                case let .failure(error): importMessage = error.localizedDescription
                }
            }
        }
        // Sheets have their own navigation environment; don't inherit the static asset tint.
        .tint(AppTheme.accent)
    }

    private var welcome: some View {
        pageScaffold(title: "让定位随你所选", subtitle: "在地图上选择地点，或输入经纬度，让 iPhone 使用你设定的位置。") {
            Image("BrandMark").resizable().scaledToFit().frame(width: 88, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(.vertical, 8).accessibilityHidden(true)
            bullet("单点定位", detail: "点选地图、搜索地点，也可以收藏常用位置。", symbol: "mappin.and.ellipse")
            bullet("路径回放", detail: "绘制或导入路径，按设定速度移动。", symbol: "point.topleft.down.curvedto.point.bottomright.up")
            bullet("随时调整", detail: "在控制台调整海拔、精度和随机偏移。", symbol: "slider.horizontal.3")
            Toggle("我已知悉：仅在自有设备上用于协议研究与合规测试，不用于欺诈或违反服务条款的场景。", isOn: $accepted)
                .font(.footnote).padding(.top, 12)
                .accessibilityIdentifier("onboarding.consent")
        }
    }

    private var identityPage: some View {
        pageScaffold(title: "导入 MFi 身份", subtitle: "开始前，准备与你的配件相匹配的私钥和证书。iap2loc 不提供身份文件。") {
            VStack(spacing: 0) {
                identityRow("私钥", file: "identity.pk8", ready: model.identity.hasKey)
                Divider().padding(.vertical, 12)
                identityRow("证书", file: "certificate.p7b", ready: model.identity.hasCertificate)
            }
            .padding(16).background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 16))
            if let report = model.identity.report {
                Label(report.keyMatchesCertificate == true ? "私钥与证书匹配" : "请检查私钥与证书是否匹配",
                      systemImage: report.keyMatchesCertificate == true ? "checkmark.shield" : "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(report.keyMatchesCertificate == true ? AppTheme.success : AppTheme.warning)
            }
            Button { showImporter = true } label: {
                Label("从文件导入", systemImage: "folder")
                    .foregroundStyle(AppTheme.accent)
                    .frame(maxWidth: .infinity, minHeight: 30)
            }
            .buttonStyle(.bordered).controlSize(.large)
            .tint(AppTheme.accent)
            .buttonBorderShape(.automatic)
            .accessibilityIdentifier("onboarding.import")
            Text("可一次选择私钥和证书，也可以分次导入。导入后会自动检查文件是否匹配。")
                .font(.footnote).foregroundStyle(AppTheme.secondary)
            if let importMessage {
                Text(importMessage).font(.footnote).foregroundStyle(AppTheme.secondary)
                    .textSelection(.enabled)
            }
        }
    }

    private var devicePage: some View {
        pageScaffold(title: "让 iPhone 采信定位", subtitle: "导入有效身份后，在控制台选择目标并点击「启动定位」，再确认状态变为「已生效」。") {
            step(1, "允许访问定位", "允许 iap2loc 获取定位，才能查看系统位置并确认结果。")
            if model.reporter.status == .notDetermined {
                Button("允许定位访问") { model.reporter.requestPermission() }
                    .buttonStyle(.bordered).controlSize(.large)
                    .accessibilityIdentifier("onboarding.permission")
            } else if !model.reporter.isAuthorized, let url = URL(string: UIApplication.openSettingsURLString) {
                Link("打开系统设置", destination: url).buttonStyle(.bordered).controlSize(.large)
            }
            step(2, "选择目标并启动", "配件会自动连接。点左上角状态可查看连接结果；地图上的系统蓝点用于对照定位。")
            step(3, "如果系统仍显示原位置", "可尝试关闭 Wi-Fi、蜂窝数据和定位服务，等待约十秒，再只打开定位服务并查看系统地图。定位稳定后恢复网络；仍未更新时可重启 iPhone 后再试。")
            HStack(spacing: 8) {
                Image(systemName: model.locationStatus.symbol)
                Text(model.locationStatus.title).font(.headline)
                Spacer()
            }
            .foregroundStyle(model.locationStatus == .effective ? AppTheme.success : AppTheme.secondary)
            Text("是否采信以系统实际回报为准。连接成功不一定代表定位已生效。")
                .font(.footnote).foregroundStyle(AppTheme.secondary)
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if page > 0 {
                Button("上一步") { withAnimation { page -= 1 } }
                    .buttonStyle(.bordered).accessibilityIdentifier("onboarding.back")
            }
            Button {
                if page == total - 1 { onFinish() } else { withAnimation { page += 1 } }
            } label: {
                Text(page == total - 1 ? "开始使用" : "下一步")
                    .foregroundStyle(page == 0 && !accepted ? AppTheme.secondary : AppTheme.onAccent)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(page == 0 && !accepted)
            .accessibilityIdentifier("onboarding.next")
        }
        .controlSize(.large).buttonBorderShape(.automatic)
        .padding(16).background(AppTheme.background)
    }

    private func pageScaffold<Content: View>(title: String, subtitle: String,
                                             @ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(title).font(.title2.bold()).foregroundStyle(AppTheme.text)
                Text(subtitle).font(.subheadline).foregroundStyle(AppTheme.secondary)
                content()
            }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private func identityRow(_ title: String, file: String, ready: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(file).font(.system(.footnote, design: .monospaced)).foregroundStyle(AppTheme.secondary)
            }
            Spacer()
            Label(ready ? "已导入" : "待导入", systemImage: ready ? "checkmark.circle.fill" : "circle")
                .font(.footnote).foregroundStyle(ready ? AppTheme.success : AppTheme.secondary)
        }
    }
    private func bullet(_ title: String, detail: String, symbol: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(AppTheme.accent).frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(AppTheme.secondary)
            }
        }
    }
    private func step(_ number: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)").font(.caption.bold()).foregroundStyle(AppTheme.accent)
                .frame(width: 26, height: 26).background(AppTheme.accent.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(AppTheme.secondary)
            }
        }
    }
}
