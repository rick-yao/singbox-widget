import AppKit
import SwiftUI

struct PopoverRootView: View {
    static let panelHeight: CGFloat = 564

    static func panelWidth(for language: ResolvedLanguage) -> CGFloat {
        switch language {
        case .zhHans:
            return 424
        case .english:
            return 464
        }
    }

    static func panelSize(for language: ResolvedLanguage) -> NSSize {
        NSSize(width: panelWidth(for: language), height: panelHeight)
    }

    @Bindable var appState: AppState
    let onOpenSettings: () -> Void
    let onQuit: () -> Void

    @Namespace private var tabNamespace
    @State private var serverSelectorHovered = false
    @State private var quitHovered = false
    @State private var showingDeprecatedWarnings = false
    @State private var warningsBannerHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark

        ZStack {
            VibrantPanelBackdrop()

            // Subtle atmospheric top aura tinted by live connection state
            RadialGradient(
                colors: [
                    appState.menuBarIndicator.color.opacity(isDark ? 0.16 : 0.10),
                    Color.accentColor.opacity(isDark ? 0.06 : 0.04),
                    Color.clear,
                ],
                center: .topLeading,
                startRadius: 12,
                endRadius: 300
            )
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                headerBar

                if let toast = appState.toastError {
                    toastBanner(toast)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                if !showingDeprecatedWarnings && !appState.visibleDeprecatedWarnings.isEmpty {
                    deprecatedWarningsBanner(appState.visibleDeprecatedWarnings)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                if appState.activeServer != nil && !showingDeprecatedWarnings {
                    tabSelector
                        .padding(.horizontal, 14)
                        .padding(.bottom, 6)
                }

                mainContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                footerBar
            }
            .id(appState.resolvedLanguage)
        }
        .environment(\.appLanguage, appState.resolvedLanguage)
        .environment(\.locale, appState.resolvedLanguage.locale)
        .frame(width: Self.panelWidth(for: appState.resolvedLanguage), height: Self.panelHeight)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: isDark
                            ? [Color.white.opacity(0.26), Color.white.opacity(0.07)]
                            : [Color.white.opacity(0.85), Color.black.opacity(0.10)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
        )
    }

    // MARK: - Control Center Hero Header

