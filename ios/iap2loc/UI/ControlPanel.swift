import SwiftUI

/// The floating control card: target summary, the one start/stop action, and the mode-specific
/// details behind a drag/tap expand. It is the second visual anchor of the console after the map.
struct ControlPanel: View {
    @ObservedObject var model: AppModel
    @Binding var expanded: Bool
    var maxHeight: CGFloat
    var onConfig: () -> Void
    var onRoute: () -> Void
    var onFavorite: () -> Void
    var onClear: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @State private var collapsedHeight: CGFloat = 200
    @State private var dragStartHeight: CGFloat?
    @State private var dragOffset: CGFloat = 0
    private var upperHeight: CGFloat { max(maxHeight, collapsedHeight) }
    private var interactiveHeight: CGFloat {
        let start = dragStartHeight ?? (expanded ? upperHeight : collapsedHeight)
        return min(upperHeight, max(collapsedHeight, start - dragOffset))
    }
    private var showsDetails: Bool { expanded || (dragStartHeight != nil && interactiveHeight > collapsedHeight + 1) }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: AppTheme.panelRadius, style: .continuous)
    }

    var body: some View {
        panelContent
            .liquidGlass(in: shape)
            .floatingShadow()
            .overlay(alignment: .top) { handle }
    }

    @ViewBuilder private var panelContent: some View {
        if (typeSize.isAccessibilitySize && expanded) || verticalSizeClass == .compact {
            ScrollView {
                VStack(spacing: 12) {
                    summary
                    if showsDetails { details }
                }
                .padding(.horizontal, 16)
                .padding(.top, 28)
                .padding(.bottom, 16)
            }
            .frame(height: dragStartHeight != nil ? interactiveHeight : upperHeight)
            .accessibilityIdentifier("console.panel.details")
        } else {
            VStack(spacing: 12) {
                VStack(spacing: 8) { summary }
                    .background(GeometryReader { geometry in
                        Color.clear.preference(key: CollapsedPanelHeight.self, value: geometry.size.height + 40)
                    })
                if showsDetails {
                    ScrollView {
                        details.padding(.bottom, 4)
                    }
                    .accessibilityIdentifier("console.panel.details")
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 28)
            .padding(.bottom, 12)
            .frame(height: expanded || dragStartHeight != nil ? interactiveHeight : nil, alignment: .top)
            .onPreferenceChange(CollapsedPanelHeight.self) { if $0 > 0 { collapsedHeight = $0 } }
            .clipped()
        }
    }

    private var summary: some View {
        Group {
            targetRow
            primaryAction
        }
    }

    // MARK: - Handle

    private var handle: some View {
        let drag = DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { value in
                var transaction = Transaction()
                transaction.animation = nil
                withTransaction(transaction) {
                    if dragStartHeight == nil { dragStartHeight = expanded ? upperHeight : collapsedHeight }
                    dragOffset = value.translation.height
                }
            }
            .onEnded { value in
                let initial = dragStartHeight ?? (expanded ? upperHeight : collapsedHeight)
                let projectedHeight = initial - value.predictedEndTranslation.height
                let destination = projectedHeight > (collapsedHeight + upperHeight) / 2
                withAnimation(reduceMotion ? nil : .interactiveSpring(response: 0.38, dampingFraction: 0.86)) {
                    expanded = destination
                    dragStartHeight = nil
                    dragOffset = 0
                }
            }
        return Capsule()
            .fill(AppTheme.secondary.opacity(0.5))
            .frame(width: 36, height: 4)
            // A grabber only needs a thin grip; the full-width strip underneath keeps the drag
            // target usable without pushing the target row down the card.
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
            // A grip follows the finger, so a Button may still receive its release inside its
            // moving bounds. Exclusive recognition prevents a drag also triggering a tap.
            .gesture(drag.exclusively(before: TapGesture().onEnded { toggle() }))
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { toggle() }
            .accessibilityLabel(expanded ? "收起控制面板" : "展开控制面板")
            .accessibilityIdentifier("console.panel.toggle")
    }

    private func toggle() {
        setExpanded(!expanded)
    }

    private func setExpanded(_ value: Bool) {
        guard expanded != value else { return }
        withAnimation(reduceMotion ? nil : .interactiveSpring(response: 0.38, dampingFraction: 0.86)) { expanded = value }
    }

    // MARK: - Target

    private var targetRow: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                Circle()
                    .fill(AppTheme.accent.opacity(model.targetSelected ? 0.14 : 0.06))
                    .frame(width: 40, height: 40)
                Image(systemName: model.draft.mode == .path
                      ? "point.topleft.down.curvedto.point.bottomright.up"
                      : "mappin.and.ellipse")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(model.targetSelected ? AppTheme.accent : AppTheme.secondary)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(targetTitle)
                    .accessibilityIdentifier("console.target.title")
                    .font(.headline)
                    .foregroundStyle(AppTheme.text)
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                Text(targetDetail)
                    .accessibilityIdentifier("console.target.coordinates")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.secondary)
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
            }

            Spacer(minLength: 4)

            if model.targetSelected && !typeSize.isAccessibilitySize {
                Button(action: onFavorite) {
                    Image(systemName: "heart")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppTheme.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("收藏当前坐标")
                .accessibilityIdentifier("console.favorite")

                Button(action: onClear) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17, weight: .regular))
                        .foregroundStyle(AppTheme.secondary.opacity(0.8))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除目标位置")
                .accessibilityIdentifier("console.target.clear")
            }
        }
    }

    private var targetTitle: String {
        guard model.targetSelected else { return "未选择位置" }
        if let name = model.targetName, !name.isEmpty { return name }
        return model.draft.mode == .path ? "路径目标" : "已选择位置"
    }

    private var targetDetail: String {
        guard model.targetSelected else { return "轻点地图或搜索地点" }
        let point = model.draft.mode == .path
            ? (model.route.first?.point ?? model.targetPoint)
            : model.targetPoint
        var text = String(format: "%.5f, %.5f", point.latitude, point.longitude)
        if let altitude = model.target.resolvedAltitude {
            text += String(format: " · %.0f m", altitude)
        }
        return text
    }

    // MARK: - Primary action

    @ViewBuilder private var primaryAction: some View {
        switch model.locationState {
        case .preparing:
            VStack(spacing: 4) {
                HStack(spacing: 8) {
                    ProgressView().tint(AppTheme.accent)
                    Text("正在启动定位…").font(.subheadline.weight(.semibold))
                }
                Button("取消启动", role: .cancel) { model.stopLocation() }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("console.cancel")
            }
            .accessibilityElement(children: .contain)

        case .stopping:
            HStack(spacing: 10) {
                ProgressView()
                    .tint(AppTheme.text)
                Text("正在停止…")
                    .font(.headline)
                    .foregroundStyle(AppTheme.text)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(AppTheme.accent.opacity(0.16), in: Capsule())
            .accessibilityIdentifier("console.busy")

        case .running:
            Button { model.stopLocation() } label: {
                Label("停止定位", systemImage: "stop.fill")
                    .font(.headline)
                    .foregroundStyle(AppTheme.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 32)
            }
            .locationActionStyle(destructive: true)
            .accessibilityIdentifier("console.stop")

        case .idle, .failed:
            Button {
                if case .failed = model.locationState {
                    model.retryAccessory()
                } else {
                    model.startLocation()
                }
            } label: {
                Label(model.locationState.isFailed ? "重新连接" : "启动定位", systemImage: "play.fill")
                    .font(.headline)
                    .foregroundStyle(model.targetSelected ? AppTheme.onAccent : AppTheme.secondary)
                    .frame(maxWidth: .infinity, minHeight: 32)
            }
            .locationActionStyle()
            .disabled(!model.targetSelected)
            .accessibilityIdentifier("console.start")
        }
    }

    // MARK: - Expanded details

    private var details: some View {
        VStack(spacing: 12) {
            Divider().overlay(AppTheme.separator)
            modePicker
            if model.draft.mode == .point {
                pointDetails
            } else {
                pathDetails
            }
            HStack(spacing: 8) {
                Button(action: onConfig) {
                    Label("定位参数", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(QuietActionStyle())
                .accessibilityIdentifier("console.config")

                if model.draft.mode == .path {
                    Button(action: onRoute) {
                        Label("编辑路径", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                    }
                    .buttonStyle(QuietActionStyle())
                    .accessibilityIdentifier("console.route")
                }
            }
            if typeSize.isAccessibilitySize && model.targetSelected {
                Button(action: onFavorite) { Label("收藏当前坐标", systemImage: "heart") }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("console.favorite")
            }
            hint
        }
    }

    private var modePicker: some View {
        Picker("定位模式", selection: Binding(
            get: { model.draft.mode },
            set: { model.setMode($0) }
        )) {
            Text("单点").tag(TargetMode.point)
            Text("路径").tag(TargetMode.path)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("console.mode")
    }

    private var pointDetails: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                metric("纬度", String(format: "%.5f", model.targetPoint.latitude))
                metric("经度", String(format: "%.5f", model.targetPoint.longitude))
            }
            HStack(spacing: 10) {
                metric("海拔", String(format: "%.0f m", model.target.resolvedAltitude ?? 0))
                metric("精度", model.target.resolvedAccuracy.map { String(format: "%.1f m", $0) } ?? "自动")
                    .accessibilityIdentifier("console.metric.accuracy")
            }
            quickControls
        }
    }

    private var quickControls: some View {
        VStack(spacing: 12) {
            Divider().overlay(AppTheme.separator)
            quickStepper("海拔", key: \.altitude, fallback: 0, step: 1, minimum: nil, id: "altitude")
                .disabled(model.draft.jitterAltitude)
            quickToggle("随机海拔", key: \.jitterAltitude, id: "randomAltitude")
            quickStepper("精度", key: \.accuracy, fallback: 5, step: 1, minimum: 0.5, id: "accuracy")
                .disabled(model.draft.jitterAccuracy)
            quickToggle("随机精度", key: \.jitterAccuracy, id: "randomAccuracy")
            quickStepper("偏移半径", key: \.jitter, fallback: 0, step: 5, minimum: 0, id: "jitter")
            Text("调整后立即应用。偏移半径为 0 时关闭随机偏移；随机范围可在「定位参数」中设置。")
                .font(.caption).foregroundStyle(AppTheme.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .disabled(!model.targetSelected)
    }

    private func quickStepper(_ title: String, key: WritableKeyPath<TargetDraft, String>, fallback: Double,
                              step: Double, minimum: Double?, id: String) -> some View {
        let automatic = id == "accuracy" && (Double(model.draft[keyPath: key]) ?? 0) <= 0
        let current = automatic ? fallback : (Double(model.draft[keyPath: key]) ?? fallback)
        func adjust(_ delta: Double) {
            let raw = Double(model.draft[keyPath: key]) ?? fallback
            let latest = id == "accuracy" && raw <= 0 ? fallback : raw
            model.setQuickParameter(key, value: max(minimum ?? -Double.greatestFiniteMagnitude, latest + delta))
        }
        return Stepper(onIncrement: { adjust(step) }, onDecrement: { adjust(-step) }) {
            HStack {
                Text(title).font(.subheadline)
                Spacer(minLength: 4)
                Text(automatic ? "自动" : String(format: "%.1f m", current)).font(.system(.subheadline, design: .monospaced))
                    .foregroundStyle(AppTheme.secondary)
            }
        }
        .accessibilityIdentifier("console.quick.\(id)")
    }

    private func quickToggle(_ title: String, key: WritableKeyPath<TargetDraft, Bool>, id: String) -> some View {
        Toggle(title, isOn: Binding(get: { model.draft[keyPath: key] },
                                   set: { model.setQuickFlag(key, value: $0) }))
            .font(.subheadline).toggleStyle(.switch).tint(AppTheme.accent)
            .accessibilityIdentifier("console.quick.\(id)")
    }

    private var pathDetails: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                metric("路径点", "\(model.route.count)")
                metric("总长", model.target.routeLengthMeters.distanceText)
                metric("已走", model.target.pathTravelledMeters.distanceText)
            }
            Text(model.target.pathTimed
                 ? "按 GPX 时间戳回放"
                 : String(format: "设定速度 %.1f km/h%@", model.target.pathSpeedMps * 3.6, model.target.pathLoop ? " · 循环" : ""))
                .font(.caption)
                .foregroundStyle(AppTheme.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption2).foregroundStyle(AppTheme.secondary)
            Text(value)
                .font(.system(.subheadline, design: .monospaced).weight(.medium))
                .foregroundStyle(AppTheme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var hint: some View {
        if !model.targetSelected {
            Text("先在地图上点选位置，或搜索一个地点。")
                .font(.caption)
                .foregroundStyle(AppTheme.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if case .failed = model.locationState {
            Text("连接未完成，轻点左上角状态查看原因。")
                .font(.caption)
                .foregroundStyle(AppTheme.warning)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if model.draft.mode == .path && !typeSize.isAccessibilitySize {
            Text("轻点地图添加路径点，长按删除。")
                .font(.caption2)
                .foregroundStyle(AppTheme.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private extension LocationRunState {
    var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }
}

private struct CollapsedPanelHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
