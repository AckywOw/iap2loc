import SwiftUI
import UniformTypeIdentifiers

struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel
    var onFinish: () -> Void

    @State private var page = 0
    @State private var accepted = false
    @State private var showImporter = false
    @State private var importMessage: String?

    private let total = 6

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TabView(selection: $page) {
                    welcome.tag(0)
                    mechanism.tag(1)
                    identityPage.tag(2)
                    endpointPage.tag(3)
                    devicePage.tag(4)
                    verifyPage.tag(5)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                footer
            }
            .background(AppTheme.background)
            .navigationTitle("新手引导 \(page + 1)/\(total)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { onFinish() }
                }
            }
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
                    importMessage = parts.joined(separator: "\n")
                case let .failure(error):
                    importMessage = error.localizedDescription
                }
            }
        }
    }

    // MARK: - Pages

    private var welcome: some View {
        pageScaffold(title: "在 iPhone 上直接完成", subtitle: "iap2loc 把一个虚拟的 iAP2 配件注册到系统里，不需要蓝牙配对，也不需要另一台电脑。") {
            Image("BrandMark")
                .resizable().scaledToFit().frame(width: 88, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .shadow(color: AppTheme.violet.opacity(0.18), radius: 24, y: 8)
                .padding(.vertical, 12)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 10) {
                bullet("支持 iOS 16 及以上，未越狱。")
                bullet("链路完全在 App 进程内，延迟低、没有射频抖动。")
                bullet("依赖 CoreAccessories 私有接口，系统升级后可能失效。")
                bullet("需要合法取得的 MFi 身份（identity.pk8 + certificate.p7b），仓库不提供。")
                bullet("定位是否被系统采纳还受 Wi-Fi / 蜂窝比对与定位缓存影响。")
            }

            Toggle(isOn: $accepted) {
                Text("我已知悉：仅在自有设备上用于协议研究与合规测试，不用于欺诈或违反服务条款的场景。")
                    .font(.footnote)
            }
            .padding(.top, 6)
        }
    }

    private var mechanism: some View {
        pageScaffold(title: "它是怎么工作的", subtitle: "") {
            VStack(alignment: .leading, spacing: 12) {
                step(1, "注册端点", "向 CoreAccessories 申请一个虚拟连接和端点，发布后系统把它当成待识别配件。")
                step(2, "链路握手", "在 socketpair 上跑 iAP2 链路层：探测序列、速率协商、序号与重传。")
                step(3, "识别", "回复 0x1D01，声明 USB 传输组件与定位组件；缺一项就会被 0x1D03 拒绝。iOS 版没有蓝牙链路，组件 17 不使用。")
                step(4, "认证", "用导入的 P-256 私钥应答 MFi-v3 挑战，签名是 64 字节 r‖s。")
                step(5, "推流", "手机订阅 0xFFFA 后，按周期下发 0xFFFB，里面是 GGA/RMC 语句。")
                step(6, "采纳", "系统把 NMEA 交给 locationd；必要时关闭再打开定位服务以刷新缓存。")
            }
        }
    }

    private var identityPage: some View {
        pageScaffold(title: "导入 MFi 身份", subtitle: "没有身份也能创建配件、完成识别，但认证不会通过，定位不会被采纳。") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    StatusDot(ok: model.identity.hasKey)
                    Text("identity.pk8")
                    Spacer()
                    Text(model.identity.hasKey ? "已就绪" : "缺失").foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    StatusDot(ok: model.identity.hasCertificate)
                    Text("certificate.p7b")
                    Spacer()
                    Text(model.identity.hasCertificate ? "已就绪" : "缺失").foregroundStyle(.secondary)
                }

                if let report = model.identity.report {
                    Text("证书 \(report.certificates.count) 张，私钥" + (report.keyMatchesCertificate == true ? "匹配" : "未匹配"))
                        .font(.caption)
                        .foregroundStyle(report.keyMatchesCertificate == true ? Color.green : Color.orange)
                }

                Button {
                    showImporter = true
                } label: {
                    Label("选择两个文件导入", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.borderedProminent)

                if let importMessage {
                    Text(importMessage).font(.caption2).foregroundStyle(.secondary)
                }

                HintText("也可以把文件放进「文件」App → 我的 iPhone → iap2loc → identity。私钥是 SEC1 格式时，先转成 PKCS#8：openssl pkcs8 -topk8 -nocrypt -in key.pem -outform DER -out identity.pk8")
            }
        }
    }

    private var endpointPage: some View {
        pageScaffold(title: "注册虚拟配件", subtitle: "端点创建后会做一次探测：发 FF 55 02 00 EE 10，等系统原样回显。") {
            VStack(alignment: .leading, spacing: 10) {
                if model.sessions.isEmpty {
                    Button {
                        model.startSession()
                    } label: {
                        Label("启动虚拟配件", systemImage: "plus.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.endpointAvailable)
                } else {
                    ForEach(model.sessions) { session in
                        HStack {
                            StageBadge(stage: session.stage)
                            Text(session.label).font(.subheadline)
                            Spacer()
                            Text("已发送 \(session.sent)").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }

                if !model.endpointAvailable {
                    Text("当前系统不可用：\(VirtualAccessory.loadError ?? "CoreAccessories 无法加载")")
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                HintText("如果提示「端点未就绪」，说明端点没被系统接上：先到设置的「端点诊断」看六个选择器是否都 OK，再核对连接/传输/协议三个枚举值。")
            }
        }
    }

    private var devicePage: some View {
        pageScaffold(title: "让 iPhone 采用它", subtitle: "iOS 26 起定位缓存更顽固，切换定位源通常要按下面的顺序做：") {
            VStack(alignment: .leading, spacing: 12) {
                step(1, "关闭 Wi-Fi、蜂窝数据和定位服务", "等待十秒左右，让 locationd 拆掉旧的 provider。")
                step(2, "只打开定位服务", "此时不要打开 Wi-Fi。")
                step(3, "打开「地图」", "确认蓝点落在你设定的坐标上，而不是真实位置。")
                step(4, "再打开 Wi-Fi，最后打开数据", "等定位稳定后再恢复网络；跨城或跨国时飞行模式更稳。")
                step(5, "仍然不准", "关闭 Wi-Fi、数据、定位服务后重启设备，再从第 2 步开始。")
            }
            HintText("底部「日志」可以看到 0x1D02 识别通过、0xAA05 认证成功、0xFFFA 订阅与 0xFFFB 推流。")
        }
    }

    private var verifyPage: some View {
        pageScaffold(title: "确认结果", subtitle: "只看 ACK 不够：系统是否真的采纳，要看 CoreLocation 的定位来源。") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    StatusDot(ok: model.reporter.producedByAccessory == true)
                    Text(model.verificationText)
                }

                if let location = model.reporter.lastLocation {
                    let distance = model.distanceToDevice ?? 0
                    ValueRow(label: "与目标距离", value: distance.distanceText)
                    ValueRow(label: "系统坐标", value: String(format: "%.6f, %.6f",
                                                         location.coordinate.latitude,
                                                         location.coordinate.longitude), mono: true)
                } else {
                    HintText("还没有定位数据：请在设置里允许「定位」权限。")
                }

                if model.reporter.status == .notDetermined {
                    Button("请求定位权限") { model.reporter.requestPermission() }
                        .buttonStyle(.bordered)
                }

                HintText("「系统当前定位来自本配件」同时距离接近目标，才算真正生效。若一直不是，回到上一步刷新缓存。")
            }
        }
    }

    // MARK: - Chrome

    private var footer: some View {
        HStack(spacing: 12) {
            if page > 0 {
                Button("上一步") {
                    withAnimation { page -= 1 }
                }
                .buttonStyle(SecondaryActionStyle())
            }

            Spacer()

            if page < total - 1 {
                Button("下一步") {
                    withAnimation { page += 1 }
                }
                .buttonStyle(PrimaryActionStyle())
                .disabled(page == 0 && !accepted)
            } else {
                Button("开始使用") { onFinish() }
                .buttonStyle(PrimaryActionStyle())
            }
        }
        .padding(16)
        .background(AppTheme.background)
    }

    private func pageScaffold<Content: View>(title: String, subtitle: String,
                                             @ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(title).font(.title2.bold()).foregroundStyle(AppTheme.text)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
                content()
                Spacer(minLength: 0)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("•").foregroundStyle(.secondary)
            Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func step(_ number: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.caption.bold())
                .frame(width: 22, height: 22)
                .background(Color.accentColor.opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
