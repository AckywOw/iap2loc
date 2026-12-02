import SwiftUI

/// The floating control card: target summary, the one start/stop action, and the mode-specific
/// details behind a drag/tap expand. It is the second visual anchor of the console after the map.
struct ControlPanel: View {
    @ObservedObject var model: AppModel
    @Binding var expanded: Bool
    var maxHeight: CGFloat
    @Binding var offsetEnabled: Bool
    var onConfig: () -> Void
    var onRoute: () -> Void
    var onImportGPX: () -> Void
    var onFavorite: () -> Void
    var onClear: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @State private var collapsedHeight: CGFloat = 200
    @State private var dragStartHeight: CGFloat?
    @State private var dragOffset: CGFloat = 0
    @State private var previousRadius = 50.0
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
            VStack(spacing: 12) {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 12) {
                        targetRow
                        if showsDetails { details }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 28)
                    .padding(.bottom, 16)
                }
                .accessibilityIdentifier("console.panel.details")
                VStack(spacing: 8) {
                    primaryAction
                    modePicker
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            .frame(height: dragStartHeight != nil ? interactiveHeight : upperHeight)
        } else {
            VStack(spacing: 12) {
                VStack(spacing: 8) { summary }
                    .background(GeometryReader { geometry in
                        Color.clear.preference(key: CollapsedPanelHeight.self, value: geometry.size.height + 40)
                    })
                if showsDetails {
                    ScrollView(showsIndicators: false) {
                        details.padding(.horizontal, 8).padding(.bottom, 24)
                    }
                    .padding(.horizontal, -8)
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
            modePicker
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
                    Image(systemName: model.currentFavorite == nil ? "heart" : "heart.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(model.currentFavorite == nil ? AppTheme.secondary : AppTheme.error)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.currentFavorite == nil ? (model.draft.mode == .path ? "收藏整条轨迹" : "收藏当前坐标") : "已收藏，再点一次取消收藏")
                .accessibilityValue(model.currentFavorite == nil ? "未收藏" : "已收藏")
                .accessibilityIdentifier("console.favorite")
                .buttonHint(model.currentFavorite == nil ? (model.draft.mode == .path ? "收藏整条轨迹" : "收藏当前坐标") : "再点一次取消收藏") { model.showToast($0) }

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
                .buttonHint("清除当前目标") { model.showToast($0) }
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
            ? (model.route.first?.point ?? GeoPoint(model.target.latitude, model.target.longitude))
            : GeoPoint(model.target.latitude, model.target.longitude)
        return String(format: "%.5f, %.5f", point.latitude, point.longitude)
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
            if model.draft.mode == .path {
                HStack(spacing: 10) {
                    Button { model.togglePathMovement() } label: {
                        Label(model.pathMovementPaused ? "继续移动" : "暂停移动",
                              systemImage: model.pathMovementPaused ? "play.fill" : "pause.fill")
                            .font(.headline).foregroundStyle(AppTheme.onAccent)
                            .frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .locationActionStyle()
                    .accessibilityIdentifier("console.path.pause")
                    .buttonHint("仅暂停路径前进，定位连接保持运行") { model.showToast($0) }
                    stopButton
                }
            } else { stopButton }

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
            .disabled(!model.targetSelected || (model.draft.mode == .path && model.route.count < 2))
            .accessibilityIdentifier("console.start")
            .buttonHint("启动定位，路径在系统采信后开始前进") { model.showToast($0) }
        }
    }

    private var stopButton: some View {
        Button { model.stopLocation() } label: {
            Label("停止定位", systemImage: "stop.fill")
                .font(.headline).foregroundStyle(AppTheme.onAccent)
                .frame(maxWidth: .infinity, minHeight: 32)
        }
        .locationActionStyle(destructive: true)
        .accessibilityIdentifier("console.stop")
        .buttonHint("停止定位并结束配件会话") { model.showToast($0) }
    }

    // MARK: - Expanded details

    private var details: some View {
        VStack(spacing: 12) {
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
                .buttonHint("编辑完整定位参数") { model.showToast($0) }

                if model.draft.mode == .path {
                    Button(action: onImportGPX) { Label("导入 GPX", systemImage: "square.and.arrow.down") }
                        .buttonStyle(QuietActionStyle())
                        .accessibilityIdentifier("console.gpx")
                        .buttonHint("导入 GPX 路径文件") { model.showToast($0) }
                    Button(action: onRoute) {
                        Label("编辑路径", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                    }
                    .buttonStyle(QuietActionStyle())
                    .accessibilityIdentifier("console.route")
                    .buttonHint("查看和编辑路径点") { model.showToast($0) }
                }
            }
            if typeSize.isAccessibilitySize && model.targetSelected {
                Button(action: onFavorite) { Label(model.currentFavorite == nil ? (model.draft.mode == .path ? "收藏整条轨迹" : "收藏当前坐标") : "已收藏", systemImage: model.currentFavorite == nil ? "heart" : "heart.fill") }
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
        LocationQuickControls(model: model, previousRadius: $previousRadius, offsetEnabled: $offsetEnabled)
    }

    private var pathDetails: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                metric("路径点", "\(model.route.count)")
                metric("总长", model.target.routeLengthMeters.distanceText)
                metric("已走", model.target.pathTravelledMeters.distanceText)
            }
            PathQuickControls(model: model, previousRadius: $previousRadius, offsetEnabled: $offsetEnabled)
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
            Text("轻点添加路径点，点击起点闭合；长按删除。")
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
