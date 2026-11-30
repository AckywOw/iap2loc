import SwiftUI
import UIKit

/// Everything that used to be spread over the long console page: coordinates, motion, NMEA quality,
/// jitter and the reporting interval. Grouped as a native form so it reads like Settings, not like a
/// second control panel.
struct TargetConfigSheet: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var original: TargetDraft?
    @State private var applied = false
    @State private var invalidCoordinates = false

    var body: some View {
        NavigationStack {
            Form {
                if invalidCoordinates {
                    Section {
                        Text("请输入有效坐标：纬度 −90～90，经度 −180～180。")
                            .foregroundStyle(AppTheme.error)
                            .accessibilityIdentifier("config.validation")
                    }
                }
                Section {
                    field("纬度", text: $model.draft.latitude, keyboard: .numbersAndPunctuation)
                    field("经度", text: $model.draft.longitude, keyboard: .numbersAndPunctuation)
                    field("海拔 m", text: $model.draft.altitude, keyboard: .numbersAndPunctuation,
                          prompt: "留空 = 0")
                    field("精度 m", text: $model.draft.accuracy, keyboard: .numbersAndPunctuation,
                          prompt: "留空 = 按 HDOP")
                } header: {
                    Text("坐标")
                } footer: {
                    Text("按 WGS-84 输入。地图点选与搜索结果会自动换算；收藏与手动输入保持 WGS-84。")
                }

                Section("运动") {
                    field("速度 m/s", text: $model.draft.speed, keyboard: .numbersAndPunctuation,
                          prompt: "留空 = 0")
                    field("航向 °", text: $model.draft.bearing, keyboard: .numbersAndPunctuation,
                          prompt: "留空 = 不填")
                }

                Section {
                    field("半径 m", text: $model.draft.jitter, keyboard: .numberPad, prompt: "0")
                    Toggle("随机精度", isOn: $model.draft.jitterAccuracy)
                    if model.draft.jitterAccuracy {
                        field("精度最小", text: $model.draft.accuracyMin, keyboard: .numbersAndPunctuation)
                        field("精度最大", text: $model.draft.accuracyMax, keyboard: .numbersAndPunctuation)
                    }
                    Toggle("随机高度", isOn: $model.draft.jitterAltitude)
                    if model.draft.jitterAltitude {
                        field("高度最小", text: $model.draft.altitudeMin, keyboard: .numbersAndPunctuation)
                        field("高度最大", text: $model.draft.altitudeMax, keyboard: .numbersAndPunctuation)
                    }
                } header: {
                    Text("随机偏移")
                } footer: {
                    Text("每次应用时在半径内掷一次偏移，之后保持不变。填 0 关闭。")
                }

                Section {
                    Picker("定位质量", selection: $model.draft.quality) {
                        ForEach(0..<9, id: \.self) { quality in
                            Text("\(quality)").tag(quality)
                        }
                    }
                    Stepper("卫星数 \(model.draft.satellites)", value: $model.draft.satellites, in: 0...99)
                } header: {
                    Text("NMEA")
                } footer: {
                    Text("定位质量对应 GGA 的 fix quality；0 表示无效，1 表示单点定位。")
                }

                Section {
                    Stepper("上报周期 \(model.draft.rate) ms", value: $model.draft.rate, in: 10...5000, step: 10)
                } header: {
                    Text("上报")
                } footer: {
                    Text("设备在 0xFFFA 里指定的订阅周期优先于这里的值；这里只做下限保护。")
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .navigationTitle("定位参数")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用") {
                        guard model.applyDraft() else {
                            invalidCoordinates = true
                            return
                        }
                        model.targetSelected = true
                        applied = true
                        dismiss()
                    }
                    .accessibilityIdentifier("config.apply")
                }
            }
        }
        .presentationDetents([.large])
        .onAppear { if original == nil { original = model.draft } }
        .onChange(of: model.draft.latitude) { _ in invalidCoordinates = false }
        .onChange(of: model.draft.longitude) { _ in invalidCoordinates = false }
        .onDisappear {
            if !applied, let original { model.draft = original }
        }
    }

    private func field(_ title: String, text: Binding<String>,
                       keyboard: UIKeyboardType, prompt: String = "") -> some View {
        LabeledContent(title) {
            TextField(prompt, text: text)
                .keyboardType(keyboard)
                .multilineTextAlignment(.trailing)
                .font(.body.monospacedDigit())
                .accessibilityLabel(title)
        }
    }
}
