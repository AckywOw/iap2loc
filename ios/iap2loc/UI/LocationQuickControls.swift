import SwiftUI

/// 与完整参数页编辑同一份已应用草稿，随机结果直接读取定位模型。
struct LocationQuickControls: View {
    @ObservedObject var model: AppModel
    @Binding var previousRadius: Double
    @Binding var offsetEnabled: Bool

    var showsOffset = true
    var showsRandomFields = true

    private var radius: Double { max(0, Double(model.draft.jitter) ?? 0) }

    var body: some View {
        VStack(spacing: 18) {
            if showsOffset {
                offset
                Divider().overlay(AppTheme.separator)
            }
            parameter(title: "海拔", key: \.altitude, fallback: 0,
                      randomTitle: "随机海拔", randomKey: \.jitterAltitude, id: "altitude",
                      minimumKey: \.altitudeMin, maximumKey: \.altitudeMax,
                      defaultMinimum: 5, defaultMaximum: 20, floor: nil)
            Divider().overlay(AppTheme.separator)
            parameter(title: "精度", key: \.accuracy, fallback: 5,
                      randomTitle: "随机精度", randomKey: \.jitterAccuracy, id: "accuracy",
                      minimumKey: \.accuracyMin, maximumKey: \.accuracyMax,
                      defaultMinimum: 3, defaultMaximum: 12, floor: 0.1)
        }
        .padding(.vertical, 6)
        .onAppear { rememberRadius(radius) }
        .onChange(of: radius) { rememberRadius($0) }
    }

