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

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                ScrollView {
                    VStack(spacing: 12) {
                        map
                        statusRow
                        sessionsSection
                        modeSection
                        if model.draft.mode == .point {
                            pointSection
                        } else {
                            pathSection
                        }
                        searchSection
                        favoritesSection
                        nmeaSection
                        timingSection
                        applySection
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }

                if let toast = model.toast {
                    ToastBanner(text: toast)
                }
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("iap2loc")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        recenterToken += 1
                    } label: {
                        Image(systemName: "location")
                    }
                    .accessibilityLabel("回到目标")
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
                    if let url = urls.first { model.importGPX(url) }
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

    private var map: some View {
        MapPicker(
            target: CLLocationCoordinate2D(latitude: model.target.latitude, longitude: model.target.longitude),
            route: model.route.map {
                CLLocationCoordinate2D(latitude: $0.point.latitude, longitude: $0.point.longitude)
            },
            mode: model.draft.mode,
            recenterToken: recenterToken,
            onTap: { coordinate in
                if model.draft.mode == .path {
                    model.addRoutePoint(latitude: coordinate.latitude, longitude: coordinate.longitude)
                } else {
                    model.setPoint(latitude: coordinate.latitude, longitude: coordinate.longitude)
                }
            },
            onLongPress: { coordinate in
                guard model.draft.mode == .path, !model.route.isEmpty else { return }
                let tapped = GeoPoint(coordinate.latitude, coordinate.longitude)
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
        .frame(height: 250)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(alignment: .topLeading) {
            Text(model.draft.mode == .path ? "点击添加路径点，长按删除" : "点击地图选点")
                .font(.caption2)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(8)
        }
    }

    private var statusRow: some View {
        HStack(spacing: 10) {
            StatusDot(ok: model.reporter.producedByAccessory == true)
            Text(model.verificationText)
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            if let location = model.reporter.lastLocation {
                Text(Geo.distance(model.targetPoint,
                                  GeoPoint(location.coordinate.latitude, location.coordinate.longitude)).distanceText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Text(model.settings.datum == "gcj" ? "GCJ-02" : "WGS-84")
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color.secondary.opacity(0.14), in: Capsule())
        }
        .padding(.horizontal, 4)
    }

    // MARK: - Sessions

    private var sessionsSection: some View {
        SectionCard(title: "虚拟配件") {
            if model.sessions.isEmpty {
                HintText("还没有虚拟配件端点。点下面的按钮注册一个，iPhone 会把它当作外接 GPS 配件。")
            }

            ForEach(model.sessions) { session in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(session.label).font(.subheadline.weight(.medium))
                        StageBadge(stage: session.stage)
                        Spacer()
                        Button {
                            model.stopSession(session.id)
                        } label: {
                            Image(systemName: "xmark.circle")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 12) {
                        Text("链路 \(session.link)")
                        Text("已发送 \(session.sent)")
                        if session.hasIdentity {
                            Text(session.authenticated ? "已认证" : "待认证")
                        } else {
                            Text("无身份").foregroundStyle(.orange)
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)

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
                Divider()
            }

            HStack(spacing: 10) {
                Button {
                    model.startSession()
                } label: {
                    Label("启动虚拟配件", systemImage: "plus.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.endpointAvailable)

                Button("停止全部") { model.stopAll() }
                    .buttonStyle(.bordered)
                    .disabled(model.sessions.isEmpty)
            }

            if !model.endpointAvailable {
                HintText("当前系统无法使用虚拟配件端点：\(VirtualAccessory.loadError ?? "CoreAccessories 不可用")")
            }
        }
    }

    // MARK: - Mode

    private var modeSection: some View {
        SectionCard(title: "模式") {
            Picker("模式", selection: Binding(
                get: { model.draft.mode },
                set: { model.setMode($0) }
            )) {
                Text("单点").tag(TargetMode.point)
                Text("路径").tag(TargetMode.path)
            }
            .pickerStyle(.segmented)

            HintText(model.draft.mode == .path
                     ? "沿折线移动；带 GPX 时间戳的路径按录制节奏回放。"
                     : "目标固定在一个坐标上，可开启随机偏移让它看起来更像真实 GPS。")
        }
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
                .buttonStyle(.bordered)

                Spacer()

                Text(String(format: "%.6f, %.6f", model.target.resolvedLatitude, model.target.resolvedLongitude))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Path

    private var pathSection: some View {
        SectionCard(title: "路径") {
            HStack {
                Text("\(model.route.count) 个点")
                Spacer()
                Text(model.target.routeLengthMeters.distanceText)
                Spacer()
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

            HStack(spacing: 8) {
                Button {
                    showGPX = true
                } label: {
                    Label("导入 GPX", systemImage: "doc.badge.plus")
                }
                .buttonStyle(.bordered)

                Button("撤销") { model.undoRoutePoint() }
                    .buttonStyle(.bordered)
                    .disabled(model.route.isEmpty)

                Button("清空", role: .destructive) { model.clearRoute() }
                    .buttonStyle(.bordered)
                    .disabled(model.route.isEmpty)
            }

            if model.route.count > 1 {
                Divider()
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(Array(model.route.indices.prefix(80)), id: \.self) { index in
                            let vertex = model.route[index]
                            HStack {
                                Text(String(format: "%02d", index + 1))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 24, alignment: .leading)
                                Text(String(format: "%.5f, %.5f", vertex.point.latitude, vertex.point.longitude))
                                    .font(.caption2.monospacedDigit())
                                Spacer()
                                if vertex.timeSeconds != nil {
                                    Image(systemName: "clock").font(.caption2).foregroundStyle(.secondary)
                                }
                                Button {
                                    model.removeRoutePoint(at: index)
                                } label: {
                                    Image(systemName: "minus.circle").font(.caption)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .frame(maxHeight: 160)
            }
        }
    }

    // MARK: - Search

    private var searchSection: some View {
        SectionCard(title: "地点搜索") {
            HStack {
                TextField("搜索地点或地址", text: $model.placeQuery)
                    .textFieldStyle(.roundedBorder)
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
                .buttonStyle(.bordered)
                .disabled(model.searching)
            }

            if let error = model.searchError {
                Text(error).font(.caption).foregroundStyle(.red)
            }

            ForEach(model.places) { place in
                Button {
                    model.usePlace(place)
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
                        Image(systemName: "trash").font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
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

    private var applySection: some View {
        VStack(spacing: 8) {
            Button {
                model.applyDraft()
            } label: {
                Label("应用修改", systemImage: "checkmark.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            HintText("坐标、参数与路径修改后点这里生效；地图选点、收藏和搜索结果会立即生效。")
        }
    }

    private static func hms(_ seconds: Double) -> String {
        let total = Int(seconds)
        return String(format: "%02d:%02d:%02d", total / 3600, total % 3600 / 60, total % 60)
    }
}