    private var headerBar: some View {
        let isDark = colorScheme == .dark
        let indicator = appState.menuBarIndicator

        return HStack(spacing: 10) {
            Menu {
                if appState.servers.isEmpty {
                    Text(L("尚未添加远程实例", "No remote servers yet"))
                } else {
                    ForEach(appState.servers) { server in
                        Button {
                            appState.selectServer(id: server.id)
                        } label: {
                            HStack {
                                Text(server.displayName)
                                if server.id == appState.activeServerId {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
                Divider()
                Button(L("管理远程实例…", "Manage Remote Servers…")) {
                    onOpenSettings()
                }
            } label: {
                HStack(spacing: 9) {
                    ZStack(alignment: .bottomTrailing) {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        indicator.color.opacity(isDark ? 0.30 : 0.22),
                                        Color.accentColor.opacity(isDark ? 0.22 : 0.14),
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 32, height: 32)
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(Color.white.opacity(isDark ? 0.20 : 0.6), lineWidth: 0.5)
                            )

                        Image(systemName: "shippingbox.fill")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [.primary, .primary.opacity(0.75)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 32, height: 32)

                        Circle()
                            .fill(indicator.color)
                            .frame(width: 8, height: 8)
                            .overlay(
                                Circle()
                                    .strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5)
                            )
                            .offset(x: 2, y: 2)
                    }

                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 4) {
                            Text(appState.activeServer?.displayName ?? L("未配置实例", "No Server"))
                                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.secondary)
                        }

                        Text(headerSubtitle)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .padding(.leading, 6)
                .padding(.trailing, 10)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            isDark
                                ? Color.white.opacity(serverSelectorHovered ? 0.11 : 0.055)
                                : Color.black.opacity(serverSelectorHovered ? 0.07 : 0.035)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            Color.white.opacity(isDark ? (serverSelectorHovered ? 0.18 : 0.08) : 0.5),
                            lineWidth: 0.5
                        )
                )
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .fixedSize(horizontal: false, vertical: true)
            .onHover { serverSelectorHovered = $0 }

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                if appState.activeServer != nil {
                    let isConnecting: Bool = {
                        if case .connecting = appState.connectionPhase { return true }
                        return false
                    }()
                    HoverIconButton(
                        systemImage: "arrow.clockwise",
                        size: 30,
                        iconSize: 12.5,
                        isSpinning: isConnecting,
                        helpText: L("重新连接当前实例", "Reconnect current server")
                    ) {
                        appState.reconnectNow()
                    }
                }

                HoverIconButton(
                    systemImage: "slider.horizontal.3",
                    size: 30,
                    iconSize: 12.5,
                    helpText: L("实例与偏好设置", "Settings"),
                    action: onOpenSettings
                )
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    private var headerSubtitle: String {
        guard let server = appState.activeServer else {
            return L("点击添加远程 sing-box", "Click to add a remote sing-box")
        }
        if let version = appState.serverVersion, !version.version.isEmpty {
            return "\(appState.menuBarIndicator.title) · v\(version.version)"
        }
        return "\(appState.menuBarIndicator.title) · \(server.url)"
    }

    // MARK: - Sliding Glass Capsule Tab Bar

    private var tabSelector: some View {
        let isDark = colorScheme == .dark
        let barFill: Color = isDark ? Color.black.opacity(0.26) : Color.black.opacity(0.055)
        let barStroke: Color = isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.05)

        return ProportionalTabBarLayout(spacing: 2) {
            ForEach(appState.availableTabs) { tab in
                tabSelectorButton(tab, isDark: isDark)
            }
        }
        .padding(3.5)
        .background(
            RoundedRectangle(cornerRadius: 11.5, style: .continuous)
                .fill(barFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11.5, style: .continuous)
                .strokeBorder(barStroke, lineWidth: 0.5)
        )
    }

    @ViewBuilder
    private func tabLabelContent(_ tab: PopoverTab, weight: Font.Weight) -> some View {
        HStack(spacing: 3) {
            Image(systemName: tab.systemImage)
                .font(.system(size: 10, weight: weight))
            Text(tab.title)
                .font(.system(size: 11, weight: weight, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
    }

    private func tabSelectorButton(_ tab: PopoverTab, isDark: Bool) -> some View {
        let isSelected = appState.selectedTab == tab
        let weight: Font.Weight = isSelected ? .semibold : .medium
        let pillFill: Color = isDark ? Color.white.opacity(0.15) : Color.white.opacity(0.92)
        let pillStroke: Color = Color.white.opacity(isDark ? 0.22 : 0.9)
        let pillShadow: Color = Color.black.opacity(isDark ? 0.28 : 0.08)

        return Button {
            withAnimation(.snappy(duration: 0.25, extraBounce: 0.05)) {
                appState.selectedTab = tab
            }
        } label: {
            ZStack {
                // Constant semibold footprint so tab widths never jitter during selection animation.
                tabLabelContent(tab, weight: .semibold)
                    .hidden()
                    .accessibilityHidden(true)

                tabLabelContent(tab, weight: weight)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .padding(.horizontal, 4)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                        .fill(pillFill)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                .strokeBorder(pillStroke, lineWidth: 0.5)
                        )
                        .shadow(color: pillShadow, radius: 4, x: 0, y: 1.5)
                        .matchedGeometryEffect(id: "activeTabPill", in: tabNamespace)
                }
            }
            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Deprecated Warnings Banner

    private func deprecatedWarningsBanner(_ warnings: [DaemonDeprecatedWarning]) -> some View {
        let hasImpending = warnings.contains(where: \.impending)
        let tint: Color = hasImpending ? Color(red: 0.96, green: 0.30, blue: 0.32) : Color(red: 0.98, green: 0.65, blue: 0.16)

        return HStack(spacing: 8) {
            Button {
                withAnimation(.snappy(duration: 0.22)) {
                    showingDeprecatedWarnings = true
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(tint)

                    Text(L("发现 \(warnings.count) 条废弃配置警告", "\(warnings.count) deprecated config warning\(warnings.count == 1 ? "" : "s")"))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if hasImpending {
                        PillBadge(text: L("即将移除", "Impending"), tint: .red)
                    }

                    Spacer(minLength: 4)

                    Text(L("查看", "View"))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(tint)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(tint)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    appState.dismissDeprecatedWarningsForSession()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L("本次暂不提示", "Dismiss for this session"))
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7.5)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(tint.opacity(warningsBannerHovered ? 0.22 : 0.14))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(tint.opacity(warningsBannerHovered ? 0.45 : 0.30), lineWidth: 0.65)
        )
        .onHover { warningsBannerHovered = $0 }
    }

    // MARK: - Toast Alert

    private func toastBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.orange)
            Text(message)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(2)
            Spacer(minLength: 4)
            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    appState.dismissToast()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.orange.opacity(0.16))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.32), lineWidth: 0.6)
        )
    }

    // MARK: - Main Content & Empty/Error States

    @ViewBuilder
    private var mainContent: some View {
        if appState.activeServer == nil {
            noServerView
        } else if case .error(let message, _) = appState.connectionPhase {
            errorStateView(message: message)
        } else if case .connecting = appState.connectionPhase, appState.serviceStatus == nil {
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.regular)
                Text(L("正在连接 \(appState.activeServer?.displayName ?? "")…", "Connecting to \(appState.activeServer?.displayName ?? "")…"))
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !appState.isServiceStarted {
            serviceNotStartedView
        } else if showingDeprecatedWarnings {
            DeprecatedWarningsDetailView(
                warnings: appState.deprecatedWarnings,
                onBack: {
                    withAnimation(.snappy(duration: 0.22)) {
                        showingDeprecatedWarnings = false
                    }
                },
                onDismissSession: {
                    withAnimation(.snappy(duration: 0.22)) {
                        appState.dismissDeprecatedWarningsForSession()
                        showingDeprecatedWarnings = false
                    }
                },
                onDisableForever: {
                    withAnimation(.snappy(duration: 0.22)) {
                        appState.setDisableDeprecatedWarnings(true)
                        showingDeprecatedWarnings = false
                    }
                }
            )
        } else {
            switch appState.selectedTab {
            case .overview:
                OverviewTabView(appState: appState)
            case .groups:
                GroupsTabView(appState: appState)
            case .connections:
                ConnectionsTabView(appState: appState)
            case .logs:
                LogsTabView(appState: appState)
            case .tools:
                ToolsTabView(appState: appState)
            case .tailscale:
                TailscaleTabView(appState: appState)
            }
        }
    }

    private var noServerView: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(0.12))
                    .frame(width: 62, height: 62)
                Image(systemName: "server.rack")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
            Text(L("添加远程 sing-box 实例", "Add a Remote sing-box Server"))
                .font(.system(size: 14.5, weight: .semibold, design: .rounded))
            Text(L(
                "配置远程后端地址与 Secret Key，即可在顶部菜单栏实时监控流量、测速切换节点与管理 Tailscale。",
                "Configure a remote backend URL and Secret Key to monitor traffic, switch outbounds, and manage Tailscale from your menu bar."
            ))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .padding(.horizontal, 34)
            Button {
                onOpenSettings()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus.circle.fill")
                    Text(L("立即配置实例", "Configure Server"))
                }
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.accentColor.gradient)
                )
            }
            .buttonStyle(TactilePillButtonStyle())
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorStateView(message: String) -> some View {
        VStack(spacing: 13) {
            ZStack {
                Circle()
                    .fill(Color.red.opacity(0.14))
                    .frame(width: 58, height: 58)
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.red)
            }
            Text(L("无法连接到远程实例", "Unable to Connect to Server"))
                .font(.system(size: 14, weight: .semibold, design: .rounded))
            Text(message)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .padding(.horizontal, 28)
            HStack(spacing: 10) {
                Button {
                    appState.reconnectNow()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                        Text(L("立即重试", "Retry"))
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Capsule(style: .continuous).fill(Color.accentColor.gradient))
                }
                .buttonStyle(TactilePillButtonStyle())

                Button {
                    onOpenSettings()
                } label: {
                    Text(L("检查配置", "Settings"))
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(TactilePillButtonStyle())
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var serviceNotStartedView: some View {
        let statusType = appState.serviceStatus?.status ?? .idle
        let errMsg = appState.serviceStatus?.errorMessage ?? ""
        let tint: Color = statusType == .fatal ? .red : .secondary

        return VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.14))
                    .frame(width: 56, height: 56)
                Image(systemName: statusType == .fatal ? "exclamationmark.octagon.fill" : "pause.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(tint)
            }
            Text(L("sing-box 服务\(statusType.displayTitle)", "sing-box Service \(statusType.displayTitle)"))
                .font(.system(size: 14, weight: .semibold, design: .rounded))
            if !errMsg.isEmpty {
                Text(errMsg)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 26)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Minimal Floating Footer

    private var footerBar: some View {
        HStack(spacing: 8) {
            if let server = appState.activeServer {
                Image(systemName: "link")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
                Text(server.url)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else {
                Text("SingBox Widget \(AppVersion.current.shortDisplay)")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button(action: onQuit) {
                HStack(spacing: 3.5) {
                    Image(systemName: "power")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text(L("退出", "Quit"))
                        .font(.system(size: 10.5, weight: .medium))
                }
                .foregroundStyle(quitHovered ? Color.red : Color.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(quitHovered ? Color.red.opacity(0.14) : Color.primary.opacity(0.05))
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(TactilePillButtonStyle())
            .onHover { quitHovered = $0 }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

// MARK: - Deprecated Warnings Detail Sheet

private struct DeprecatedWarningsDetailView: View {
    let warnings: [DaemonDeprecatedWarning]
    let onBack: () -> Void
    let onDismissSession: () -> Void
    let onDisableForever: () -> Void

    @State private var backHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark

        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button(action: onBack) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10.5, weight: .bold))
                        Text(L("返回", "Back"))
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(
                                isDark
                                    ? Color.white.opacity(backHovered ? 0.14 : 0.07)
                                    : Color.black.opacity(backHovered ? 0.08 : 0.04)
                            )
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(TactilePillButtonStyle())
                .onHover { backHovered = $0 }

                Spacer()

                Text(L("废弃配置警告", "Deprecated Config Warnings"))
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))

                PillBadge(text: "\(warnings.count)", tint: .orange)
            }
            .padding(.horizontal, 14)
            .padding(.top, 2)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(warnings) { warning in
                        let tint: Color = warning.impending
                            ? Color(red: 0.96, green: 0.30, blue: 0.32)
                            : Color(red: 0.98, green: 0.65, blue: 0.16)

                        CardContainer(padding: 12, cornerRadius: 13, tint: tint) {
                            VStack(alignment: .leading, spacing: 7) {
                                HStack(spacing: 6) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(tint)

                                    if warning.impending {
                                        PillBadge(text: L("即将移除", "Impending"), tint: .red)
                                    }

                                    if !warning.deprecatedVersion.isEmpty || !warning.scheduledVersion.isEmpty {
                                        let verText = [warning.deprecatedVersion, warning.scheduledVersion]
                                            .filter { !$0.isEmpty }
                                            .joined(separator: " → ")
                                        PillBadge(text: verText, tint: .secondary)
                                    }

                                    Spacer()
                                }

                                Text(warning.message)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)

                                if !warning.description.isEmpty && warning.description != warning.message {
                                    Text(warning.description)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                        .fixedSize(horizontal: false, vertical: true)
                                }

                                if let url = warning.validMigrationURL {
                                    Button {
                                        NSWorkspace.shared.open(url)
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(systemName: "book.pages.fill")
                                                .font(.system(size: 10.5))
                                            Text(L("查看官方迁移文档", "View Migration Guide"))
                                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                            Image(systemName: "arrow.up.right")
                                                .font(.system(size: 9.5, weight: .bold))
                                        }
                                        .foregroundStyle(Color.accentColor)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(
                                            Capsule(style: .continuous)
                                                .fill(Color.accentColor.opacity(isDark ? 0.18 : 0.12))
                                        )
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(TactilePillButtonStyle())
                                    .padding(.top, 2)
                                }
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        Button(action: onDisableForever) {
                            Text(L("不再提示此类警告", "Don't Show Again"))
                                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.05))
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(TactilePillButtonStyle())

                        Button(action: onDismissSession) {
                            Text(L("本次忽略", "Dismiss"))
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color.accentColor.gradient)
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(TactilePillButtonStyle())
                    }
                    .padding(.top, 4)
                }
                .padding(.horizontal, 14)
                .padding(.top, 2)
                .padding(.bottom, 12)
            }
        }
    }
}

