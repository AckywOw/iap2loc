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
    @State private var mapStyle: ConsoleMapStyle = .standard
    @State private var showFavoritePrompt = false
    @State private var favoriteName = ""
    @State private var panelExpanded = false
    // 前端开关独立于后端半径，允许开启状态下将半径调为 0。
    @State private var randomOffsetChoice: Bool?
    @State private var mapViewport: CGRect?
    @State private var mapChromeRegions: [CGRect] = []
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
                            HStack(alignment: .bottom) { mapLegend; Spacer(minLength: 8); mapButtons }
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
                        HStack(alignment: .bottom) { mapLegend; Spacer(minLength: 8); mapButtons }
                        panel(maxHeight: max(220, min(geometry.size.height * 0.62, geometry.size.height - 280)))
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
        .alert("收藏当前坐标", isPresented: $showFavoritePrompt) {
            TextField("名称", text: $favoriteName)
            Button("取消", role: .cancel) {}
            Button("保存") {
                model.addFavorite(name: favoriteName)
                favoriteName = ""
            }
        } message: {
            Text(displayedTarget.coordinateText)
        }
        .onChange(of: model.target.mode) { mode in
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
            .mapChromeRegion()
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
            showsTarget: model.targetSelected,
            showsSystemLocation: model.reporter.isAuthorized && model.reportedLocation != nil,
            offsetRadiusMeters: model.draft.mode == .point && offsetEnabled.wrappedValue ? model.target.jitterMeters : nil,
            onMapLocationChange: { model.recordMapLocation($0) },
            cameraCenter: model.mapCameraCenter,
            recenterToken: model.mapRecenterToken,
            allowsSelection: !(showSearch || showConnection || showConfig || showRoute || showGPX || showFavoritePrompt),
            selectionBounds: mapViewport,
            excludedRegions: mapChromeRegions,
            onCloseRoute: { model.closeRoute() },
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
                        circleButton("arrow.uturn.backward", label: "撤销上一个路径点", identifier: "console.route.undo") { model.undoRoutePoint() }
                            .disabled(model.route.isEmpty || model.fittingRoute)
                        circleButton("point.topleft.down.curvedto.point.bottomright.up", label: model.fittingRoute ? "正在贴合路网" : "贴合路网", identifier: "console.route.fit") { model.fitRouteToRoads() }
                            .disabled(model.route.count < 2 || model.fittingRoute)
                        circleButton("trash", label: "清除路径", identifier: "console.route.clear") { model.clearRoute() }
                            .disabled(model.route.isEmpty)
                    }
                }
            }
        }
        .mapChromeRegion()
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
        .accessibilityHint("查看配件连接与诊断")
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
    }

    // MARK: - Map controls

    private var mapLegend: some View {
        HStack(spacing: 12) {
            Label(offsetEnabled.wrappedValue && model.draft.mode == .point ? "偏移范围" : "目标",
                  systemImage: offsetEnabled.wrappedValue && model.draft.mode == .point ? "circle.dashed" : "scope")
                .foregroundStyle(AppTheme.accent)
            Label("系统定位", systemImage: "circle.inset.filled").foregroundStyle(Color.blue)
        }
        .font(.caption2.weight(.medium))
        .lineLimit(1)
        .padding(.horizontal, 10).padding(.vertical, 7)
        .liquidGlass(in: Capsule())
        .mapChromeRegion()
    }

    private var mapButtons: some View {
        GlassGroup {
          VStack(alignment: .trailing, spacing: 10) {
            HStack(spacing: 10) {
            Menu {
                ForEach(ConsoleMapStyle.allCases) { style in
                    Button { mapStyle = style } label: {
                        if mapStyle == style { Label(style.title, systemImage: "checkmark") }
                        else { Text(style.title) }
                    }
                }
            } label: {
                Image(systemName: "map").font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppTheme.text).frame(width: 44, height: 44)
                    .liquidGlass(in: Circle(), interactive: true)
            }
            .accessibilityLabel("地图样式").accessibilityIdentifier("console.mapStyle")
            Button {
                model.recenterOnTarget()
            } label: {
                Image(systemName: "scope")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppTheme.text)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
                    .liquidGlass(in: Circle(), interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("回到目标位置")
            .accessibilityIdentifier("console.recenter")
            }

            Image(systemName: "location.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AppTheme.accent)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
                .liquidGlass(in: Circle(), interactive: true)
                .gesture(TapGesture(count: 2).onEnded { model.useDeviceLocation() }
                    .exclusively(before: TapGesture().onEnded { model.recenterOnDeviceLocation() }))
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("回到系统定位")
                .accessibilityHint("轻点回中，双击使用当前位置")
                .accessibilityAction { model.recenterOnDeviceLocation() }
                .accessibilityAction(named: Text("使用当前位置")) { model.useDeviceLocation() }
                .accessibilityIdentifier("console.device")
          }
        }
        .mapChromeRegion()
    }
}

private struct MapChromePreference: PreferenceKey {
    static let defaultValue: [CGRect] = []
    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) {
        value.append(contentsOf: nextValue())
    }
}

private extension View {
    func mapChromeRegion() -> some View {
        background(GeometryReader { geometry in
            Color.clear.preference(key: MapChromePreference.self, value: [geometry.frame(in: .global)])
                .allowsHitTesting(false)
        })
    }
}

extension GeoPoint {
    var coordinateText: String { String(format: "%.6f, %.6f", latitude, longitude) }
}
