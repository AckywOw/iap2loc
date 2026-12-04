import SwiftUI

struct AppearanceSettings: View {
    @ObservedObject var settings: AppSettings
    var body: some View {
        Form {
            Section {
                ForEach(AppAppearance.allCases) { appearance in
                    Button { settings.appearance = appearance } label: {
                        HStack {
                            Text(appearance.title).foregroundStyle(AppTheme.text)
                            Spacer()
                            if settings.appearance == appearance { Image(systemName: "checkmark").foregroundStyle(AppTheme.accent) }
                        }.frame(minHeight: 32).contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("appearance." + appearance.rawValue)
                    .accessibilityValue(settings.appearance == appearance ? "已选择" : "")
                }
            } footer: { Text("跟随系统会自动切换浅色与深色外观。") }
        }.settingsCanvas().navigationTitle("外观")
    }
}
