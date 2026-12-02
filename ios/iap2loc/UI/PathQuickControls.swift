import SwiftUI

struct PathQuickControls: View {
    @ObservedObject var model: AppModel
    @Binding var previousRadius: Double
    @Binding var offsetEnabled: Bool
    @State private var preset = "行走"
    @State private var jitterEnabled = false
    @State private var previousJitter = 5.0
    private var speed: Double { min(100, max(1, Double(model.draft.pathSpeedKmh) ?? 5)) }
    private var jitter: Double { min(20, max(0, Double(model.draft.speedJitterKmh) ?? 0)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            LocationQuickControls(model: model, previousRadius: $previousRadius,
                                  offsetEnabled: $offsetEnabled, showsOffset: false, showsRandomFields: false)
            Divider().overlay(AppTheme.separator)
            Picker("循环模式", selection: Binding(get: { model.draft.pathLoop },
                                                   set: { model.setQuickFlag(\.pathLoop, value: $0) })) {
                Text("路径循环").tag(true)
                Text("到终点停止").tag(false)
            }
            .pickerStyle(.segmented).accessibilityIdentifier("console.path.loop")
            Text("速度模式").font(.subheadline.weight(.semibold))
            if model.target.pathTimed {
                Text("按 GPX 时间戳回放；改用设定速度后可调整速度与抖动。")
                    .font(.caption).foregroundStyle(AppTheme.secondary)
                Button("改用设定速度") {
                    model.useConstantRouteSpeed()
                }.buttonStyle(.bordered).tint(AppTheme.accent)
            } else {
                Picker("速度模式", selection: Binding(get: { preset }, set: { value in
                    preset = value
                    if value != "自定义" { model.setQuickParameter(\.pathSpeedKmh, value: value == "行走" ? 5 : 60) }
                })) {
                    Text("行走").tag("行走")
                    Text("驾车").tag("驾车")
                    Text("自定义").tag("自定义")
                }
                .pickerStyle(.segmented).accessibilityIdentifier("console.path.speedMode")
                HStack {
                    Text(preset == "自定义" ? "自定义速度" : "设定速度")
                    Spacer()
                    Text(String(format: "%.0f km/h", speed)).monospacedDigit()
                        .accessibilityIdentifier("console.path.speed.value")
                }.font(.subheadline)
                if preset == "自定义" {
                    Slider(value: Binding(get: { speed }, set: { model.setQuickParameter(\.pathSpeedKmh, value: $0) }),
                           in: 1...100, step: 1)
                        .tint(AppTheme.accent).accessibilityLabel("自定义速度")
                        .accessibilityIdentifier("console.path.speed")
                }
                AlignedSwitch("抖动", identifier: "console.path.jitter.toggle", isOn: Binding(get: { jitterEnabled }, set: {
                    jitterEnabled = $0
                    model.setQuickParameter(\.speedJitterKmh, value: $0 ? previousJitter : 0)
                }))
                if jitterEnabled {
                    HStack {
                        Text("速度抖动")
                        Spacer()
                        Text(String(format: "±%.0f km/h", jitter)).monospacedDigit()
                    }.font(.subheadline)
                    Slider(value: Binding(get: { jitter }, set: {
                        previousJitter = $0
                        model.setQuickParameter(\.speedJitterKmh, value: $0)
                    }), in: 0...20, step: 1)
                        .tint(AppTheme.accent).accessibilityLabel("速度抖动幅度")
                        .accessibilityIdentifier("console.path.jitter")
                }
            }
            Text(model.locationStatus == .effective && model.locationState == .running
                 ? String(format: "当前速度 %.1f km/h", model.target.resolvedPathSpeedMps * 3.6)
                 : "等待定位启动并生效后开始行走")
                .font(.caption).foregroundStyle(AppTheme.secondary)
                .accessibilityIdentifier("console.path.playback")
        }
        .onAppear {
            preset = speed == 5 ? "行走" : speed == 60 ? "驾车" : "自定义"
            jitterEnabled = jitter > 0
            if jitter > 0 { previousJitter = jitter }
        }
    }
}
