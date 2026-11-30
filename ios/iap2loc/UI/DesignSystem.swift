import SwiftUI
import UIKit

/// Shared visual tokens. Keep system text styles so every screen follows Dynamic Type.
enum AppTheme {
    static let background = Color(red: 0.018, green: 0.033, blue: 0.055)
    static let surface = Color(red: 0.038, green: 0.064, blue: 0.096)
    static let elevated = Color(red: 0.065, green: 0.100, blue: 0.145)
    static let blue = Color(red: 0.035, green: 0.570, blue: 1)
    static let cyan = Color(red: 0.200, green: 0.820, blue: 0.960)
    static let violet = Color(red: 0.43, green: 0.32, blue: 1)
    static let text = Color(red: 0.94, green: 0.97, blue: 1)
    static let secondary = Color(red: 0.61, green: 0.68, blue: 0.76)
    static let separator = Color.white.opacity(0.09)
    static let success = Color(red: 0.30, green: 0.86, blue: 0.66)
    static let warning = Color(red: 1, green: 0.74, blue: 0.35)
    static let error = Color(red: 1, green: 0.40, blue: 0.46)
    static let inset: CGFloat = 20
    static let radius: CGFloat = 18

    static let brandGradient = LinearGradient(colors: [Color(red: 0.03, green: 0.43, blue: 0.96),
                                                      Color(red: 0.22, green: 0.36, blue: 1)],
                                             startPoint: .leading, endPoint: .trailing)

    static func configureAppearance() { _ = appearance }

    // SwiftUI may recreate the root value when the shared model refreshes.
    private static let appearance: Void = {
        let tabs = UITabBarAppearance()
        tabs.configureWithOpaqueBackground()
        tabs.backgroundColor = UIColor(background)
        tabs.shadowColor = UIColor(separator)
        for item in [tabs.stackedLayoutAppearance, tabs.inlineLayoutAppearance, tabs.compactInlineLayoutAppearance] {
            item.normal.iconColor = UIColor(secondary)
            item.normal.titleTextAttributes = [.foregroundColor: UIColor(secondary)]
            item.selected.iconColor = UIColor(cyan)
            item.selected.titleTextAttributes = [.foregroundColor: UIColor(cyan)]
        }
        UITabBar.appearance().standardAppearance = tabs
        UITabBar.appearance().scrollEdgeAppearance = tabs

        let navigation = UINavigationBarAppearance()
        navigation.configureWithOpaqueBackground()
        navigation.backgroundColor = UIColor(background)
        navigation.shadowColor = .clear
        navigation.titleTextAttributes = [.foregroundColor: UIColor(text)]
        navigation.largeTitleTextAttributes = [.foregroundColor: UIColor(text)]
        UINavigationBar.appearance().standardAppearance = navigation
        UINavigationBar.appearance().scrollEdgeAppearance = navigation
        UINavigationBar.appearance().compactAppearance = navigation
    }()
}

struct PageHeading: View {
    let eyebrow: String
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(eyebrow)
                .font(.caption2.weight(.bold))
                .tracking(2.5)
                .foregroundStyle(AppTheme.cyan)
            Text(title)
                .font(.largeTitle.bold())
                .foregroundStyle(AppTheme.text)
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(AppTheme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct StatusPill: View {
    let text: String
    var color: Color = AppTheme.cyan
    var symbol: String? = nil

    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol) }
            Text(text)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(color.opacity(0.11), in: Capsule())
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct PrimaryActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.bold))
            .foregroundStyle(Color.white)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(AppTheme.brandGradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.72 : 1) : 0.35)
    }
}

struct SecondaryActionStyle: ButtonStyle {
    var destructive = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(destructive ? AppTheme.error : AppTheme.cyan)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .frame(minHeight: 44)
            .background((destructive ? AppTheme.error : AppTheme.cyan).opacity(configuration.isPressed ? 0.20 : 0.08),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .opacity(isEnabled ? 1 : 0.35)
    }
}

struct MetricView: View {
    let title: String
    let value: String
    var unit = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(AppTheme.secondary)
            // Separate baselines keep long values and accessibility sizes readable.
            Text(value)
                .font(.system(.title3, design: .monospaced).weight(.medium))
                .foregroundStyle(AppTheme.text)
                .fixedSize(horizontal: false, vertical: true)
            if !unit.isEmpty {
                Text(unit).font(.caption2).foregroundStyle(AppTheme.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    func appSurface() -> some View {
        self.background(AppTheme.surface, in: RoundedRectangle(cornerRadius: AppTheme.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: AppTheme.radius, style: .continuous).strokeBorder(AppTheme.separator))
    }

    func settingsCanvas() -> some View {
        self.scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .navigationBarTitleDisplayMode(.inline)
    }
}