    private func parameter(title: String, key: WritableKeyPath<TargetDraft, String>,
                           fallback: Double, randomTitle: String, randomKey: WritableKeyPath<TargetDraft, Bool>,
                           id: String, minimumKey: WritableKeyPath<TargetDraft, String>,
                           maximumKey: WritableKeyPath<TargetDraft, String>,
                           defaultMinimum: Double, defaultMaximum: Double, floor: Double?) -> some View {
        let random = model.draft[keyPath: randomKey]
        return VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 12) {
                    Text(title).font(QuickControlType.label).foregroundStyle(AppTheme.text)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 4)
                    valueControl(title, key: key, fallback: fallback, floor: floor, id: id,
                                 random: random, result: id == "altitude" ? model.target.resolvedAltitude : model.target.resolvedAccuracy)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(AppTheme.text)
                    valueControl(title, key: key, fallback: fallback, floor: floor, id: id,
                                 random: random, result: id == "altitude" ? model.target.resolvedAltitude : model.target.resolvedAccuracy)
                }
            }
            if showsRandomFields {
            AlignedSwitch(randomTitle, identifier: "console.quick.random\(id == "altitude" ? "Altitude" : "Accuracy")", isOn: Binding(get: { model.draft[keyPath: randomKey] },
                                               set: { model.setQuickFlag(randomKey, value: $0) }))
                .font(.subheadline).foregroundStyle(AppTheme.secondary)
            }
            if random && showsRandomFields {
                rangeRow("最小", title: title, key: minimumKey, fallback: defaultMinimum,
                         floor: floor, ceilingKey: maximumKey, ceilingFallback: defaultMaximum, id: "\(id)Min")
                rangeRow("最大", title: title, key: maximumKey, fallback: defaultMaximum,
                         floor: floor, floorKey: minimumKey, floorFallback: defaultMinimum, id: "\(id)Max")
            }
        }
    }

    private func rangeRow(_ label: String, title: String, key: WritableKeyPath<TargetDraft, String>,
                          fallback: Double, floor: Double?, floorKey: WritableKeyPath<TargetDraft, String>? = nil,
                          floorFallback: Double = 0, ceilingKey: WritableKeyPath<TargetDraft, String>? = nil,
                          ceilingFallback: Double = 0, id: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                Text(label).font(.caption).foregroundStyle(AppTheme.secondary)
                Spacer(minLength: 4)
                valueControl("\(title)\(label)值", key: key, fallback: fallback, floor: floor,
                             floorKey: floorKey, floorFallback: floorFallback,
                             ceilingKey: ceilingKey, ceilingFallback: ceilingFallback, id: id)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.caption).foregroundStyle(AppTheme.secondary)
                valueControl("\(title)\(label)值", key: key, fallback: fallback, floor: floor,
                             floorKey: floorKey, floorFallback: floorFallback,
                             ceilingKey: ceilingKey, ceilingFallback: ceilingFallback, id: id)
            }
        }
    }

    private func valueControl(_ title: String, key: WritableKeyPath<TargetDraft, String>, fallback: Double,
                              floor: Double?, floorKey: WritableKeyPath<TargetDraft, String>? = nil,
                              floorFallback: Double = 0, ceilingKey: WritableKeyPath<TargetDraft, String>? = nil,
                              ceilingFallback: Double = 0, id: String, random: Bool = false,
                              result: Double? = nil) -> some View {
        let automatic = id == "accuracy" && (Double(model.draft[keyPath: key]) ?? 0) <= 0
        let displayed = random ? result.map { String(format: "%.1f m", $0) } ?? "—"
            : automatic ? "自动" : String(format: "%.1f m", Double(model.draft[keyPath: key]) ?? fallback)
        func adjust(_ delta: Double) {
            let raw = Double(model.draft[keyPath: key]) ?? fallback
            let current = id == "accuracy" && raw <= 0 ? fallback : raw
            let lower = max(floor ?? -Double.greatestFiniteMagnitude,
                            floorKey.map { Double(model.draft[keyPath: $0]) ?? floorFallback } ?? -Double.greatestFiniteMagnitude)
            let upper = ceilingKey.map { Double(model.draft[keyPath: $0]) ?? ceilingFallback } ?? Double.greatestFiniteMagnitude
            model.setQuickParameter(key, value: min(max(lower, upper), max(lower, current + delta)))
        }
        return HStack(spacing: 2) {
            adjustmentButton("减少\(title)", symbol: "minus", id: "\(id).decrease", enabled: !random) { adjust(-1) }
            Text(displayed)
                .font(QuickControlType.value)
                .foregroundStyle(AppTheme.text).lineLimit(1).minimumScaleFactor(0.65)
                .frame(minWidth: 72)
                .offset(x: 8)
                .accessibilityIdentifier("console.quick.\(id).value")
            adjustmentButton("增加\(title)", symbol: "plus", id: "\(id).increase", enabled: !random) { adjust(1) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("console.quick.\(id)")
    }

    private var offset: some View {
        VStack(spacing: 8) {
            AlignedSwitch("随机偏移", identifier: "console.quick.randomOffset", isOn: Binding(get: { offsetEnabled }, set: {
                offsetEnabled = $0
                model.setQuickParameter(\.jitter, value: $0 ? previousRadius : 0)
            }))
            .font(.subheadline.weight(.semibold))
            if offsetEnabled {
                HStack {
                    Text("偏移半径").font(.subheadline).foregroundStyle(AppTheme.secondary)
                    Spacer(minLength: 4)
                    Text(String(format: "%.1f m", radius))
                        .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                        .accessibilityIdentifier("console.quick.jitter.value")
                }
                HStack(spacing: 4) {
                    adjustmentButton("减小偏移半径", symbol: "minus", id: "jitter.decrease", alignment: .leading) {
                        setRadius(radius - 5)
                    }
                    Slider(value: Binding(get: { min(50, radius) }, set: { setRadius($0) }),
                           in: 0...50, step: 1)
                        .tint(AppTheme.accent).accessibilityLabel("偏移半径")
                        .accessibilityValue(String(format: "%.1f m", radius))
                        .accessibilityHint("快捷调整范围为 0 到 50 米")
                        .accessibilityIdentifier("console.quick.jitter")
                    adjustmentButton("增大偏移半径", symbol: "plus", id: "jitter.increase") {
                        setRadius(radius + 5)
                    }
                }
            }
        }
    }

    private func rememberRadius(_ value: Double) {
        guard offsetEnabled else { return }
        previousRadius = min(50, max(0, value))
    }

    private func setRadius(_ value: Double) {
        offsetEnabled = true
        previousRadius = min(50, max(0, value))
        model.setQuickParameter(\.jitter, value: previousRadius)
    }

    private func adjustmentButton(_ label: String, symbol: String, id: String, enabled: Bool = true,
                                  alignment: Alignment = .trailing,
                                  action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppTheme.text)
                .frame(width: 28, height: 28)
                .background(AppTheme.secondary.opacity(0.10), in: Circle())
                .frame(width: 44, height: 44, alignment: alignment).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
        .accessibilityIdentifier("console.quick.\(id)")
        .buttonHint(label) { model.showToast($0) }
        .disabled(!enabled).opacity(enabled ? 1 : 0.32)
    }
}

/// Separate the native switch from its label so its intrinsic trailing edge aligns with other controls.
struct AlignedSwitch: View {
    let title: String
    @Binding var isOn: Bool
    let identifier: String
    init(_ title: String, identifier: String, isOn: Binding<Bool>) {
        self.title = title; self.identifier = identifier; _isOn = isOn
    }
    var body: some View {
        HStack(spacing: 12) {
            Text(title)
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch)
                .tint(AppTheme.accent).fixedSize().frame(minHeight: 44)
                .accessibilityIdentifier(identifier)
        }
        .accessibilityElement(children: .contain)
    }
}

enum QuickControlType {
    static let label = Font.subheadline.weight(.semibold)
    static let value = Font.system(.subheadline, design: .monospaced).weight(.semibold)
}
