import SwiftUI
import CryptoKit

/// The supplied document is bundled verbatim and remains readable without a network connection.
enum DisclaimerDocument {
    static var revision: String {
        SHA256.hash(data: Data((text ?? "").replacingOccurrences(of: "\r\n", with: "\n").utf8))
            .map { String(format: "%02x", $0) }.joined()
    }
    static var text: String? {
        guard let url = Bundle.main.url(forResource: "disclaimer", withExtension: "md") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }
}

struct DisclaimerView: View {
    @Environment(\.dismiss) private var dismiss
    var onReadComplete: () -> Void = {}
    @State private var recordedRead = false
    private let paragraphs = DisclaimerDocument.text?.replacingOccurrences(of: "\r\n", with: "\n")
        .components(separatedBy: "\n\n").filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            GeometryReader { viewport in
              ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if let paragraphs {
                        ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                            block(paragraph)
                        }
                        Text("已阅读至末尾").font(.footnote).foregroundStyle(AppTheme.secondary)
                            .accessibilityIdentifier("disclaimer.end")
                            .background(GeometryReader { geometry in
                                Color.clear.preference(key: DisclaimerEndPosition.self,
                                    value: geometry.frame(in: .named("disclaimer.viewport")).maxY)
                            })
                    } else {
                        Text("无法读取免责声明，请重新安装完整的应用。").foregroundStyle(AppTheme.error)
                    }
                }
                .frame(maxWidth: 720, alignment: .leading).padding(20)
                .frame(maxWidth: .infinity)
                .textSelection(.enabled)
              }
              .accessibilityIdentifier("disclaimer.scroll")
              .coordinateSpace(name: "disclaimer.viewport")
              .onPreferenceChange(DisclaimerEndPosition.self) { bottom in
                  if !recordedRead, bottom > 0, bottom <= viewport.size.height - 12 {
                      recordedRead = true
                      onReadComplete()
                  }
              }
            }
            .background(AppTheme.background)
            .navigationTitle("免责声明").navigationBarTitleDisplayMode(.inline)
            .accessibilityIdentifier("disclaimer.document")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("disclaimer.done")
                        .accessibilityValue(recordedRead ? "已阅读" : "未读完")
                }
            }
        }
        .tint(AppTheme.accent)
    }

    @ViewBuilder private func block(_ paragraph: String) -> some View {
        if paragraph == "---" { Divider() }
        else if paragraph.hasPrefix("#") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(paragraph.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                    Text(line.drop(while: { $0 == "#" || $0 == " " }))
                        .font(line.hasPrefix("##") ? .headline : .title2.bold())
                        .foregroundStyle(AppTheme.text).accessibilityAddTraits(.isHeader)
                }
            }
        } else if paragraph.hasPrefix("- ") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(paragraph.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").accessibilityHidden(true)
                        prose(String(line.dropFirst(2)))
                    }
                }
            }
        } else if let url = URL(string: paragraph), paragraph.hasPrefix("https://") {
            Link(paragraph, destination: url).font(.body)
        } else { prose(paragraph) }
    }

    private func prose(_ text: String) -> some View {
        Text((try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
             ?? AttributedString(text))
            .font(.body).foregroundStyle(AppTheme.text)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct DisclaimerEndPosition: PreferenceKey {
    static let defaultValue: CGFloat = .greatestFiniteMagnitude
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
