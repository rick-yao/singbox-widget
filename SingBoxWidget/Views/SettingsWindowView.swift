import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsWindowView: View {
    @Bindable var appState: AppState
    @State private var selectedSection: SettingsSection = .servers

    enum SettingsSection: String, CaseIterable, Identifiable {
        case servers = "远程实例"
        case general = "通用设置"

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .servers: return "server.rack"
            case .general: return "gearshape"
            }
        }
    }

    var body: some View {
        TabView(selection: $selectedSection) {
            ServersSettingsView(appState: appState)
                .tabItem {
                    Label(SettingsSection.servers.rawValue, systemImage: SettingsSection.servers.icon)
                }
                .tag(SettingsSection.servers)

            GeneralSettingsView(appState: appState)
                .tabItem {
                    Label(SettingsSection.general.rawValue, systemImage: SettingsSection.general.icon)
                }
                .tag(SettingsSection.general)
        }
        .frame(minWidth: 600, minHeight: 420)
    }
}

private struct ServersSettingsView: View {
    @Bindable var appState: AppState

    @State private var selectedServerId: String?
    @State private var isCreatingNew: Bool = false

    @State private var editName: String = ""
    @State private var editURL: String = ""
    @State private var editSecret: String = ""
    @State private var editAllowInsecureTLS: Bool = false
    @State private var showSecret: Bool = false

    @State private var testState: ConnectionTestState = .idle
    @State private var testTask: Task<Void, Never>?
    @State private var feedbackMessage: String?

    enum ConnectionTestState: Equatable {
        case idle
        case testing
        case success(String)
        case failure(String)
    }

    var body: some View {
        HSplitView {
            sidebar
                .frame(minWidth: 200, idealWidth: 220, maxWidth: 260)
            detailPane
                .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            if appState.servers.isEmpty {
                startCreatingNew()
            } else if selectedServerId == nil {
                selectForEditing(appState.activeServerId ?? appState.servers.first?.id)
            }
        }
        .onDisappear {
            testTask?.cancel()
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            List(selection: Binding(
                get: { isCreatingNew ? nil : selectedServerId },
                set: { newId in
                    if let newId {
                        selectForEditing(newId)
                    }
                }
            )) {
                ForEach(appState.servers) { server in
                    HStack(spacing: 8) {
                        StatusDotView(
                            color: server.id == appState.activeServerId
                                ? appState.menuBarIndicator.color
                                : Color.secondary.opacity(0.3),
                            size: 7
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(server.displayName)
                                .font(.system(size: 12.5, weight: server.id == appState.activeServerId ? .semibold : .regular))
                                .lineLimit(1)
                            Text(server.url)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 3)
                    .tag(server.id)
                }
                .onMove { source, destination in
                    appState.moveServers(from: source, to: destination)
                }
            }
            .listStyle(.sidebar)

            Divider()

            HStack(spacing: 4) {
                Button {
                    startCreatingNew()
                } label: {
                    Image(systemName: "plus")
                        .frame(width: 24, height: 22)
                }
                .buttonStyle(.borderless)
                .help("新增远程实例")

                Button {
                    deleteSelected()
                } label: {
                    Image(systemName: "minus")
                        .frame(width: 24, height: 22)
                }
                .buttonStyle(.borderless)
                .disabled(isCreatingNew || selectedServerId == nil)
                .help("删除选中实例")

                Spacer()

                Button("导入") {
                    importConfig()
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11.5))

                Button("导出") {
                    exportConfig()
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11.5))
                .disabled(appState.servers.isEmpty)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
    }

    private var detailPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(isCreatingNew ? "新增远程实例" : "编辑远程实例")
                        .font(.system(size: 15, weight: .semibold))
                    Spacer()
                    if !isCreatingNew, let id = selectedServerId, id != appState.activeServerId {
                        Button("设为当前实例") {
                            appState.selectServer(id: id)
                        }
                        .controlSize(.small)
                    } else if !isCreatingNew, selectedServerId == appState.activeServerId, selectedServerId != nil {
                        PillBadge(text: "当前活跃", tint: .green)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    labeledField("名称（选填）") {
                        TextField("例如：家里软路由 / VPS 节点", text: $editName)
                            .textFieldStyle(.roundedBorder)
                    }

                    labeledField("后端地址 URL（必填）") {
                        TextField("例如：192.168.1.2:9090 或 https://box.example.com", text: $editURL)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12.5, design: .monospaced))
                    }

