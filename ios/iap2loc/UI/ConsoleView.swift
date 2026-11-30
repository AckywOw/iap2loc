import SwiftUI
import MapKit
import UniformTypeIdentifiers

struct ConsoleView: View {
    @EnvironmentObject private var model: AppModel

    @State private var recenterToken = 0
    @State private var showGPX = false
    @State private var showFavoriteAlert = false
    @State private var favoriteName = ""
    @State private var showHelp = false
    @State private var showOnboarding = false
    @State private var showLocations = false
    @State private var showAdvanced = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 0) {
                        map.frame(height: max(280, min(geometry.size.height * 0.48, 460)))
                        VStack(alignment: .leading, spacing: 0) {
                            if typeSize.isAccessibilitySize {
                                HintText(mapInstruction).padding(.top, 16)
                            }
                            statusRow
                                .padding(.vertical, 16)
                            sessionsSection
                            modeSection
                            if model.draft.mode == .point {
                                pointSection
                            } else {
                                pathSection
                            }
                            DisclosureGroup(isExpanded: $showAdvanced) {
                                nmeaSection
                                timingSection
                            } label: {
                                Label("定位参数与上报", systemImage: "slider.horizontal.3")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppTheme.text)
                                    .padding(.vertical, 18)
                            }
                            .accessibilityIdentifier("console.advanced")
                            HintText("手动输入的参数需应用后生效；地图、搜索与收藏选点即时生效。")
                                .padding(.bottom, 24)
                        }
                        .padding(.horizontal, AppTheme.inset)
                        .frame(maxWidth: 760)
                        .frame(maxWidth: .infinity)
                    }
                }
                .scrollDismissesKeyboard(.interactively)
                .accessibilityIdentifier("console.scroll")
            }
            .background(AppTheme.background)
            .safeAreaInset(edge: .bottom, spacing: 0) { actionDock }
            .navigationTitle("iap2loc")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showLocations = true
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .accessibilityLabel("搜索地点与收藏")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("新手引导") { showOnboarding = true }
                        Button("使用说明") { showHelp = true }
                        Divider()
                        Button("停止全部会话", role: .destructive) { model.stopAll() }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("控制台操作")
                }
            }
            .sheet(isPresented: $showLocations) {
                NavigationStack {
                    ScrollView {
                        VStack(spacing: 0) {
                            searchSection
                            favoritesSection
                        }
                        .padding(.horizontal, AppTheme.inset)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .background(AppTheme.background)
                    .navigationTitle("地点与收藏")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("完成") { showLocations = false }
                        }
                    }
                }
            }
            .sheet(isPresented: $showHelp) { HelpView() }
            .sheet(isPresented: $showOnboarding) {
                OnboardingView(onFinish: {
                    model.settings.onboardingDone = true
                    showOnboarding = false
                })
            }
            .fileImporter(isPresented: $showGPX,
                          allowedContentTypes: [.xml, UTType(filenameExtension: "gpx") ?? .xml],
                          allowsMultipleSelection: false) { result in
                switch result {
                case let .success(urls):
                    if let url = urls.first {
                        model.importGPX(url)
                        recenterToken += 1
                    }
                case let .failure(error):
                    model.showToast("导入失败：\(error.localizedDescription)")
                }
            }
            .alert("收藏当前坐标", isPresented: $showFavoriteAlert) {
                TextField("名称", text: $favoriteName)
                Button("取消", role: .cancel) {}
                Button("保存") {
                    model.addFavorite(name: favoriteName)
                    favoriteName = ""
                }
            } message: {
                Text("\(model.draft.latitude), \(model.draft.longitude)")
            }
        }
    }

    // MARK: - Map

    /// A route marker denotes its actual first vertex, including routes imported away from the point target.
    private var displayedTarget: GeoPoint {
        if model.draft.mode == .path, let first = model.route.first { return first.point }
        return model.targetPoint
    }

    private var map: some View {
        MapPicker(
            target: MapDatum.map(displayedTarget),
            route: model.route.map { MapDatum.map($0.point) },
            mode: model.draft.mode,
            recenterToken: recenterToken,
            onTap: { coordinate in
                if model.draft.mode == .path {
                    model.addRoutePoint(fromMap: coordinate.latitude, longitude: coordinate.longitude)
                } else {
                    model.setPoint(fromMap: coordinate.latitude, longitude: coordinate.longitude)
                }
            },
            onLongPress: { coordinate in
                guard model.draft.mode == .path, !model.route.isEmpty else { return }
                let tapped = MapDatum.wgs(fromMap: coordinate)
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
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("console.map")
        .overlay(alignment: .topLeading) {
            Button { showLocations = true } label: {
                Group {
                    if typeSize.isAccessibilitySize {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 18, weight: .semibold))
                            .frame(width: 44, height: 44)
                    } else {
                        Label("搜索地点 / 收藏", systemImage: "magnifyingglass")
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                    }
                }
                .foregroundStyle(AppTheme.text)
                .background(.ultraThinMaterial, in: Capsule())
            }
            .accessibilityLabel("搜索地点与收藏")
            .padding(16)
        }
        .overlay(alignment: .bottom) {
            LinearGradient(colors: [.clear, AppTheme.background.opacity(0.8), AppTheme.background],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 120)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .bottomLeading) {
            if !typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    Label(model.draft.mode == .path ? "路径目标" : "目标位置", systemImage: "scope")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.cyan)
                    Text(mapInstruction)
                        .font(.caption)
                        .foregroundStyle(AppTheme.text)
                }
                .padding(.leading, AppTheme.inset)
                .padding(.trailing, 70)
                .padding(.bottom, 12)
                .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            Button { recenterToken += 1 } label: {
                Image(systemName: "location.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(AppTheme.cyan)
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("回到目标")
            .padding(16)
        }
    }

    private var mapInstruction: String {
        model.draft.mode == .path ? "轻点添加路径点 · 长按删除" : "轻点地图，设置目标位置"
    }

    private var statusRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            let headerLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                                                          : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
            headerLayout {
                HStack(alignment: .top, spacing: 8) {
                    StatusDot(ok: model.reporter.producedByAccessory == true).padding(.top, 4)
                    Text(model.verificationText)
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Text("WGS-84")
                    .font(.caption2.monospaced().weight(.semibold))
                    .foregroundStyle(AppTheme.cyan)
            }
            let metricLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
                                                          : AnyLayout(HStackLayout(alignment: .top, spacing: 24))
            metricLayout {
                coordinateSummary
                altitudeSummary
            }
            if let distance = model.distanceToDevice {
                Text("系统定位距目标 \(distance.distanceText)")
                    .font(.caption.monospacedDigit()).foregroundStyle(AppTheme.secondary)
            }
        }
    }

    private var coordinateSummary: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.draft.mode == .path ? "路径起点" : "已应用坐标")
                .font(.caption).foregroundStyle(AppTheme.secondary)
            Text(String(format: "%.6f", displayedTarget.latitude))
            Text(String(format: "%.6f", displayedTarget.longitude))
        }
        .font(.system(.subheadline, design: .monospaced).weight(.medium))
        .foregroundStyle(AppTheme.text)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var altitudeSummary: some View {
        VStack(alignment: .leading, spacing: 12) {
            MetricView(title: "设定海拔", value: String(format: "%.1f m", model.target.resolvedAltitude ?? 0))
            Text(speedSummary)
                .font(.caption.monospacedDigit())
                .foregroundStyle(AppTheme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var speedSummary: String {
        if model.target.mode == .path {
            return model.target.pathTimed ? "速度 · GPX 时间戳" : String(format: "设定速度 %.1f km/h", model.target.pathSpeedMps * 3.6)
        }
        return String(format: "设定速度 %.1f m/s", model.target.speed ?? 0)
    }

    private var actionDock: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            sessionAction
            applyAction
        }
        .padding(.horizontal, AppTheme.inset)
        .padding(.vertical, 10)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .background(AppTheme.background)
        .overlay(alignment: .top) { Rectangle().fill(AppTheme.separator).frame(height: 1) }
    }

    @ViewBuilder private var sessionAction: some View {
        if model.sessions.isEmpty {
            Button { model.startSession() } label: {
                Label(typeSize.isAccessibilitySize ? "启动配件" : "启动虚拟配件", systemImage: "power")
            }
            .buttonStyle(PrimaryActionStyle())
            .disabled(!model.endpointAvailable)
            .accessibilityIdentifier("console.start")
        } else {
            Button(role: .destructive) { model.stopAll() } label: {
                Label(typeSize.isAccessibilitySize ? "停止配件" : "停止虚拟配件", systemImage: "stop.fill")
                    .frame(maxWidth: .infinity)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(SecondaryActionStyle(destructive: true))
            .accessibilityIdentifier("console.stop")
        }
    }

    private var applyAction: some View {
        Button { model.applyDraft() } label: {
            Label("应用修改", systemImage: "checkmark")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(SecondaryActionStyle())
        .accessibilityIdentifier("console.apply")
    }

    // MARK: - Sessions

    private var sessionsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            let headerLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                                          : AnyLayout(HStackLayout())
            headerLayout {
                Label("虚拟配件", systemImage: "cable.connector.horizontal")
                    .font(.subheadline.weight(.semibold))
                if !typeSize.isAccessibilitySize { Spacer() }
                if model.sessions.isEmpty {
                    StatusPill(text: "未启动", color: AppTheme.secondary)
                }
            }
            if model.sessions.isEmpty {
                HintText("准备好目标位置后，启动配件连接到这台 iPhone。")
            }

            ForEach(model.sessions) { session in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(session.label).font(.headline)
                            StageBadge(stage: session.stage)
                        }
                        Spacer(minLength: 8)
                        Button {
                            model.stopSession(session.id)
                        } label: {
                            Image(systemName: "stop.circle")
                                .foregroundStyle(AppTheme.error)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("停止 \(session.label)")
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text("链路 \(session.link)")
                        Text("已发送 \(session.sent)")
                        if session.hasIdentity {
                            Text(session.authenticated ? "已认证" : "待认证")
                        } else {
                            Text("未配置 MFi 身份").foregroundStyle(AppTheme.warning)
                        }
                    }
                    .font(.caption.monospaced())
                    .foregroundStyle(AppTheme.secondary)

                    if let error = session.error {
                        Text(error).font(.caption2).foregroundStyle(.red)
                    }
                    if session.authenticationFailed {
                        Text("iPhone 拒绝了证书或签名").font(.caption2).foregroundStyle(.red)
                    }
                    if session.identification == .rejected {
                        Text("识别被拒绝，查看日志里的 0x1D03 参数").font(.caption2).foregroundStyle(.orange)
                    }
                }
                .padding(.vertical, 4)
            }
            if !model.sessions.isEmpty {
                Button { model.startSession() } label: {
                    Label("重新启动配件", systemImage: "arrow.clockwise")
                }
                .font(.caption.weight(.medium))
                .frame(minHeight: 44)
                .disabled(!model.endpointAvailable)
            }

            if !model.endpointAvailable {
                Label("当前系统无法使用虚拟配件端点", systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(AppTheme.warning)
                DisclosureGroup("查看不可用原因") {
                    Text(VirtualAccessory.loadError ?? "CoreAccessories 不可用")
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(AppTheme.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.caption)
            }
        }
        .padding(16)
        .appSurface()
        .padding(.bottom, 24)
    }

    // MARK: - Mode

    private var modeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if typeSize.isAccessibilitySize {
                VStack(spacing: 8) {
                    modeButton(.point, title: "单点定位", symbol: "mappin.and.ellipse")
                    modeButton(.path, title: "路径回放", symbol: "point.topleft.down.curvedto.point.bottomright.up")
                }
            } else {
                Picker("模式", selection: Binding(
                    get: { model.draft.mode },
                    set: { model.setMode($0) }
                )) {
                    Text("单点定位").tag(TargetMode.point)
                    Text("路径回放").tag(TargetMode.path)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("console.mode")
            }

            HintText(model.draft.mode == .path
                     ? "沿折线移动；带 GPX 时间戳的路径按录制节奏回放。"
                     : "目标固定在一个坐标上，可开启随机偏移让它看起来更像真实 GPS。")
        }
    }

    private func modeButton(_ mode: TargetMode, title: String, symbol: String) -> some View {
        Button { model.setMode(mode) } label: {
            HStack {
                Label(title, systemImage: symbol)
                Spacer(minLength: 8)
                if model.draft.mode == mode { Image(systemName: "checkmark.circle.fill") }
            }
            .padding(12)
            .background(model.draft.mode == mode ? AppTheme.cyan.opacity(0.12) : AppTheme.surface,
                        in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .foregroundStyle(model.draft.mode == mode ? AppTheme.cyan : AppTheme.secondary)
        .accessibilityAddTraits(model.draft.mode == mode ? [.isSelected] : [])
    }

    // MARK: - Point

    private var pointSection: some View {
        SectionCard(title: "坐标") {
            NumberField(title: "纬度", placeholder: "31.2304", text: $model.draft.latitude)
            NumberField(title: "经度", placeholder: "121.4737", text: $model.draft.longitude)
            NumberField(title: "高度 m", placeholder: "留空 = 0", text: $model.draft.altitude)
            NumberField(title: "精度 m", placeholder: "留空 = 按 HDOP", text: $model.draft.accuracy)

            HStack {
                Button("收藏当前") {
                    favoriteName = ""
                    showFavoriteAlert = true
                }
                .buttonStyle(SecondaryActionStyle())

                Spacer()

                Text("WGS-84 手动输入")
                    .font(.caption2.monospaced()).foregroundStyle(AppTheme.secondary)
            }
        }
    }

    // MARK: - Path

    private var pathSection: some View {
        SectionCard(title: "路径") {
            let statsLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                                         : AnyLayout(HStackLayout())
            statsLayout {
                Text("\(model.route.count) 个点")
                if !typeSize.isAccessibilitySize { Spacer() }
                Text(model.target.routeLengthMeters.distanceText)
                if !typeSize.isAccessibilitySize { Spacer() }
                Text("已走 \(model.target.pathTravelledMeters.distanceText)")
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)

            if model.target.pathTimed {
                ValueRow(label: "GPX 时长", value: Self.hms(model.target.pathDurationSeconds))
            }

            if !model.target.pathTimed {
                NumberField(title: "速度 km/h", placeholder: "5", text: $model.draft.pathSpeedKmh)
            }
            Toggle("循环", isOn: $model.draft.pathLoop)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { routeActions }
                VStack(alignment: .leading, spacing: 8) { routeActions }
            }

            if model.route.count > 1 {
                Divider()
                Text("路径点").font(.caption).foregroundStyle(AppTheme.secondary)
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(Array(model.route.indices.prefix(80)), id: \.self) { index in
                            let vertex = model.route[index]
                            HStack(alignment: .top) {
                                Text(String(format: "%02d", index + 1))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(AppTheme.cyan)
                                Text(String(format: "%.5f, %.5f", vertex.point.latitude, vertex.point.longitude))
                                    .font(.caption.monospacedDigit())
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                                if vertex.timeSeconds != nil {
                                    Image(systemName: "clock").font(.caption2).foregroundStyle(.secondary)
                                }
                                Button { model.removeRoutePoint(at: index) } label: {
                                    Image(systemName: "minus.circle").frame(width: 44, height: 44)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("删除第 \(index + 1) 个路径点")
                            }
                        }
                    }
                }
                .frame(maxHeight: 220)
            }
        }
    }

    @ViewBuilder private var routeActions: some View {
        Button { showGPX = true } label: {
            Label("导入 GPX", systemImage: "doc.badge.plus")
        }
        .buttonStyle(SecondaryActionStyle())

        Button("撤销") { model.undoRoutePoint() }
            .buttonStyle(SecondaryActionStyle())
            .disabled(model.route.isEmpty)

        Button("清空", role: .destructive) { model.clearRoute() }
            .buttonStyle(SecondaryActionStyle(destructive: true))
            .disabled(model.route.isEmpty)
    }

    // MARK: - Search

    private var searchSection: some View {
        SectionCard(title: "地点搜索") {
            HStack {
                TextField("搜索地点或地址", text: $model.placeQuery)
                    .padding(12)
                    .background(AppTheme.elevated, in: RoundedRectangle(cornerRadius: 12))
                    .submitLabel(.search)
                    .onSubmit { model.searchPlaces() }
                Button {
                    model.searchPlaces()
                } label: {
                    if model.searching {
                        ProgressView()
                    } else {
                        Image(systemName: "magnifyingglass")
                    }
                }
                .buttonStyle(SecondaryActionStyle())
                .disabled(model.searching)
                .accessibilityLabel("搜索")
            }

            if let error = model.searchError {
                Text(error).font(.caption).foregroundStyle(.red)
            }

            ForEach(model.places) { place in
                Button {
                    model.usePlace(place)
                    showLocations = false
                    recenterToken += 1
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(place.name).font(.subheadline)
                        if !place.address.isEmpty {
                            Text(place.address).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                Divider()
            }
        }
    }

    // MARK: - Favorites

    private var favoritesSection: some View {
        SectionCard(title: "收藏") {
            if model.favorites.isEmpty {
                HintText("点「收藏当前」保存坐标。")
            }
            ForEach(model.favorites) { favorite in
                HStack {
                    Button {
                        model.useFavorite(favorite)
                        showLocations = false
                        recenterToken += 1
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(favorite.name).font(.subheadline)
                            Text(String(format: "%.5f, %.5f", favorite.latitude, favorite.longitude))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)

                    Button {
                        model.removeFavorite(favorite.id)
                    } label: {
                        Image(systemName: "trash").font(.caption).frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("删除收藏 \(favorite.name)")
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: - NMEA

    private var nmeaSection: some View {
        SectionCard(title: "NMEA 与随机化") {
            HStack {
                Text("定位质量")
                Spacer()
                Picker("定位质量", selection: $model.draft.quality) {
                    ForEach(0..<9, id: \.self) { quality in
                        Text("\(quality)").tag(quality)
                    }
                }
                .pickerStyle(.menu)
            }
            NumberField(title: "卫星数", placeholder: "8", text: Binding(
                get: { String(model.draft.satellites) },
                set: { model.draft.satellites = min(99, max(0, Int($0) ?? 0)) }
            ), keyboard: .numberPad)
            NumberField(title: "速度 m/s", placeholder: "留空 = 0", text: $model.draft.speed)
            NumberField(title: "航向 °", placeholder: "留空 = 不填", text: $model.draft.bearing)

            Divider()

            NumberField(title: "随机偏移 m", placeholder: "0", text: $model.draft.jitter)
            HintText("每次应用时在半径内掷一次偏移，之后保持不变。填 0 关闭。")

            Toggle("随机精度", isOn: $model.draft.jitterAccuracy)
            if model.draft.jitterAccuracy {
                NumberField(title: "精度最小", placeholder: "3", text: $model.draft.accuracyMin)
                NumberField(title: "精度最大", placeholder: "12", text: $model.draft.accuracyMax)
            }

            Toggle("随机高度", isOn: $model.draft.jitterAltitude)
            if model.draft.jitterAltitude {
                NumberField(title: "高度最小", placeholder: "5", text: $model.draft.altitudeMin)
                NumberField(title: "高度最大", placeholder: "20", text: $model.draft.altitudeMax)
            }
        }
    }

    // MARK: - Timing

    private var timingSection: some View {
        SectionCard(title: "上报周期") {
            NumberField(title: "周期 ms", placeholder: "250", text: Binding(
                get: { String(model.draft.rate) },
                set: { model.draft.rate = max(10, Int($0) ?? 250) }
            ), keyboard: .numberPad)
            HintText("设备在 0xFFFA 里指定的订阅周期优先于这里的值；这里只做下限保护。")
        }
    }

    private static func hms(_ seconds: Double) -> String {
        let total = Int(seconds)
        return String(format: "%02d:%02d:%02d", total / 3600, total % 3600 / 60, total % 60)
    }
}
