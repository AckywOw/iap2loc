import SwiftUI

struct PathQuickControls: View {
    @ObservedObject var model: AppModel
    @Binding var previousRadius: Double
    @Binding var offsetEnabled: Bool
    @State private var jitterEnabled = false
    @State private var previousJitter = 5.0
    private var progress: Double {
        guard model.target.routeLengthMeters > 0 else { return 0 }
        return min(1, max(0, model.target.pathTravelledMeters / model.target.routeLengthMeters))
    }
    private var range: ClosedRange<Double> { model.pathSpeedProfile.range }
    private var speed: Double { min(range.upperBound, max(range.lowerBound, Double(model.draft.pathSpeedKmh) ?? 5)) }
    private var jitter: Double { min(20, max(0, Double(model.draft.speedJitterKmh) ?? 0)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("路径进度").font(QuickControlType.label)
                Spacer()
                Text(String(format: "%.0f%%", progress * 100)).font(QuickControlType.value)
                    .accessibilityIdentifier("console.path.progress.value")
            }
            Slider(value: Binding(get: { progress }, set: { model.seekRouteProgress($0) }), in: 0...1,
                   onEditingChanged: { editing in
                       if editing { model.beginRouteSeek() } else { model.endRouteSeek() }
                   })
                .tint(AppTheme.accent).accessibilityLabel("路径进度")
                .accessibilityIdentifier("console.path.progress")
                .disabled(model.target.routeLengthMeters <= 0)

            Picker("循环模式", selection: Binding(get: { model.draft.pathLoop },
                                                   set: { model.setQuickFlag(\.pathLoop, value: $0) })) {
                Text("路径循环").tag(true)
                Text("到终点停止").tag(false)
            }
            .pickerStyle(.segmented).accessibilityIdentifier("console.path.loop")
            if model.target.pathTimed {
                Text("按 GPX 时间戳回放；改用设定速度后可调整速度与抖动。")
                    .font(.caption).foregroundStyle(AppTheme.secondary)
                Button("改用设定速度") { model.useConstantRouteSpeed() }
                    .buttonStyle(.bordered).tint(AppTheme.accent)
                    .buttonHint("改用滑动条设定速度") { model.showToast($0) }
            } else {
                Picker("行走、驾车或自定义", selection: Binding(get: { model.pathSpeedProfile }, set: { model.choosePathSpeedProfile($0) })) {
                    ForEach(PathSpeedProfile.allCases) { profile in Text(profile.title).tag(profile) }
                }
                .pickerStyle(.segmented).accessibilityIdentifier("console.path.speedMode")
                HStack {
                    Text("设定速度").font(QuickControlType.label)
                    Spacer()
                    Text(String(format: "%.0f km/h", speed)).font(QuickControlType.value)
                        .accessibilityIdentifier("console.path.speed.value")
                }
                Slider(value: Binding(get: { speed }, set: { model.setQuickParameter(\.pathSpeedKmh, value: $0) }),
                       in: range, step: 1)
                    .tint(AppTheme.accent).accessibilityLabel("设定速度")
                    .accessibilityIdentifier("console.path.speed")
                HStack {
                    Text(String(format: "%.0f km/h", range.lowerBound))
                    Spacer()
                    Text(String(format: "%.0f km/h", range.upperBound))
                }.font(.caption).foregroundStyle(AppTheme.secondary)
                AlignedSwitch("抖动", identifier: "console.path.jitter.toggle", isOn: Binding(get: { jitterEnabled }, set: {
                    jitterEnabled = $0
                    model.setQuickParameter(\.speedJitterKmh, value: $0 ? previousJitter : 0)
                })).font(QuickControlType.label)
                if jitterEnabled {
                    HStack {
                        Text("速度抖动").font(QuickControlType.label)
                        Spacer()
                        Text(String(format: "±%.0f km/h", jitter)).font(QuickControlType.value)
                    }
                    Slider(value: Binding(get: { jitter }, set: {
                        previousJitter = $0
                        model.setQuickParameter(\.speedJitterKmh, value: $0)
                    }), in: 0...20, step: 1)
                        .tint(AppTheme.accent).accessibilityLabel("速度抖动幅度")
                        .accessibilityIdentifier("console.path.jitter")
                }
            }
            AlignedSwitch("拟真模式", identifier: "console.path.realism", isOn: Binding(
                get: { model.draft.pathRealism }, set: { model.setQuickFlag(\.pathRealism, value: $0) }))
                .font(QuickControlType.label)
            Divider().overlay(AppTheme.separator)
            LocationQuickControls(model: model, previousRadius: $previousRadius,
                                  offsetEnabled: $offsetEnabled, showsOffset: false, showsRandomFields: false)
            Text(model.pathMovementPaused && model.locationState == .running ? "移动已暂停，定位保持运行"
                 : model.locationStatus == .effective && model.locationState == .running
                 ? String(format: "当前速度 %.1f km/h", model.target.resolvedPathSpeedMps * 3.6)
                 : "等待定位启动并生效后开始行走")
                .font(.caption).foregroundStyle(AppTheme.secondary)
                .accessibilityIdentifier("console.path.playback")
        }
        .onDisappear { model.endRouteSeek() }
        .onAppear {
            jitterEnabled = jitter > 0
            if jitter > 0 { previousJitter = jitter }
        }
    }
}
