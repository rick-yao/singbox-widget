import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsWindowView: View {
    @Bindable var appState: AppState
    @State private var selectedSection: SettingsSection = .servers
    @Namespace private var navNamespace
    @Environment(\.colorScheme) private var colorScheme

    enum SettingsSection: String, CaseIterable, Identifiable {
        case servers
        case general

        var id: String { rawValue }

        var title: String {
            switch self {
            case .servers: return L("远程实例", "Servers")
            case .general: return L("通用设置", "General")
            }
        }

        var icon: String {
            switch self {
            case .servers: return "server.rack"
            case .general: return "slider.horizontal.3"
            }
        }
    }

    var body: some View {
        let isDark = colorScheme == .dark

        ZStack {
            VibrantPanelBackdrop(material: .underWindowBackground, blendingMode: .behindWindow)
                .ignoresSafeArea()

            // Subtle ambient top-right aura matching the floating Control Center panel
            RadialGradient(
                colors: [
                    Color.accentColor.opacity(isDark ? 0.12 : 0.065),
                    Color.purple.opacity(isDark ? 0.05 : 0.025),
                    Color.clear,
                ],
                center: .topTrailing,
                startRadius: 24,
                endRadius: 520
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                unifiedTitleBar

                Rectangle()
                    .fill(isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.07))
                    .frame(height: 0.75)

                Group {
                    switch selectedSection {
                    case .servers:
                        ServersSettingsView(appState: appState)
                    case .general:
                        GeneralSettingsView(appState: appState)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .id(appState.resolvedLanguage)
        }
        .environment(\.appLanguage, appState.resolvedLanguage)
        .environment(\.locale, appState.resolvedLanguage.locale)
        .frame(minWidth: 720, idealWidth: 820, minHeight: 520, idealHeight: 580)
    }

    // MARK: - Unified Transparent Titlebar & Sliding Capsule Nav

    private var unifiedTitleBar: some View {
        let isDark = colorScheme == .dark
        let containerFill: Color = isDark ? Color.black.opacity(0.26) : Color.black.opacity(0.055)
        let containerStroke: Color = isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.05)

        return ZStack {
            HStack {
                HStack(spacing: 7) {
                    IconSquircleBadge(
                        systemImage: "shippingbox.fill",
                        tint: .accentColor,
                        size: 24,
                        iconSize: 11.5
                    )
                    Text("SingBox Widget")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary.opacity(0.9))
                }
                .padding(.leading, 82) // Clear macOS traffic lights

                Spacer()
            }

            HStack(spacing: 4) {
                ForEach(SettingsSection.allCases) { section in
                    sectionNavButton(section, isDark: isDark)
                }
            }
            .padding(3.5)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(containerFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(containerStroke, lineWidth: 0.5)
            )
        }
        .frame(height: 54)
        .ignoresSafeArea(.container, edges: .top)
    }

    private func sectionNavButton(_ section: SettingsSection, isDark: Bool) -> some View {
        let isSelected = selectedSection == section
        let weight: Font.Weight = isSelected ? .semibold : .medium
        let badgeFg: Color = isSelected ? Color.accentColor : Color.secondary
        let badgeBg: Color = isSelected
            ? Color.accentColor.opacity(isDark ? 0.22 : 0.14)
            : Color.primary.opacity(0.07)
        let pillFill: Color = isDark ? Color.white.opacity(0.15) : Color.white.opacity(0.92)
        let pillStroke: Color = Color.white.opacity(isDark ? 0.22 : 0.85)
        let pillShadow: Color = Color.black.opacity(isDark ? 0.25 : 0.08)

        return Button {
            withAnimation(.snappy(duration: 0.24, extraBounce: 0.04)) {
                selectedSection = section
            }
        } label: {
            HStack(spacing: 5.5) {
                Image(systemName: section.icon)
                    .font(.system(size: 11.5, weight: weight))
                Text(section.title)
                    .font(.system(size: 12, weight: weight, design: .rounded))
                if section == .servers && !appState.servers.isEmpty {
                    Text("\(appState.servers.count)")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(badgeFg)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule(style: .continuous).fill(badgeBg))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(pillFill)
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(pillStroke, lineWidth: 0.5)
                        )
                        .shadow(color: pillShadow, radius: 4, x: 0, y: 1.5)
                        .matchedGeometryEffect(id: "settingsNavPill", in: navNamespace)
                }
            }
            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Remote Servers Management View

private struct ServersSettingsView: View {
    @Bindable var appState: AppState

    @State private var selectedServerId: String?
    @State private var isCreatingNew: Bool = false

    @State private var editName: String = ""
    @State private var editURL: String = ""
    @State private var editSecret: String = ""
    @State private var editAPIMode: ServerAPIMode = .auto
    @State private var editAllowInsecureTLS: Bool = false
    @State private var showSecret: Bool = false
    @State private var secretJustPasted: Bool = false

    @State private var testState: ConnectionTestState = .idle
    @State private var testTask: Task<Void, Never>?
    @State private var feedbackMessage: String?

    @State private var addButtonHovered: Bool = false
    @State private var testHovered: Bool = false
    @State private var importHovered: Bool = false
    @State private var exportHovered: Bool = false
    @FocusState private var focusedField: FormField?
    @Environment(\.colorScheme) private var colorScheme

    enum FormField: Hashable {
        case name
        case url
        case secret
    }

    enum ConnectionTestState: Equatable {
        case idle
        case testing
        case success(String)
        case failure(String)
    }

    var body: some View {
        let isDark = colorScheme == .dark

        HStack(spacing: 0) {
            sidebar
                .frame(width: 266)

            Rectangle()
                .fill(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.07))
                .frame(width: 0.75)

            detailPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            if appState.servers.isEmpty {
                startCreatingNew()
            } else if selectedServerId == nil && !isCreatingNew {
                clearSelection()
            }
        }
        .onDisappear {
            testTask?.cancel()
        }
    }

    // MARK: - Translucent Glass Sidebar

    private var sidebar: some View {
        let isDark = colorScheme == .dark

        return ZStack {
            VibrantPanelBackdrop(material: .sidebar, blendingMode: .behindWindow)

            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Text(L("已配置实例", "Saved Servers"))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)

                    PillBadge(text: "\(appState.servers.count)", tint: .secondary)

                    Spacer()

                    Button {
                        withAnimation(.snappy(duration: 0.22)) {
                            startCreatingNew()
                        }
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .bold))
                            Text(L("新增", "Add"))
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.accentColor.opacity(addButtonHovered ? 0.22 : 0.13))
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.accentColor.opacity(0.28), lineWidth: 0.5)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(TactilePillButtonStyle())
                    .onHover { addButtonHovered = $0 }
                    .help(L("新增远程实例", "Add remote server"))
                }
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 10)

                ScrollView(.vertical, showsIndicators: false) {
                    if appState.servers.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "tray")
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(.tertiary)
                            Text(L("暂无已保存实例", "No saved servers"))
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 56)
                    } else {
                        LazyVStack(spacing: 7) {
                            ForEach(appState.servers) { server in
                                let isSelected = !isCreatingNew && selectedServerId == server.id
                                let isActive = server.id == appState.activeServerId
                                let protocolBadge: String? = (
                                    (isActive && appState.activeResolvedAPIMode == .clash)
                                    || (!isActive && server.apiMode == .clash)
                                ) ? "Clash" : nil

                                SettingsServerRowCard(
                                    server: server,
                                    isSelected: isSelected,
                                    isActive: isActive,
                                    activeColor: appState.menuBarIndicator.color,
                                    protocolBadge: protocolBadge,
                                    onSelect: {
                                        withAnimation(.snappy(duration: 0.2)) {
                                            selectForEditing(server.id)
                                        }
                                    },
                                    onSetActive: {
                                        appState.selectServer(id: server.id)
                                    },
                                    onDelete: {
                                        deleteServer(id: server.id)
                                    }
                                )
                                .draggable(server.id)
                                .dropDestination(for: String.self) { droppedIds, _ in
                                    guard let draggedId = droppedIds.first,
                                          let fromIndex = appState.servers.firstIndex(where: { $0.id == draggedId }),
                                          let toIndex = appState.servers.firstIndex(where: { $0.id == server.id }),
                                          fromIndex != toIndex else {
                                        return false
                                    }
                                    withAnimation(.snappy(duration: 0.22)) {
                                        appState.moveServers(
                                            from: IndexSet(integer: fromIndex),
                                            to: toIndex > fromIndex ? toIndex + 1 : toIndex
                                        )
                                    }
                                    return true
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if !isCreatingNew && selectedServerId != nil {
                        withAnimation(.snappy(duration: 0.2)) {
                            clearSelection()
                        }
                    }
                }

                Rectangle()
                    .fill(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
                    .frame(height: 0.75)

                // Sidebar Bottom Utility Bar
                HStack(spacing: 6) {
                    HoverIconButton(
                        systemImage: "trash",
                        size: 28,
                        iconSize: 11.5,
                        tint: (isCreatingNew || selectedServerId == nil) ? .secondary : .red,
                        helpText: L("删除选中实例", "Delete selected server")
                    ) {
                        deleteSelected()
                    }
                    .disabled(isCreatingNew || selectedServerId == nil)
                    .opacity((isCreatingNew || selectedServerId == nil) ? 0.45 : 1.0)

                    Spacer()

                    sidebarActionPill(
                        title: L("导入", "Import"),
                        icon: "square.and.arrow.down",
                        isHovered: $importHovered,
                        disabled: false,
                        action: importConfig
                    )

                    sidebarActionPill(
                        title: L("导出", "Export"),
                        icon: "square.and.arrow.up",
                        isHovered: $exportHovered,
                        disabled: appState.servers.isEmpty,
                        action: exportConfig
                    )
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
        }
    }

    private func sidebarActionPill(
        title: String,
        icon: String,
        isHovered: Binding<Bool>,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let isDark = colorScheme == .dark
        return Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
            }
            .foregroundStyle(disabled ? .tertiary : .primary)
            .padding(.horizontal, 9)
            .padding(.vertical, 5.5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isDark
                            ? Color.white.opacity(isHovered.wrappedValue && !disabled ? 0.13 : 0.07)
                            : Color.black.opacity(isHovered.wrappedValue && !disabled ? 0.08 : 0.04)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(TactilePillButtonStyle())
        .onHover { isHovered.wrappedValue = $0 }
        .disabled(disabled)
    }

    // MARK: - Detail Canvas

    @ViewBuilder
    private var detailPane: some View {
        if isCreatingNew || selectedServerId != nil {
            editorPane
        } else {
            emptyDetailPane
        }
    }

    private var emptyDetailPane: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(0.10))
                    .frame(width: 68, height: 68)
                Circle()
                    .strokeBorder(Color.accentColor.opacity(0.20), lineWidth: 0.75)
                    .frame(width: 68, height: 68)
                Image(systemName: "server.rack")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }

            VStack(spacing: 5) {
                Text(L("未选择远程实例", "No Server Selected"))
                    .font(.system(size: 15.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)

                Text(L("点击左侧列表中的实例即可进入编辑，或新增一个远程 sing-box 实例。", "Select a server from the list to edit it, or add a new remote sing-box server."))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2.5)
                    .frame(maxWidth: 300)
            }

            Button {
                withAnimation(.snappy(duration: 0.22)) {
                    startCreatingNew()
                }
            } label: {
                HStack(spacing: 5.5) {
                    Image(systemName: "plus.circle.fill")
                    Text(L("新增远程实例", "Add Remote Server"))
                }
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.accentColor.gradient)
                        .shadow(color: Color.accentColor.opacity(0.32), radius: 6, x: 0, y: 2)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(TactilePillButtonStyle())
            .padding(.top, 4)

            if let feedbackMessage {
                feedbackBanner(feedbackMessage)
                    .padding(.top, 4)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var editorPane: some View {
        let isDark = colorScheme == .dark
        let isCurrentActive = !isCreatingNew && selectedServerId != nil && selectedServerId == appState.activeServerId

        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                // Hero Header
                HStack(spacing: 12) {
                    IconSquircleBadge(
                        systemImage: isCreatingNew ? "plus.circle.fill" : "server.rack",
                        tint: isCurrentActive ? appState.menuBarIndicator.color : .accentColor,
                        size: 38,
                        iconSize: 17
                    )

                    VStack(alignment: .leading, spacing: 2.5) {
                        Text(isCreatingNew ? L("新增远程实例", "Add Remote Server") : L("编辑远程实例", "Edit Remote Server"))
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        Text(
                            normalizedEditURL.isEmpty
                                ? L("填写远程 sing-box 后端地址与认证密钥", "Enter the remote sing-box backend URL and optional Secret Key")
                                : ServerConfig.connectURLString(for: editURL)
                        )
                        .font(.system(size: 11.5, design: normalizedEditURL.isEmpty ? .default : .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    }

                    Spacer(minLength: 8)

                    if !isCreatingNew, let id = selectedServerId, id != appState.activeServerId {
                        Button {
                            appState.selectServer(id: id)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "bolt.fill")
                                    .font(.system(size: 10))
                                Text(L("设为当前实例", "Set Active"))
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            }
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(Color.accentColor.opacity(isDark ? 0.18 : 0.12))
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(Color.accentColor.opacity(0.30), lineWidth: 0.6)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(TactilePillButtonStyle())
                    } else if isCurrentActive {
                        HStack(spacing: 5) {
                            StatusDotView(color: appState.menuBarIndicator.color, size: 6.5)
                            Text(L("当前活跃", "Active"))
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(appState.menuBarIndicator.color)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(appState.menuBarIndicator.color.opacity(isDark ? 0.16 : 0.11))
                        )
                    }
                }

                // Card 1: Connection Credentials
                CardContainer(padding: 15, cornerRadius: 15) {
                    VStack(alignment: .leading, spacing: 13) {
                        apiModeSelector(isDark: isDark)

                        modernInputField(
                            title: L("实例名称", "Server Name"),
                            tag: L("选填", "Optional"),
                            icon: "tag.fill",
                            field: .name
                        ) {
                            TextField(
                                "",
                                text: $editName,
                                prompt: Text(verbatim: L("例如：家里软路由 / 东京 VPS", "e.g. Home Router / Tokyo VPS"))
                                    .foregroundStyle(Color(nsColor: .placeholderTextColor))
                            )
                            .labelsHidden()
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5))
                            .focused($focusedField, equals: .name)
                        }

                        modernInputField(
                            title: L("后端地址 URL", "Backend URL"),
                            tag: L("必填", "Required"),
                            tagTint: .accentColor,
                            icon: "network",
                            field: .url
                        ) {
                            TextField(
                                "",
                                text: $editURL,
                                prompt: Text(verbatim: L("例如：192.168.1.2:9090 或 https://box.example.com", "e.g. 192.168.1.2:9090 or https://box.example.com"))
                                    .foregroundStyle(Color(nsColor: .placeholderTextColor))
                            )
                            .labelsHidden()
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5, design: .monospaced))
                            .focused($focusedField, equals: .url)
                        }

                        modernInputField(
                            title: "Secret Key",
                            tag: L("选填", "Optional"),
                            icon: "key.fill",
                            field: .secret
                        ) {
                            HStack(spacing: 6) {
                                Group {
                                    if showSecret {
                                        TextField(
                                            "",
                                            text: $editSecret,
                                            prompt: Text(verbatim: "Authorization Bearer Secret")
                                                .foregroundStyle(Color(nsColor: .placeholderTextColor))
                                        )
                                    } else {
                                        SecureField(
                                            "",
                                            text: $editSecret,
                                            prompt: Text(verbatim: "Authorization Bearer Secret")
                                                .foregroundStyle(Color(nsColor: .placeholderTextColor))
                                        )
                                    }
                                }
                                .labelsHidden()
                                .textFieldStyle(.plain)
                                .font(.system(size: 12.5, design: .monospaced))
                                .focused($focusedField, equals: .secret)

                                HoverIconButton(
                                    systemImage: secretJustPasted ? "checkmark" : "doc.on.clipboard",
                                    size: 26,
                                    iconSize: 11,
                                    tint: secretJustPasted ? Color(red: 0.18, green: 0.80, blue: 0.44) : .secondary,
                                    helpText: L("从剪贴板粘贴 Secret Key", "Paste Secret Key from clipboard")
                                ) {
                                    if let pasted = NSPasteboard.general.string(forType: .string) {
                                        editSecret = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
                                        withAnimation(.snappy(duration: 0.2)) {
                                            secretJustPasted = true
                                        }
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
                                            withAnimation(.easeOut(duration: 0.2)) {
                                                secretJustPasted = false
                                            }
                                        }
                                    }
                                }

                                HoverIconButton(
                                    systemImage: showSecret ? "eye.slash" : "eye",
                                    size: 26,
                                    iconSize: 11,
                                    tint: .secondary,
                                    helpText: showSecret ? L("隐藏密钥", "Hide key") : L("显示密钥", "Show key")
                                ) {
                                    showSecret.toggle()
                                }
                            }
                        }
                    }
                }

                // Card 2: Security Option
                CardContainer(padding: 14, cornerRadius: 15) {
                    HStack(spacing: 12) {
                        IconSquircleBadge(
                            systemImage: "lock.shield.fill",
                            tint: .orange,
                            size: 32,
                            iconSize: 14
                        )

                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(L("允许不安全 / 自签 TLS 证书", "Allow Self-Signed / Insecure TLS Certificates"))
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            Text(L("仅在使用自签证书的 HTTPS 反代后端时开启；默认关闭以严格校验证书。", "Enable only for HTTPS backends using self-signed certificates; disabled by default."))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 8)

                        Toggle("", isOn: $editAllowInsecureTLS)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                }

                testStatusView

                if let feedbackMessage {
                    feedbackBanner(feedbackMessage)
                }

                // Action Row
                HStack(spacing: 10) {
                    Button {
                        runConnectionTest()
                    } label: {
                        HStack(spacing: 6) {
                            if testState == .testing {
                                ProgressView()
                                    .controlSize(.mini)
                            } else {
                                Image(systemName: "bolt.horizontal.fill")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                            Text(L("测试连接", "Test Connection"))
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(
                                    isDark
                                        ? Color.white.opacity(testHovered ? 0.14 : 0.08)
                                        : Color.white.opacity(testHovered ? 0.92 : 0.72)
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(
                                    Color.accentColor.opacity(testHovered ? 0.42 : 0.22),
                                    lineWidth: 0.65
                                )
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(TactilePillButtonStyle())
                    .onHover { testHovered = $0 }
                    .disabled(normalizedEditURL.isEmpty || testState == .testing)
                    .opacity(normalizedEditURL.isEmpty ? 0.5 : 1.0)

                    Spacer()

                    if isCreatingNew && !appState.servers.isEmpty {
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                clearSelection()
                            }
                        } label: {
                            Text(L("取消", "Cancel"))
                                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(TactilePillButtonStyle())
                    }

                    Button {
                        saveCurrentForm()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: isCreatingNew ? "plus.circle.fill" : "checkmark.circle.fill")
                                .font(.system(size: 12))
                            Text(isCreatingNew ? L("添加并保存", "Add & Save") : L("保存修改", "Save Changes"))
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.accentColor.gradient)
                                .shadow(
                                    color: normalizedEditURL.isEmpty ? .clear : Color.accentColor.opacity(0.32),
                                    radius: 6,
                                    x: 0,
                                    y: 2
                                )
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(TactilePillButtonStyle())
                    .disabled(normalizedEditURL.isEmpty)
                    .opacity(normalizedEditURL.isEmpty ? 0.45 : 1.0)
                }
                .padding(.top, 2)
            }
            .padding(22)
        }
    }

    private func apiModeSelector(isDark: Bool) -> some View {
        let trackFill: Color = isDark ? Color.black.opacity(0.28) : Color.black.opacity(0.05)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(L("接口模式", "API Mode"))
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                PillBadge(
                    text: L("支持 sing-box / Clash", "sing-box & Clash"),
                    tint: .secondary
                )
            }

            HStack(spacing: 3) {
                ForEach(ServerAPIMode.allCases) { mode in
                    apiModeOptionButton(mode, isDark: isDark)
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(trackFill))
        }
    }

    private func apiModeOptionButton(_ mode: ServerAPIMode, isDark: Bool) -> some View {
        let isSelected = editAPIMode == mode
        let weight: Font.Weight = isSelected ? .semibold : .medium
        let pillFill: Color = isDark ? Color.white.opacity(0.16) : Color.white.opacity(0.92)
        let pillStroke: Color = Color.white.opacity(isDark ? 0.20 : 0.85)
        let pillShadow: Color = Color.black.opacity(isDark ? 0.22 : 0.07)

        return Button {
            withAnimation(.snappy(duration: 0.2)) {
                editAPIMode = mode
            }
        } label: {
            Text(mode.displayTitle)
                .font(.system(size: 11.5, weight: weight, design: .rounded))
                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5.5)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                            .fill(pillFill)
                            .overlay(
                                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                    .strokeBorder(pillStroke, lineWidth: 0.5)
                            )
                            .shadow(color: pillShadow, radius: 2.5, x: 0, y: 1)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func modernInputField<Content: View>(
        title: String,
        tag: String,
        tagTint: Color = .secondary,
        icon: String,
        field: FormField,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isDark = colorScheme == .dark
        let isFocused = focusedField == field

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                PillBadge(text: tag, tint: tagTint)
            }

            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(isFocused ? Color.accentColor : .secondary)
                    .frame(width: 16)

                content()
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isDark ? Color.black.opacity(0.28) : Color.black.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isFocused
                            ? Color.accentColor.opacity(0.75)
                            : (isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.08)),
                        lineWidth: isFocused ? 1.2 : 0.6
                    )
            )
            .shadow(
                color: isFocused ? Color.accentColor.opacity(0.16) : .clear,
                radius: 4,
                x: 0,
                y: 0
            )
        }
    }

    private func feedbackBanner(_ message: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(Color(red: 0.18, green: 0.80, blue: 0.44))
            Text(message)
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .background(
            Capsule(style: .continuous)
                .fill(Color(red: 0.18, green: 0.80, blue: 0.44).opacity(0.10))
        )
    }

    @ViewBuilder
    private var testStatusView: some View {
        switch testState {
        case .idle:
            EmptyView()
        case .testing:
            CardContainer(padding: 11, cornerRadius: 12, tint: .accentColor) {
                HStack(spacing: 9) {
                    ProgressView()
                        .controlSize(.small)
                    Text(L("正在测试连接 \(ServerConfig.connectURLString(for: editURL))…", "Testing connection to \(ServerConfig.connectURLString(for: editURL))…"))
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
        case .success(let message):
            let green = Color(red: 0.18, green: 0.80, blue: 0.44)
            CardContainer(padding: 11, cornerRadius: 12, tint: green) {
                HStack(spacing: 9) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(green)
                    Text(message)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                    Spacer()
                }
            }
        case .failure(let message):
            CardContainer(padding: 11, cornerRadius: 12, tint: .red) {
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.red)
                    Text(message)
                        .font(.system(size: 12, weight: .medium))
                        .textSelection(.enabled)
                    Spacer()
                }
            }
        }
    }

    // MARK: - Form Actions & State Helpers

    private var normalizedEditURL: String {
        ServerConfig.normalizeURL(editURL)
    }

    private func clearSelection(keepFeedback: Bool = false) {
        testTask?.cancel()
        isCreatingNew = false
        selectedServerId = nil
        editName = ""
        editURL = ""
        editSecret = ""
        editAPIMode = .auto
        editAllowInsecureTLS = false
        showSecret = false
        secretJustPasted = false
        testState = .idle
        focusedField = nil
        if !keepFeedback {
            feedbackMessage = nil
        }
    }

    private func startCreatingNew() {
        testTask?.cancel()
        isCreatingNew = true
        selectedServerId = nil
        editName = ""
        editURL = ""
        editSecret = ""
        editAPIMode = .auto
        editAllowInsecureTLS = false
        showSecret = false
        secretJustPasted = false
        testState = .idle
        feedbackMessage = nil
    }

    private func selectForEditing(_ id: String?) {
        testTask?.cancel()
        testState = .idle
        feedbackMessage = nil
        secretJustPasted = false
        guard let id, let server = appState.servers.first(where: { $0.id == id }) else {
            if appState.servers.isEmpty {
                startCreatingNew()
            } else {
                clearSelection()
            }
            return
        }
        isCreatingNew = false
        selectedServerId = server.id
        editName = server.name
        editURL = server.url
        editSecret = server.secret
        editAPIMode = server.apiMode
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
            allowInsecureTLS: editAllowInsecureTLS,
            apiMode: editAPIMode
        )
        let wasCreating = isCreatingNew
        appState.upsertServer(config, makeActiveIfFirst: true)
        selectForEditing(config.id)
        feedbackMessage = wasCreating
            ? L("已添加远程实例「\(config.displayName)」", "Added remote server \"\(config.displayName)\"")
            : L("已保存修改", "Changes saved")
    }

    private func deleteSelected() {
        guard let id = selectedServerId else { return }
        deleteServer(id: id)
    }

    private func deleteServer(id: String) {
        let wasSelected = (selectedServerId == id)
        appState.deleteServer(id: id)
        if appState.servers.isEmpty {
            startCreatingNew()
        } else if wasSelected {
            clearSelection()
        }
    }

    private func runConnectionTest() {
        guard !normalizedEditURL.isEmpty else { return }
        testTask?.cancel()
        let probe = ServerConfig(
            name: editName,
            url: normalizedEditURL,
            secret: editSecret,
            allowInsecureTLS: editAllowInsecureTLS,
            apiMode: editAPIMode
        )
        testState = .testing
        testTask = Task {
            do {
                let (resolvedMode, version, status) = try await BackendDetector.testConnection(server: probe, timeoutSeconds: 8)
                guard !Task.isCancelled else { return }
                let verLabel = version.version.isEmpty ? "" : "v\(version.version) · "
                testState = .success(L(
                    "连接成功（\(resolvedMode.displayTitle) · \(verLabel)状态：\(status.status.displayTitle)）",
                    "Connected (\(resolvedMode.displayTitle) · \(verLabel)Status: \(status.status.displayTitle))"
                ))
            } catch {
                guard !Task.isCancelled else { return }
                testState = .failure(L("连接失败：\(error.localizedDescription)", "Connection failed: \(error.localizedDescription)"))
            }
        }
    }

    private func exportConfig() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "singbox-servers.json"
        panel.title = L("导出远程实例配置", "Export Remote Servers")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try appState.exportServersData()
            try data.write(to: url, options: [.atomic])
            feedbackMessage = L(
                "已导出 \(appState.servers.count) 个实例到 \(url.lastPathComponent)",
                "Exported \(appState.servers.count) server(s) to \(url.lastPathComponent)"
            )
        } catch {
            feedbackMessage = L("导出失败：\(error.localizedDescription)", "Export failed: \(error.localizedDescription)")
        }
    }

    private func importConfig() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.title = L("导入远程实例配置", "Import Remote Servers")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let count = try appState.importServersData(data)
            feedbackMessage = L("成功导入 \(count) 个远程实例配置", "Imported \(count) remote server(s)")
            clearSelection(keepFeedback: true)
        } catch {
            feedbackMessage = L("导入失败：\(error.localizedDescription)", "Import failed: \(error.localizedDescription)")
        }
    }
}