                    labeledField("Secret Key（选填）") {
                        HStack(spacing: 6) {
                            if showSecret {
                                TextField("Authorization Bearer Secret", text: $editSecret)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12.5, design: .monospaced))
                            } else {
                                SecureField("Authorization Bearer Secret", text: $editSecret)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12.5, design: .monospaced))
                            }
                            Button {
                                if let pasted = NSPasteboard.general.string(forType: .string) {
                                    editSecret = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
                                }
                            } label: {
                                Image(systemName: "doc.on.clipboard")
                                    .frame(width: 24, height: 22)
                            }
                            .buttonStyle(.borderless)
                            .help("从剪贴板粘贴")
                            Button {
                                showSecret.toggle()
                            } label: {
                                Image(systemName: showSecret ? "eye.slash" : "eye")
                                    .frame(width: 24, height: 22)
                            }
                            .buttonStyle(.borderless)
                            .help(showSecret ? "隐藏密钥" : "显示密钥")
                        }
                    }

                    Toggle(isOn: $editAllowInsecureTLS) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("允许不安全 / 自签 TLS 证书")
                                .font(.system(size: 12.5))
                            Text("仅在使用自签证书的 HTTPS 反代后端时开启；默认关闭以校验系统受信任证书。")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.checkbox)
                    .padding(.top, 2)
                }

                testStatusView

                if let feedbackMessage {
                    Text(feedbackMessage)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 10) {
                    Button {
                        runConnectionTest()
                    } label: {
                        HStack(spacing: 5) {
                            if testState == .testing {
                                ProgressView()
                                    .controlSize(.mini)
                            }
                            Text("测试连接")
                        }
                    }
                    .disabled(normalizedEditURL.isEmpty || testState == .testing)

                    Spacer()

                    if isCreatingNew && !appState.servers.isEmpty {
                        Button("取消") {
                            selectForEditing(appState.activeServerId ?? appState.servers.first?.id)
                        }
                    }

                    Button(isCreatingNew ? "添加并保存" : "保存修改") {
                        saveCurrentForm()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(normalizedEditURL.isEmpty)
                }
                .padding(.top, 4)

                Spacer()
            }
            .padding(18)
        }
    }

    @ViewBuilder
    private var testStatusView: some View {
        switch testState {
        case .idle:
            EmptyView()
        case .testing:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("正在测试连接 \(ServerConfig.connectURLString(for: editURL))…")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )
        case .success(let message):
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text(message)
                    .font(.system(size: 11.5))
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.green.opacity(0.12))
            )
        case .failure(let message):
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.red)
                Text(message)
                    .font(.system(size: 11.5))
                    .textSelection(.enabled)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.red.opacity(0.12))
            )
        }
    }

    private func labeledField<Content: View>(
        _ label: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            content()
        }
    }

    private var normalizedEditURL: String {
        ServerConfig.normalizeURL(editURL)
    }

    private func startCreatingNew() {
        testTask?.cancel()
        isCreatingNew = true
        selectedServerId = nil
        editName = ""
        editURL = ""
        editSecret = ""
        editAllowInsecureTLS = false
        showSecret = false
        testState = .idle
        feedbackMessage = nil
    }

    private func selectForEditing(_ id: String?) {
        testTask?.cancel()
        testState = .idle
        feedbackMessage = nil
        guard let id, let server = appState.servers.first(where: { $0.id == id }) else {
            startCreatingNew()
            return
        }
        isCreatingNew = false
        selectedServerId = server.id
        editName = server.name
        editURL = server.url
        editSecret = server.secret
        editAllowInsecureTLS = server.allowInsecureTLS
        showSecret = false
    }

    private func saveCurrentForm() {
        guard !normalizedEditURL.isEmpty else { return }
        let targetId = isCreatingNew ? UUID().uuidString : (selectedServerId ?? UUID().uuidString)
        let config = ServerConfig(
            id: targetId,
            name: editName.trimmingCharacters(in: .whitespacesAndNewlines),
            url: normalizedEditURL,
            secret: editSecret,
            allowInsecureTLS: editAllowInsecureTLS
        )
        let wasCreating = isCreatingNew
        appState.upsertServer(config, makeActiveIfFirst: true)
        selectForEditing(config.id)
        feedbackMessage = wasCreating ? "已添加远程实例「\(config.displayName)」" : "已保存修改"
    }

    private func deleteSelected() {
        guard let id = selectedServerId else { return }
        appState.deleteServer(id: id)
        if let next = appState.activeServerId ?? appState.servers.first?.id {
            selectForEditing(next)
        } else {
            startCreatingNew()
        }
    }

    private func runConnectionTest() {
        guard !normalizedEditURL.isEmpty else { return }
        testTask?.cancel()
        let probe = ServerConfig(
            name: editName,
            url: normalizedEditURL,
            secret: editSecret,
            allowInsecureTLS: editAllowInsecureTLS
        )
        testState = .testing
        testTask = Task {
            do {
                let (version, status) = try await DaemonClient.testConnection(server: probe, timeoutSeconds: 8)
                guard !Task.isCancelled else { return }
                let verLabel = version.version.isEmpty ? "" : "sing-box \(version.version) · "
                testState = .success("连接成功（\(verLabel)服务状态：\(status.status.displayTitle)）")
            } catch {
                guard !Task.isCancelled else { return }
                testState = .failure("连接失败：\(error.localizedDescription)")
            }
        }
    }

    private func exportConfig() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "singbox-servers.json"
        panel.title = "导出远程实例配置"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try appState.exportServersData()
            try data.write(to: url, options: [.atomic])
            feedbackMessage = "已导出 \(appState.servers.count) 个实例到 \(url.lastPathComponent)"
        } catch {
            feedbackMessage = "导出失败：\(error.localizedDescription)"
        }
    }

    private func importConfig() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.title = "导入远程实例配置"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let count = try appState.importServersData(data)
            selectForEditing(appState.activeServerId ?? appState.servers.first?.id)
            feedbackMessage = "成功导入 \(count) 个远程实例配置"
        } catch {
            feedbackMessage = "导入失败：\(error.localizedDescription)"
        }
    }
}

