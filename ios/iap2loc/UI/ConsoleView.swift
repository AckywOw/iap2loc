import SwiftUI
import MapKit
import UniformTypeIdentifiers

/// Map-first console: the map is the page, the status capsule and search float above it, and every
/// action lives in the bottom control panel. No brand banner, no accessory registration controls.
struct ConsoleView: View {
    @EnvironmentObject private var model: AppModel
    @Binding var tab: Int

    @State private var showSearch = false
    @State private var showConnection = false
    @State private var showConfig = false
    @State private var showRoute = false
    @State private var showGPX = false
    @State private var drawing = false
    @State private var mapStyle: ConsoleMapStyle = .standard
    @State private var showMapStyles = false
    @State private var showFavoritePrompt = false
    @State private var favoriteName = ""
    @State private var panelExpanded = false
    // 前端开关独立于后端半径，允许开启状态下将半径调为 0。
    @State private var randomOffsetChoice: Bool?
    @State private var mapViewport: CGRect?
    @State private var mapChromeRegions: [MapChromeRegion: CGRect] = [:]
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            map
                .ignoresSafeArea()

            GeometryReader { geometry in
              Group {
                if verticalSizeClass == .compact {
                    HStack(alignment: .top, spacing: 16) {
                        VStack(spacing: 10) {
                            header
                            Spacer(minLength: 0)
                            HStack { Spacer(minLength: 0); mapButtons(horizontal: geometry.size.height < 650) }
                        }
                        panel(maxHeight: geometry.size.height - 12)
                            .frame(width: min(360, geometry.size.width * 0.47))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                } else {
                    VStack(spacing: typeSize.isAccessibilitySize ? 4 : 10) {
                        header
                        Spacer(minLength: 0)
                        HStack { Spacer(minLength: 0); mapButtons(horizontal: geometry.size.height < 650) }
                        panel(maxHeight: max(220, min(geometry.size.height * 0.62, geometry.size.height - (geometry.size.height < 650 ? 260 : 340))))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                }
              }
              .onAppear { mapViewport = geometry.frame(in: .global) }
              .onChange(of: geometry.frame(in: .global)) { mapViewport = $0 }
            }
        }
        .background(AppTheme.background)
        .onPreferenceChange(MapChromePreference.self) { mapChromeRegions = $0 }
        .onChange(of: model.target.jitterMeters) { radius in
            if radius > 0 { randomOffsetChoice = true }
        }
        .sheet(isPresented: $showSearch) {
            PlaceSearchSheet(model: model)
        }
        .sheet(isPresented: $showConnection) {
            ConnectionSheet(model: model, tab: $tab)
        }
        .sheet(isPresented: $showConfig) {
            TargetConfigSheet(model: model)
        }
        .sheet(isPresented: $showRoute) {
            RouteSheet(model: model)
        }
        .fileImporter(isPresented: $showGPX, allowedContentTypes: [.xml, UTType(filenameExtension: "gpx") ?? .xml]) { result in
            switch result {
            case let .success(url): model.importGPX(url); model.recenterOnTarget()
            case let .failure(error): model.showToast(error.localizedDescription)
            }
        }
        .alert(model.draft.mode == .path ? "收藏当前轨迹" : "收藏当前坐标", isPresented: $showFavoritePrompt) {
            TextField("名称", text: $favoriteName)
            Button("取消", role: .cancel) {}
            Button("保存") {
                model.addFavorite(name: favoriteName)
                favoriteName = ""
            }
        } message: {
            Text(model.draft.mode == .path ? "保存全部 \(model.route.count) 个路径点及回放设置" : displayedTarget.coordinateText)
        }
        .onChange(of: model.draft.mode) { mode in
            drawing = false
            guard mode == .path, !panelExpanded else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.26)) { panelExpanded = true }
        }
    }

    private func panel(maxHeight: CGFloat) -> some View {
        ControlPanel(model: model, expanded: $panelExpanded, maxHeight: maxHeight,
                     offsetEnabled: offsetEnabled,
                     onConfig: { showConfig = true }, onRoute: { showRoute = true },
                     onImportGPX: { showGPX = true },
                     onFavorite: {
                         if model.currentFavorite != nil { model.requestFavoriteRemoval() }
                         else { favoriteName = ""; showFavoritePrompt = true }
                     },
                     onClear: { model.clearTarget() })
            .mapChromeRegion(.panel)
    }

    // MARK: - Map

    private var offsetEnabled: Binding<Bool> {
        Binding(get: { randomOffsetChoice ?? (model.target.jitterMeters > 0) },
                set: { randomOffsetChoice = $0 })
    }

    /// 地图保持原始选点；随机后的 resolved 坐标仅用于发送和生效诊断。
    private var displayedTarget: GeoPoint {
        if model.draft.mode == .path, let first = model.route.first { return first.point }
        return GeoPoint(model.target.latitude, model.target.longitude)
    }

    private var map: some View {
        MapPicker(
            target: model.mapDatum.map(displayedTarget),
            route: model.targetSelected && model.draft.mode == .path ? model.route.map { model.mapDatum.map($0.point) } : [],
            mode: model.draft.mode,
            style: mapStyle,
            drawing: drawing,
            showsTarget: model.targetSelected,
            showsSystemLocation: model.reporter.isAuthorized && model.reportedLocation != nil,
            offsetRadiusMeters: model.draft.mode == .point && offsetEnabled.wrappedValue ? model.target.jitterMeters : nil,
            onMapLocationChange: { model.recordMapLocation($0) },
            cameraCenter: model.mapCameraCenter,
            recenterToken: model.mapRecenterToken,
            allowsSelection: !(showSearch || showConnection || showConfig || showRoute || showGPX || showMapStyles || showFavoritePrompt),
            selectionBounds: mapViewport,
            excludedRegions: Array(mapChromeRegions.values),
            onCloseRoute: { model.closeRoute() },
            onDrawRoute: { model.addDrawnRoute($0) },
            onTap: { coordinate in
                if model.draft.mode == .path {
                    model.addRoutePoint(fromMap: coordinate.latitude, longitude: coordinate.longitude)
                } else {
                    model.setPoint(fromMap: coordinate.latitude, longitude: coordinate.longitude)
                }
            },
            onLongPress: { coordinate in
                guard model.draft.mode == .path, !model.route.isEmpty else { return }
                let tapped = model.mapDatum.wgs(fromMap: coordinate)
                var nearest = 0
                var nearestDistance = Double.greatestFiniteMagnitude
                for (index, vertex) in model.route.enumerated() {
                    let distance = Geo.distance(vertex.point, tapped)
                    if distance < nearestDistance {
                        nearestDistance = distance
                        nearest = index
                    }
                }
                if nearestDistance < 500 {
                    model.removeRoutePoint(at: nearest)
                    model.showToast("已删除第 \(nearest + 1) 个路径点")
                }
            }
        )
    }

    // MARK: - Header

    private var header: some View {
        GlassGroup {
            VStack(spacing: 10) {
                searchBar
                HStack(spacing: 8) {
                    statusCapsule
                    Spacer(minLength: 8)
                    if model.draft.mode == .path {
                        circleButton(drawing ? "checkmark" : "pencil.tip", label: drawing ? "结束手绘" : "手绘路径", identifier: "console.route.draw") {
                            drawing.toggle()
                            if drawing { panelExpanded = false; model.showToast("拖动地图绘制路径，再次点击手绘按钮退出") }
                        }
                        circleButton("arrow.uturn.backward", label: "撤销上一次路径操作", identifier: "console.route.undo") { model.undoRoutePoint() }
                            .accessibilityValue("\(model.routeUndoCount) 步可撤销")

                        circleButton("point.topleft.down.curvedto.point.bottomright.up", label: model.fittingRoute ? "正在贴合路网" : "贴合路网", identifier: "console.route.fit") { model.fitRouteToRoads() }
                            .disabled(model.fittingRoute)
                        circleButton("trash", label: "清除路径", identifier: "console.route.clear") { model.clearRoute() }

                    }
                }
            }
        }
        .mapChromeRegion(.header)
    }

    private var statusCapsule: some View {
        Button {
            showConnection = true
        } label: {
            HStack(spacing: 7) {
                Image(systemName: model.locationStatus.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(statusColor)
                Text(model.locationStatus.title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(AppTheme.text)
                if model.locationState == .preparing || model.locationState == .stopping {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(AppTheme.text)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(AppTheme.secondary)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .frame(minHeight: 44)
            .contentShape(Capsule())
            .liquidGlass(in: Capsule(), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("console.status")
        .accessibilityLabel("定位状态：\(model.locationStatus.title)")
        .buttonHint("查看定位状态、连接与诊断") { model.showToast($0) }
    }

    private var statusColor: Color {
        switch model.locationStatus {
        case .effective: return AppTheme.success
        case .ineffective: return AppTheme.warning
        case .unauthenticated: return AppTheme.error
        case .stopped: return AppTheme.secondary
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Button {
                showSearch = true
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppTheme.secondary)
                    Text(model.targetName ?? "搜索地点或输入经纬度")
                        .font(.subheadline)
                        .foregroundStyle(model.targetName == nil ? AppTheme.secondary : AppTheme.text)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 12)
                .frame(minHeight: 44)
                .contentShape(Capsule())
                .liquidGlass(in: Capsule(), interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("console.search")
            .accessibilityLabel("搜索地点或输入经纬度")
            .buttonHint("搜索地点、输入坐标或选择收藏") { model.showToast($0) }

            if model.targetSelected {
                circleButton("xmark", label: "清除目标位置", identifier: "console.search.clear") {
                    model.clearTarget()
                }
            }
        }
    }

    private func circleButton(_ symbol: String, label: String, identifier: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(AppTheme.text)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
                .liquidGlass(in: Circle(), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
        .buttonHint(label) { model.showToast($0) }
    }

    // MARK: - Map controls

    private func mapButtons(horizontal: Bool) -> some View {
        GlassGroup {
            if horizontal {
                HStack(spacing: 10) { mapStyleButton; targetButton; deviceButton }
            } else {
                VStack(spacing: 10) { mapStyleButton; targetButton; deviceButton }
            }
        }
        .mapChromeRegion(.mapControls)
    }

    private var mapStyleButton: some View {
        circleButton("map", label: "地图样式：\(mapStyle.title)", identifier: "console.mapStyle") { showMapStyles = true }
            .background(MapStylePopover(isPresented: $showMapStyles, selection: mapStyle) { style in
                mapStyle = style
                model.showToast("已切换为\(style.title)地图")
            }.allowsHitTesting(false))
    }

    private var targetButton: some View {
        circleButton("scope", label: "回到目标位置", identifier: "console.recenter") { model.recenterOnTarget() }
    }

    private var deviceButton: some View {
        Image(systemName: "location.fill")
            .font(.system(size: 16, weight: .semibold)).foregroundStyle(AppTheme.accent)
            .frame(width: 44, height: 44).contentShape(Circle())
            .liquidGlass(in: Circle(), interactive: true)
            .gesture(LongPressGesture(minimumDuration: 0.55).onEnded { _ in
                model.showToast("轻点回中，双击使用当前位置")
            }.exclusively(before: TapGesture(count: 2).onEnded { model.useDeviceLocation() }
                .exclusively(before: TapGesture().onEnded { model.recenterOnDeviceLocation() })))
            .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
            .accessibilityLabel("回到系统定位").accessibilityHint("轻点回中，双击使用当前位置")
            .accessibilityAction { model.recenterOnDeviceLocation() }
            .accessibilityAction(named: Text("使用当前位置")) { model.useDeviceLocation() }
            .accessibilityIdentifier("console.device")
    }
}

private enum MapChromeRegion: Hashable { case header, panel, mapControls }

private struct MapChromePreference: PreferenceKey {
    static let defaultValue: [MapChromeRegion: CGRect] = [:]
    static func reduce(value: inout [MapChromeRegion: CGRect], nextValue: () -> [MapChromeRegion: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

private extension View {
    func mapChromeRegion(_ region: MapChromeRegion) -> some View {
        background(GeometryReader { geometry in
            Color.clear.preference(key: MapChromePreference.self, value: [region: geometry.frame(in: .global)])
                .allowsHitTesting(false)
        })
    }
}

extension GeoPoint {
    var coordinateText: String { String(format: "%.6f, %.6f", latitude, longitude) }
}