// MARK: - Sidebar Server Glass Card

private struct SettingsServerRowCard: View {
    let server: ServerConfig
    let isSelected: Bool
    let isActive: Bool
    let activeColor: Color
    let protocolBadge: String?
    let onSelect: () -> Void
    let onSetActive: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark

        Button(action: onSelect) {
            HStack(spacing: 10) {
                StatusDotView(
                    color: isActive ? activeColor : Color.secondary.opacity(0.35),
                    size: 7.5,
                    glowing: isActive
                )

                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 5) {
                        Text(server.displayName)
                            .font(.system(size: 12.5, weight: isSelected || isActive ? .semibold : .medium, design: .rounded))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        if isActive {
                            PillBadge(text: L("当前", "Active"), tint: activeColor)
                        }
                        if let protocolBadge {
                            PillBadge(text: protocolBadge, tint: .cyan)
                        }
                    }

                    Text(server.url)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 2)

                Image(systemName: "chevron.right")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(isHovered ? 0.85 : 0.35))
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9.5)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(cardBackground(isDark: isDark))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        cardBorder(isDark: isDark),
                        lineWidth: isSelected ? 1.1 : 0.6
                    )
            )
            .shadow(
                color: isSelected ? Color.accentColor.opacity(isDark ? 0.16 : 0.09) : .clear,
                radius: 4,
                x: 0,
                y: 1.5
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(TactilePillButtonStyle())
        .onHover { isHovered = $0 }
        .contextMenu {
            if !isActive {
                Button(L("设为当前实例", "Set as Active")) {
                    onSetActive()
                }
            }
            Button(L("编辑实例", "Edit Server")) {
                onSelect()
            }
            Divider()
            Button(L("删除实例", "Delete Server"), role: .destructive) {
                onDelete()
            }
        }
    }

    private func cardBackground(isDark: Bool) -> AnyShapeStyle {
        if isSelected {
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        Color.accentColor.opacity(isDark ? 0.25 : 0.16),
                        Color.accentColor.opacity(isDark ? 0.12 : 0.08),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }
        if isHovered {
            return AnyShapeStyle(isDark ? Color.white.opacity(0.09) : Color.white.opacity(0.68))
        }
        return AnyShapeStyle(isDark ? Color.white.opacity(0.045) : Color.white.opacity(0.45))
    }

    private func cardBorder(isDark: Bool) -> Color {
        if isSelected {
            return Color.accentColor.opacity(0.70)
        }
        if isHovered {
            return isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.10)
        }
        return isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.05)
    }
}