private struct GeneralSettingsView: View {
    @Bindable var appState: AppState

    private var configPath: String {
        ServerStore().fileURL.path
    }

    var body: some View {
        Form {
            Section("菜单栏显示") {
                Toggle("隐藏速度", isOn: Binding(
                    get: { appState.hideMenuBarSpeed },
                    set: { appState.setHideMenuBarSpeed($0) }
                ))
                Text("开启后顶部菜单栏仅显示状态图标，不再显示实时上下行速度。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Section("启动与常驻") {
                Toggle("登录 macOS 时自动启动 SingBox Widget", isOn: Binding(
                    get: { appState.launchAtLogin },
                    set: { appState.setLaunchAtLogin($0) }
                ))
                if LaunchAtLoginManager.shared.requiresApproval {
                    Text("请在「系统设置 → 通用 → 登录项」中允许 SingBox Widget 在后台运行。")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                }
            }

            Section("配置文件存储") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(configPath)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    Text("配置与 Secret Key 以 0600（仅当前用户可读）权限保存于本地。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Button("在访达中显示配置文件") {
                        let url = ServerStore().fileURL
                        if FileManager.default.fileExists(atPath: url.path) {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        } else {
                            let dir = url.deletingLastPathComponent()
                            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                            NSWorkspace.shared.open(dir)
                        }
                    }
                    .controlSize(.small)
                }
            }

            Section("关于") {
                LabeledContent("应用名称", value: "SingBox Widget")
                LabeledContent("版本", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0")
                LabeledContent("后端协议", value: "sing-box daemon.StartedService (gRPC-Web)")
            }
        }
        .formStyle(.grouped)
    }
}
