import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        TabView {
            ConsoleView()
                .tabItem { Label("控制台", systemImage: "location.circle") }

            LogView()
                .tabItem { Label("日志", systemImage: "text.alignleft") }

            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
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