// MARK: - Modern Bento General Settings View

private struct GeneralSettingsView: View {
    @Bindable var appState: AppState

    @State private var copiedPath = false
    @State private var copiedVersion = false
    @State private var revealHovered = false
    @Environment(\.colorScheme) private var colorScheme

    private var configPath: String {
        ServerStore.defaultFileURL.path
    }

    private var appVersion: AppVersion {
        AppVersion.current
    }

    var body: some View {
        let isDark = colorScheme == .dark

        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 13) {
                languagePreferenceCard(isDark: isDark)

                // Menu Bar Display Card
                CardContainer(padding: 15, cornerRadius: 15) {
                    HStack(spacing: 12) {
                        IconSquircleBadge(
                            systemImage: "menubar.rectangle",
                            tint: Color(red: 0.22, green: 0.60, blue: 1.0),
                            size: 34,
                            iconSize: 15
                        )

                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(L("隐藏速度", "Hide Menu Bar Speed"))
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                            Text(L("开启后顶部菜单栏仅显示状态图标，不再显示实时上下行速度。", "Show only the status icon in the menu bar without live uplink/downlink speeds."))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 10)

                        Toggle("", isOn: Binding(
                            get: { appState.hideMenuBarSpeed },
                            set: { appState.setHideMenuBarSpeed($0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                }

                // Launch at Login Card
                CardContainer(padding: 15, cornerRadius: 15) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            IconSquircleBadge(
                                systemImage: "power.circle.fill",
                                tint: Color(red: 0.16, green: 0.80, blue: 0.50),
                                size: 34,
                                iconSize: 15
                            )

                            VStack(alignment: .leading, spacing: 2.5) {
                                Text(L("开机自动启动", "Launch at Login"))
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                Text(L("登录 macOS 时自动在顶部菜单栏启动 SingBox Widget。", "Automatically launch SingBox Widget in the menu bar when signing in to macOS."))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }

                            Spacer(minLength: 10)

                            Toggle("", isOn: Binding(
                                get: { appState.launchAtLogin },
                                set: { appState.setLaunchAtLogin($0) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                        }

                        if LaunchAtLoginManager.shared.requiresApproval {
                            HStack(spacing: 7) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.orange)
                                Text(L(
                                    "请在「系统设置 → 通用 → 登录项」中允许 SingBox Widget 在后台运行。",
                                    "Allow SingBox Widget in System Settings → General → Login Items."
                                ))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.orange)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(Color.orange.opacity(0.12))
                            )
                        }
                    }
                }

                // Deprecated Warnings Notification Card
                CardContainer(padding: 15, cornerRadius: 15) {
                    HStack(spacing: 12) {
                        IconSquircleBadge(
                            systemImage: "exclamationmark.triangle.fill",
                            tint: Color(red: 0.98, green: 0.65, blue: 0.16),
                            size: 34,
                            iconSize: 15
                        )

                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(L("废弃配置警告提醒", "Deprecated Config Warnings"))
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                            Text(L("开启后当远程 sing-box 使用即将废弃的配置项时，在弹窗顶部展示迁移提醒。", "Show a banner in the popover when the remote sing-box uses deprecated options."))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 10)

                        Toggle("", isOn: Binding(
                            get: { !appState.disableDeprecatedWarnings },
                            set: { appState.setDisableDeprecatedWarnings(!$0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                }

                // Local Config Storage Card
                CardContainer(padding: 15, cornerRadius: 15) {
                    VStack(alignment: .leading, spacing: 11) {
                        HStack(spacing: 12) {
                            IconSquircleBadge(
                                systemImage: "lock.doc.fill",
                                tint: .purple,
                                size: 34,
                                iconSize: 15
                            )

                            VStack(alignment: .leading, spacing: 2.5) {
                                Text(L("本地配置存储", "Local Configuration"))
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                Text(L("所有远程实例与 Secret Key 均以 0600 权限（仅当前用户可读）保存在本地。", "All remote servers and Secret Keys are stored locally with 0600 permissions (current user only)."))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()
                        }

                        HStack(spacing: 8) {
                            Text(configPath)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            HoverIconButton(
                                systemImage: copiedPath ? "checkmark" : "doc.on.doc",
                                size: 26,
                                iconSize: 11,
                                tint: copiedPath ? Color(red: 0.18, green: 0.80, blue: 0.44) : .secondary,
                                helpText: L("复制配置文件路径", "Copy configuration file path")
                            ) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(configPath, forType: .string)
                                withAnimation(.snappy(duration: 0.2)) {
                                    copiedPath = true
                                }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
                                    withAnimation(.easeOut(duration: 0.2)) {
                                        copiedPath = false
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7.5)
                        .background(
                            RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                                .fill(isDark ? Color.black.opacity(0.24) : Color.black.opacity(0.045))
                        )

                        Button {
                            let url = ServerStore().fileURL
                            if FileManager.default.fileExists(atPath: url.path) {
                                NSWorkspace.shared.activateFileViewerSelecting([url])
                            } else {
                                let dir = url.deletingLastPathComponent()
                                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                                NSWorkspace.shared.open(dir)
                            }
                        } label: {
                            HStack(spacing: 5.5) {
                                Image(systemName: "folder.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color.accentColor)
                                Text(L("在访达中显示配置文件", "Reveal Config File in Finder"))
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6.5)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(
                                        isDark
                                            ? Color.white.opacity(revealHovered ? 0.14 : 0.08)
                                            : Color.white.opacity(revealHovered ? 0.92 : 0.72)
                                    )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(
                                        isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.08),
                                        lineWidth: 0.55
                                    )
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(TactilePillButtonStyle())
                        .onHover { revealHovered = $0 }
                    }
                }

                // About Card
                CardContainer(padding: 15, cornerRadius: 15, tint: .accentColor) {
                    HStack(spacing: 12) {
                        IconSquircleBadge(
                            systemImage: "shippingbox.fill",
                            tint: .accentColor,
                            size: 38,
                            iconSize: 17
                        )

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text("SingBox Widget")
                                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                PillBadge(text: appVersion.shortDisplay, tint: .accentColor)
                                PillBadge(text: "Build \(appVersion.buildNumber)", tint: .secondary)
                            }
                            Text(L(
                                "原生 SwiftUI 菜单栏控制台 · sing-box daemon.StartedService (gRPC-Web)",
                                "Native SwiftUI Menu Bar Controller · sing-box daemon.StartedService (gRPC-Web)"
                            ))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        HoverIconButton(
                            systemImage: copiedVersion ? "checkmark" : "doc.on.doc",
                            size: 28,
                            iconSize: 11.5,
                            tint: copiedVersion ? Color(red: 0.18, green: 0.80, blue: 0.44) : .secondary,
                            helpText: L("复制版本与系统信息", "Copy version & system info")
                        ) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(appVersion.diagnosticSummary, forType: .string)
                            withAnimation(.snappy(duration: 0.2)) {
                                copiedVersion = true
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
                                withAnimation(.easeOut(duration: 0.2)) {
                                    copiedVersion = false
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: 620)
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .frame(maxWidth: .infinity)
        }
    }

    private func languagePreferenceCard(isDark: Bool) -> some View {
        let groupFill: Color = isDark ? Color.black.opacity(0.24) : Color.black.opacity(0.055)

        return CardContainer(padding: 15, cornerRadius: 15) {
            HStack(spacing: 12) {
                IconSquircleBadge(
                    systemImage: "globe",
                    tint: Color(red: 0.35, green: 0.45, blue: 0.98),
                    size: 34,
                    iconSize: 15
                )

                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 6) {
                        Text(L("界面语言", "Language"))
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                        if appState.languagePreference == .system {
                            PillBadge(text: appState.resolvedLanguage.nativeName, tint: .secondary)
                        }
                    }
                    Text(L("默认跟随系统语言；若系统非中英文则自动使用英文。", "Follows system language by default; uses English for other languages."))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 10)

                HStack(spacing: 3) {
                    ForEach(AppLanguagePreference.allCases) { option in
                        languageOptionButton(option, isDark: isDark)
                    }
                }
                .padding(3)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(groupFill))
            }
        }
    }

    private func languageOptionButton(_ option: AppLanguagePreference, isDark: Bool) -> some View {
        let isSelected = appState.languagePreference == option
        let weight: Font.Weight = isSelected ? .semibold : .medium
        let pillFill: Color = isDark ? Color.white.opacity(0.16) : Color.white.opacity(0.92)
        let pillStroke: Color = Color.white.opacity(isDark ? 0.20 : 0.85)
        let pillShadow: Color = Color.black.opacity(isDark ? 0.22 : 0.07)

        return Button {
            withAnimation(.snappy(duration: 0.2)) {
                appState.setLanguagePreference(option)
            }
        } label: {
            Text(option.displayTitle)
                .font(.system(size: 11.5, weight: weight, design: .rounded))
                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                .padding(.horizontal, 9.5)
                .padding(.vertical, 5)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                            .fill(pillFill)
                            .overlay(
                                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                    .strokeBorder(pillStroke, lineWidth: 0.5)
                            )
                            .shadow(color: pillShadow, radius: 2.5, x: 0, y: 1)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
