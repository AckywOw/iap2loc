import SwiftUI

struct HelpView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    section("一分钟上手", [
                        "「控制台」里点「启动虚拟配件」，等状态变成「推流中」。",
                        "在地图上点选目标，或搜索地点、使用收藏。",
                        "按引导里「让 iPhone 采用它」的顺序切换定位源。",
                        "日志里看到 rx 0xFFFA 与 tx 0xFFFB，说明链路已经通了。",
                    ])

                    section("状态含义", [
                        "连接中：正在创建端点并做探测。",
                        "链路协商：探测序列与速率协商，通常一秒内完成。",
                        "识别中 / 认证中：等手机发 0x1D00 与 0xAA00。",
                        "等待订阅：认证通过，等 0xFFFA。此时打开地图或导航会触发订阅。",
                        "推流中：0xFFFB 已按周期下发。",
                    ])

                    section("常见问题", [
                        "端点未就绪：端点没被系统接上。先看设置里的「端点诊断」，确认六个选择器都是 OK；再核对连接/传输/协议枚举值。端点探测只用于单独诊断，不要和会话同时开。",
                        "识别被拒 0x1D03：日志会列出参数 ID。6/7 是消息列表，16 是 USB 传输组件（iOS 必填），22 是定位组件。",
                        "认证失败 0xAA04：私钥与证书不配套，或证书链不被接受。",
                        "一直不是本配件：iOS 26 之后需要关闭再打开定位服务刷新缓存；必要时重启设备。",
                        "后台几分钟后断开：确认「后台保活」开启，并允许「始终」或「使用期间」定位。",
                    ])

                    section("安全与边界", [
                        "仓库不包含任何 MFi 私钥或证书，导入的材料只保存在本机。",
                        "私有接口的类名、方法签名与枚举值可能随系统更新变化，本 App 会先校验再调用，失败时给出诊断。",
                        "定位是否生效取决于系统融合策略，本项目不保证绕过任何检测。",
                    ])
                }
                .padding(20)
            }
            .background(AppTheme.background)
            .navigationTitle("使用说明")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private func section(_ title: String, _ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            ForEach(items, id: \.self) { item in
                HStack(alignment: .top, spacing: 8) {
                    Text("•").foregroundStyle(.secondary)
                    Text(item).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
