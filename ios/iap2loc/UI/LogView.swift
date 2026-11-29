import SwiftUI

struct LogView: View {
    @State private var lines: [LogLine] = []
    @State private var lastId = 0
    @State private var follow = true
    @State private var timer: Timer?

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List(lines) { line in
                    HStack(alignment: .top, spacing: 6) {
                        Text(line.timeText)
                            .foregroundStyle(.secondary)
                        Text(line.level)
                            .foregroundStyle(color(for: line.level))
                            .frame(width: 36, alignment: .leading)
                        Text(line.text)
                            .textSelection(.enabled)
                    }
                    .font(.system(size: 11, design: .monospaced))
                    .listRowInsets(EdgeInsets(top: 2, leading: 10, bottom: 2, trailing: 10))
                    .id(line.id)
                }
                .listStyle(.plain)
                .onChange(of: lines.count) { _ in
                    guard follow, let last = lines.last else { return }
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
            .navigationTitle("日志")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(follow ? "暂停滚动" : "跟随") { follow.toggle() }
                        .font(.caption)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ShareLink(item: Log.exportText()) {
                            Label("导出全部", systemImage: "square.and.arrow.up")
                        }
                        Button("清空显示", role: .destructive) {
                            lines.removeAll()
                            lastId = Log.snapshot().last?.id ?? 0
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .onAppear(perform: start)
            .onDisappear {
                timer?.invalidate()
                timer = nil
            }
        }
    }

    private func start() {
        reload()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { _ in
            reload()
        }
    }

    private func reload() {
        let fresh = Log.since(lastId)
        guard !fresh.isEmpty else { return }
        if let last = fresh.last { lastId = last.id }
        lines.append(contentsOf: fresh)
        if lines.count > 800 { lines.removeFirst(lines.count - 800) }
    }

    private func color(for level: String) -> Color {
        switch level {
        case "error": return .red
        case "warn": return .orange
        case "ok": return .green
        case "step": return .blue
        case "trace": return .secondary
        default: return .primary
        }
    }
}
