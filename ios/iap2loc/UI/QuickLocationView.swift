import SwiftUI
import MapKit

/// The only screen behind "修改定位": find a place, tap the map, confirm.
///
/// The map is Apple's, so the coordinate that leaves the map is GCJ-02 in mainland China; the
/// fields below show the WGS-84 value that will actually be streamed, and the map pin is converted
/// back for drawing. `MapDatum` is the only place that conversion lives.
struct QuickLocationView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var picked = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
    @State private var latitudeText = ""
    @State private var longitudeText = ""
    @State private var seeded = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                MapPicker(target: picked,
                          route: [],
                          mode: .point,
                          recenterToken: 0,
                          onTap: { coordinate in pick(coordinate) },
                          onLongPress: { _ in })
                    .frame(height: 300)

                Form {
                    Section {
                        HStack {
                            TextField("搜索地点", text: $model.placeQuery)
                                .submitLabel(.search)
                                .onSubmit { model.searchPlaces() }
                            Button("搜索") { model.searchPlaces() }
                                .disabled(model.placeQuery.trimmingCharacters(in: .whitespaces).count < 2)
                        }

                        if model.searching {
                            ProgressView().frame(maxWidth: .infinity)
                        }

                        ForEach(model.places.prefix(6)) { place in
                            Button {
                                pick(GeoPoint(place.latitude, place.longitude))
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(place.name).font(.subheadline)
                                    if !place.address.isEmpty {
                                        Text(place.address)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }

                    Section {
                        NumberField(title: "纬度", placeholder: "31.230400", text: $latitudeText)
                        NumberField(title: "经度", placeholder: "121.473700", text: $longitudeText)
                        if let error {
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    } footer: {
                        Text("经纬度按 WGS-84 填写。地图选点与搜索结果会自动从 GCJ-02 换算，下方数值即下发给配件的坐标。")
                    }
                }
            }
            .navigationTitle("修改定位")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用") { apply() }
                        .fontWeight(.semibold)
                }
            }
            .onAppear(perform: seed)
        }
    }

    /// The sheet starts on the current target, expressed in both datums.
    private func seed() {
        guard !seeded else { return }
        seeded = true
        let point = model.configuredPoint
        picked = MapDatum.map(point)
        latitudeText = String(format: "%.6f", point.latitude)
        longitudeText = String(format: "%.6f", point.longitude)
    }

    /// A tap on the map (GCJ-02) becomes a WGS-84 target and is echoed in the fields.
    private func pick(_ coordinate: CLLocationCoordinate2D) {
        let point = MapDatum.wgs(fromMap: coordinate)
        picked = MapDatum.map(point)
        latitudeText = String(format: "%.6f", point.latitude)
        longitudeText = String(format: "%.6f", point.longitude)
        error = nil
    }

    /// A WGS-84 point from the search list.
    private func pick(_ point: GeoPoint) {
        picked = MapDatum.map(point)
        latitudeText = String(format: "%.6f", point.latitude)
        longitudeText = String(format: "%.6f", point.longitude)
        error = nil
    }

    private func apply() {
        guard let latitude = Double(latitudeText), let longitude = Double(longitudeText),
              abs(latitude) <= 90, abs(longitude) <= 180 else {
            error = "请输入有效的经纬度"
            return
        }
        model.setPoint(latitude: latitude, longitude: longitude)
        model.startIfNeeded()
        dismiss()
    }
}