// MARK: - Proportional Tab Bar Layout

private struct ProportionalTabBarLayout: Layout {
    var spacing: CGFloat = 2

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        var totalIntrinsicWidth: CGFloat = 0
        var maxHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            totalIntrinsicWidth += size.width
            if size.height > maxHeight {
                maxHeight = size.height
            }
        }
        totalIntrinsicWidth += spacing * CGFloat(max(0, subviews.count - 1))
        return CGSize(width: proposal.width ?? totalIntrinsicWidth, height: maxHeight)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard !subviews.isEmpty else { return }
        let intrinsicWidths = subviews.map { $0.sizeThatFits(.unspecified).width }
        let totalSpacing = spacing * CGFloat(max(0, subviews.count - 1))
        let availableForTabs = max(0, bounds.width - totalSpacing)
        let totalIntrinsic = intrinsicWidths.reduce(0, +)

        var x = bounds.minX
        if availableForTabs >= totalIntrinsic {
            let extraPerTab = (availableForTabs - totalIntrinsic) / CGFloat(subviews.count)
            for (index, subview) in subviews.enumerated() {
                let width = intrinsicWidths[index] + extraPerTab
                subview.place(
                    at: CGPoint(x: x, y: bounds.midY),
                    anchor: .leading,
                    proposal: ProposedViewSize(width: width, height: bounds.height)
                )
                x += width + spacing
            }
        } else {
            let scale = availableForTabs / max(1, totalIntrinsic)
            for (index, subview) in subviews.enumerated() {
                let width = intrinsicWidths[index] * scale
                subview.place(
                    at: CGPoint(x: x, y: bounds.midY),
                    anchor: .leading,
                    proposal: ProposedViewSize(width: width, height: bounds.height)
                )
                x += width + spacing
            }
        }
    }
}
