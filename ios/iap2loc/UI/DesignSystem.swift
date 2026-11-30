import SwiftUI
import UIKit

/// Shared visual tokens for the dark tech look. Sizes are deliberately small and the type uses
/// system text styles, so Dynamic Type and the SF Pro optical sizes both keep working.
enum AppTheme {
    static let background = Color(red: 0.016, green: 0.031, blue: 0.051)
    static let surface = Color(red: 0.039, green: 0.063, blue: 0.094)
    static let elevated = Color(red: 0.071, green: 0.106, blue: 0.149)
    static let accent = Color(red: 0.20, green: 0.82, blue: 0.98)
    static let cyan = accent
    static let violet = Color(red: 0.47, green: 0.40, blue: 1.0)
    static let text = Color(red: 0.94, green: 0.97, blue: 1)
    static let secondary = Color(red: 0.62, green: 0.69, blue: 0.77)
    static let separator = Color.white.opacity(0.10)
    static let success = Color(red: 0.32, green: 0.86, blue: 0.66)
    static let warning = Color(red: 1, green: 0.76, blue: 0.38)
    static let error = Color(red: 1, green: 0.42, blue: 0.47)
    static let inset: CGFloat = 16
    static let radius: CGFloat = 20
    static let panelRadius: CGFloat = 28
}

extension View {
    /// Native Liquid Glass when the SDK has it, otherwise the system blur material. Never a hand
    /// drawn translucent rectangle: on iOS 26 the glass curves and refracts the map underneath.
    @ViewBuilder
    func liquidGlass<S: Shape>(in shape: S) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
        #else
        self.background(.ultraThinMaterial, in: shape)
        #endif
    }

    func floatingShadow() -> some View {
        shadow(color: .black.opacity(0.32), radius: 18, y: 8)
    }

    func appSurface() -> some View {
        self.background(AppTheme.surface, in: RoundedRectangle(cornerRadius: AppTheme.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: AppTheme.radius, style: .continuous)
                .strokeBorder(AppTheme.separator))
    }

    func settingsCanvas() -> some View {
        self.scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .navigationBarTitleDisplayMode(.inline)
    }
}

struct StatusPill: View {
    let text: String
    var color: Color = AppTheme.accent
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
        .background(color.opacity(0.12), in: Capsule())
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct PrimaryActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.bold))
            .foregroundStyle(Color(red: 0.01, green: 0.09, blue: 0.16))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(AppTheme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.35)
    }
}

struct SecondaryActionStyle: ButtonStyle {
    var destructive = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(destructive ? AppTheme.error : AppTheme.accent)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .frame(minHeight: 44)
            .background((destructive ? AppTheme.error : AppTheme.accent).opacity(configuration.isPressed ? 0.20 : 0.08),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .opacity(isEnabled ? 1 : 0.35)
    }
}

/// The one primary action of the console. Cyan gradient for start, a quiet red wash for stop.
struct ControlActionStyle: ButtonStyle {
    enum Kind { case start, stop }
    var kind: Kind
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(kind == .stop ? AppTheme.error : Color(red: 0.01, green: 0.09, blue: 0.16))
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(background, in: Capsule())
            .overlay(Capsule().strokeBorder(kind == .stop ? AppTheme.error.opacity(0.28) : .clear))
            .opacity(isEnabled ? (configuration.isPressed ? 0.82 : 1) : 0.38)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }

    private var background: LinearGradient {
        if kind == .stop {
            return LinearGradient(colors: [AppTheme.error.opacity(0.20), AppTheme.error.opacity(0.12)],
                                  startPoint: .top, endPoint: .bottom)
        }
        return LinearGradient(colors: [Color(red: 0.38, green: 0.90, blue: 1.0),
                                       Color(red: 0.08, green: 0.62, blue: 1.0)],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Small secondary action inside the map panel: icon + label, no chrome.
struct QuietActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.footnote.weight(.semibold))
            .foregroundStyle(AppTheme.text)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 42)
            .background(Color.white.opacity(configuration.isPressed ? 0.14 : 0.07),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .opacity(isEnabled ? 1 : 0.4)
    }
}

struct MetricView: View {
    let title: String
    let value: String
    var unit = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(AppTheme.secondary)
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
