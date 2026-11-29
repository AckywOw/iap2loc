import SwiftUI
import UIKit

struct SectionCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct ValueRow: View {
    let label: String
    let value: String
    var mono = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(mono ? .system(.subheadline, design: .monospaced) : .subheadline)
                .multilineTextAlignment(.trailing)
        }
    }
}

struct NumberField: View {
    let title: String
    var placeholder = ""
    @Binding var text: String
    var keyboard: UIKeyboardType = .numbersAndPunctuation

    var body: some View {
        HStack {
            Text(title).font(.subheadline)
            Spacer(minLength: 8)
            TextField(placeholder, text: $text)
                .keyboardType(keyboard)
                .multilineTextAlignment(.trailing)
                .font(.system(.subheadline, design: .monospaced))
                .frame(maxWidth: 140)
        }
    }
}

struct StageBadge: View {
    let stage: SessionStage

    private var color: Color {
        switch stage {
        case .streaming: return .green
        case .waitingSubscription: return .blue
        case .authenticating, .identifying: return .orange
        case .connecting, .link: return .yellow
        case .failed: return .red
        case .stopped: return .gray
        }
    }

    var body: some View {
        Text(stage.text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}

struct StatusDot: View {
    let ok: Bool
    var body: some View {
        Circle()
            .fill(ok ? Color.green : Color.secondary.opacity(0.4))
            .frame(width: 8, height: 8)
    }
}

struct ToastBanner: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(Color.secondary.opacity(0.25)))
            .shadow(radius: 6, y: 2)
            .padding(.bottom, 8)
    }
}

struct HintText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension Double {
    /// "1.23 km" or "850 m", whichever reads better.
    var distanceText: String {
        if self >= 1000 { return String(format: "%.2f km", self / 1000) }
        return String(format: "%.0f m", self)
    }
}

extension Date {
    var shortTimeText: String { Log.format(self) }
}
