import SwiftUI

struct RootView: View {
    @ObservedObject private var appLanguage = AppLanguageStore.shared
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selected = 0

    var body: some View {
        // Native TabView on purpose: on iOS 26 SwiftUI renders the system Liquid Glass tab bar and
        // on iOS 16 it falls back to the system material. No opaque UITabBarAppearance override,
        // which would flatten the glass into a solid strip.
        TabView(selection: $selected) {
            ConsoleView(tab: $selected)
                .tabItem { Label(L10n.text("控制台"), systemImage: selected == 0 ? "location.fill" : "location") }
                .tag(0)

            LogView()
                .tabItem { Label(L10n.text("日志"), systemImage: selected == 1 ? "terminal.fill" : "terminal") }
                .tag(1)

            SettingsView()
                .tabItem { Label(L10n.text("设置"), systemImage: selected == 2 ? "gearshape.fill" : "gearshape") }
                .tag(2)
        }
        .onOpenURL { url in if url.scheme == "iap2loc" { selected = 0 } }
        .tint(AppTheme.accent)
        .preferredColorScheme(model.settings.appearance.colorScheme)
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                ToastBanner(text: toast)
                    .padding(.bottom, 76)
                    .allowsHitTesting(false)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: model.toast)
        .onAppear { model.setSceneActive(scenePhase == .active) }
        .onReceive(appLanguage.$selection.dropFirst()) { _ in
            // Only refresh presentation; never touch the accessory lifecycle or target.
            DispatchQueue.main.async { model.refreshLocalizedPresentation() }
        }
        .onChange(of: scenePhase) { phase in
            // The endpoint does not survive every suspension; rebuild it when the app returns
            // instead of leaving a stale "定位中" on screen.
            model.setSceneActive(phase == .active)
            if phase == .active { model.resumeIfNeeded() }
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
