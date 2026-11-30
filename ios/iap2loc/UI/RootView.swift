import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selected = 0

    init() { AppTheme.configureAppearance() }

    var body: some View {
        TabView(selection: $selected) {
            ConsoleView()
                .tabItem { Label("控制台", systemImage: selected == 0 ? "location.fill" : "location") }
                .tag(0)

            LogView()
                .tabItem { Label("日志", systemImage: selected == 1 ? "terminal.fill" : "terminal") }
                .tag(1)

            SettingsView()
                .tabItem { Label("设置", systemImage: selected == 2 ? "gearshape.fill" : "gearshape") }
                .tag(2)
        }
        .tint(AppTheme.cyan)
        .preferredColorScheme(.dark)
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                ToastBanner(text: toast)
                    .padding(.bottom, 64)
                    .allowsHitTesting(false)
            }
        }
        .sheet(isPresented: Binding(
            get: { model.showOnboarding && !model.settings.onboardingDone },
            set: { model.showOnboarding = $0 }
        )) {
            OnboardingView(onFinish: {
                model.settings.onboardingDone = true
                model.showOnboarding = false
            })
        }
    }
}
