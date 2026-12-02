import SwiftUI
import UniformTypeIdentifiers

struct ConfigurationDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw ConfigError.notAnObject }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct ConfigTransferView: View {
    @ObservedObject var model: AppModel
    @State private var importing = false
    @State private var exporting = false
    @State private var document = ConfigurationDocument(data: Data())
    @State private var pendingData: Data?
    @State private var pendingSummary = ""
    @State private var confirmImport = false
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                Button { importing = true } label: { Label("导入配置", systemImage: "square.and.arrow.down") }
                    .accessibilityIdentifier("settings.config.import")
                Button {
                    do { document = ConfigurationDocument(data: try model.config.exportData()); exporting = true }
                    catch { message = error.localizedDescription }
                } label: { Label("导出配置", systemImage: "square.and.arrow.up") }
                    .accessibilityIdentifier("settings.config.export")
            } footer: {
                Text("使用与桌面版一致的 iap2loc.json，包含配件身份、身份轮换开关和收藏位置。MFi 私钥、证书及 iPhone 专属偏好不包含在配置中。")
            }
            if let message { Section { Text(message).font(.footnote).textSelection(.enabled) } }
        }
        .settingsCanvas().navigationTitle("配置文件").tint(AppTheme.accent)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let data = try Data(contentsOf: url)
                guard data.count <= 64_000_000,
                      let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let favorites = root["favorites"] as? [[String: Any]] else { throw ConfigError.notAnObject }
                pendingData = data
                pendingSummary = "将替换当前配件身份和收藏位置。文件包含 \(favorites.count) 个收藏；运行中的配件会重新连接。"
                confirmImport = true
            } catch { message = "导入失败：\(error.localizedDescription)" }
        }
        .confirmationDialog("导入配置？", isPresented: $confirmImport, titleVisibility: .visible) {
            Button("导入并替换") {
                guard let data = pendingData else { return }
                do {
                    try model.config.importData(data)
                    model.configurationDidChange()
                    message = "配置已导入，共 \(model.favorites.count) 个收藏位置"
                } catch { message = "导入失败：\(error.localizedDescription)" }
                pendingData = nil
            }
            Button("取消", role: .cancel) { pendingData = nil }
        } message: { Text(pendingSummary) }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: "iap2loc") { result in
            switch result {
            case .success: message = "配置已导出"
            case let .failure(error): message = "导出失败：\(error.localizedDescription)"
            }
        }
    }
}
