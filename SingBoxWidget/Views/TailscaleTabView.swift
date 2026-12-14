import AppKit
import SwiftUI

struct TailscaleTabView: View {
    let appState: AppState

    @Namespace private var endpointNamespace
    @State private var selectedEndpointTag: String?
    @State private var selectedPeerTarget: PeerTarget?
    @State private var searchText: String = ""
    @State private var selfRowHovered: Bool = false
    @State private var exitNodeHovered: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    private enum PeerTarget: Equatable {
        case selfDevice
        case peer(stableID: String)
    }

    private var activeEndpoint: TailscaleEndpointStatus? {
        if let selectedEndpointTag,
           let matched = appState.tailscaleEndpoints.first(where: { $0.endpointTag == selectedEndpointTag }) {
            return matched
        }
        return appState.tailscaleEndpoints.first
    }

    var body: some View {
        if let endpoint = activeEndpoint,
           let target = selectedPeerTarget,
           let peer = resolvePeer(target, in: endpoint) {
            TailscalePeerDetailView(
                appState: appState,
                endpoint: endpoint,
                peer: peer,
                isSelf: target == .selfDevice,
                onBack: {
                    withAnimation(.snappy(duration: 0.22)) {
                        selectedPeerTarget = nil
                    }
                }
            )
        } else {
            mainView
        }
    }

    @ViewBuilder
    private var mainView: some View {
        if appState.tailscaleUnsupported {
            placeholderView(
                icon: "info.circle.fill",
                tint: .secondary,
                title: L("后端不支持 Tailscale 状态接口", "Tailscale Status Not Supported"),
                subtitle: L("请升级远程 sing-box 并确认编译启用了 with_tailscale 特性。", "Upgrade remote sing-box and ensure it was built with the with_tailscale tag.")
            )
        } else if !appState.tailscaleLoaded && appState.tailscaleError == nil {
            VStack(spacing: 10) {
                ProgressView()
                Text(L("正在获取 Tailscale 状态…", "Fetching Tailscale status…"))
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = appState.tailscaleError, appState.tailscaleEndpoints.isEmpty {
            placeholderView(
                icon: "exclamationmark.triangle.fill",
                tint: .orange,
                title: L("Tailscale 状态订阅异常", "Tailscale Stream Error"),
                subtitle: err
            )
        } else if let endpoint = activeEndpoint {
            endpointContent(endpoint)
        } else {
            placeholderView(
                icon: "network.slash",
                tint: .secondary,
                title: L("未配置 Tailscale 端点", "No Tailscale Endpoints"),
                subtitle: L("当前远程 sing-box 实例中没有启用的 Tailscale 端点。", "No active Tailscale endpoint is configured on this sing-box server.")
            )
        }
    }

    private func endpointContent(_ endpoint: TailscaleEndpointStatus) -> some View {
        VStack(spacing: 8) {
            if appState.tailscaleEndpoints.count > 1 {
                endpointPicker(active: endpoint)
                    .padding(.horizontal, 14)
                    .padding(.top, 2)
            }

            if endpoint.isRunning && !endpoint.allPeers.isEmpty {
                GlassSearchField(placeholder: L("搜索设备名、主机名或 IP…", "Search device, hostname, or IP…"), text: $searchText)
                    .padding(.horizontal, 14)
                    .padding(.top, appState.tailscaleEndpoints.count > 1 ? 0 : 2)
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 11) {
                    statusHeroCard(endpoint)

                    if endpoint.isRunning {
                        peerSections(endpoint)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 2)
                .padding(.bottom, 12)
            }
        }
    }

    // MARK: - Sliding Endpoint Switcher

    private func endpointPicker(active: TailscaleEndpointStatus) -> some View {
        let isDark = colorScheme == .dark

        return HStack(spacing: 3) {
            ForEach(appState.tailscaleEndpoints) { ep in
                let isSelected = ep.endpointTag == active.endpointTag
                Button {
                    withAnimation(.snappy(duration: 0.22)) {
                        selectedEndpointTag = ep.endpointTag
                        selectedPeerTarget = nil
                    }
                } label: {
                    Text(ep.endpointTag.isEmpty ? "Tailscale" : ep.endpointTag)
                        .font(.system(size: 11, weight: isSelected ? .semibold : .medium, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                    .fill(isDark ? Color.white.opacity(0.14) : Color.white.opacity(0.92))
                                    .matchedGeometryEffect(id: "tsEndpointPill", in: endpointNamespace)
                            }
                        }
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isDark ? Color.black.opacity(0.24) : Color.black.opacity(0.05))
        )
    }

    // MARK: - Status Hero Card

    private func statusHeroCard(_ endpoint: TailscaleEndpointStatus) -> some View {
        let isDark = colorScheme == .dark
        let candidates = endpoint.exitNodeCandidates
        let stateColor = backendStateColor(endpoint.backendState)
        let subtitle = !endpoint.networkName.isEmpty
            ? endpoint.networkName
            : (endpoint.endpointTag.isEmpty ? L("Tailnet 状态", "Tailnet Status") : endpoint.endpointTag)

        return CardContainer(padding: 12, cornerRadius: 14, tint: stateColor) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 9) {
                    IconSquircleBadge(
                        systemImage: "network",
                        tint: stateColor,
                        size: 30,
                        iconSize: 13.5
                    )

                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(L("Tailscale 网络", "Tailscale Network"))
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        Text(subtitle)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    HStack(spacing: 5) {
                        StatusDotView(color: stateColor, size: 6.5)
                        Text(endpoint.stateText.isEmpty ? endpoint.backendState : endpoint.stateText)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(stateColor)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(stateColor.opacity(isDark ? 0.16 : 0.11))
                    )
                }

                if endpoint.isRunning, let selfPeer = endpoint.selfPeer {
                    Button {
                        withAnimation(.snappy(duration: 0.22)) {
                            selectedPeerTarget = .selfDevice
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: TailscaleOSIcon.symbol(for: selfPeer.os))
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 24, height: 24)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(Color.accentColor.opacity(isDark ? 0.18 : 0.12))
                                )

                            VStack(alignment: .leading, spacing: 1) {
                                Text(L("本机设备", "This Device"))
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.secondary)
                                Text(selfPeer.displayName)
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 4)

                            if let ip = selfPeer.ipv4 {
                                Text(ip)
                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }

                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(selfRowHovered ? .primary : .tertiary)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(
                                    isDark
                                        ? Color.black.opacity(selfRowHovered ? 0.30 : 0.20)
                                        : Color.black.opacity(selfRowHovered ? 0.065 : 0.035)
                                )
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(TactilePillButtonStyle())
                    .onHover { selfRowHovered = $0 }
                }

                if endpoint.isRunning && !candidates.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "globe.asia.australia.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(endpoint.exitNode != nil ? Color.accentColor : .secondary)
                        Text(L("出口节点", "Exit Node"))
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)

                        Spacer()

                        Menu {
                            Button {
                                appState.setTailscaleExitNode(endpointTag: endpoint.endpointTag, stableID: "")
                            } label: {
                                HStack {
                                    Text(L("未启用", "None"))
                                    if endpoint.exitNode == nil {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                            Divider()
                            ForEach(candidates) { peer in
                                Button {
                                    appState.setTailscaleExitNode(
                                        endpointTag: endpoint.endpointTag,
                                        stableID: peer.stableID
                                    )
                                } label: {
                                    HStack {
                                        Text("\(peer.displayName)\(peer.online ? "" : L(" (离线)", " (Offline)"))")
                                        if endpoint.exitNode?.stableID == peer.stableID {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(endpoint.exitNode?.displayName ?? L("未启用", "None"))
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundStyle(endpoint.exitNode != nil ? Color.accentColor : .primary)
                                    .lineLimit(1)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4.5)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(
                                        endpoint.exitNode != nil
                                            ? Color.accentColor.opacity(isDark ? 0.20 : 0.13)
                                            : (isDark
                                                ? Color.white.opacity(exitNodeHovered ? 0.13 : 0.08)
                                                : Color.black.opacity(exitNodeHovered ? 0.08 : 0.045))
                                    )
                            )
                            .contentShape(Rectangle())
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .onHover { exitNodeHovered = $0 }
                    }
                    .padding(.horizontal, 2)
                }

                if !endpoint.authURL.isEmpty {
                    HStack(spacing: 8) {
                        if let url = URL(string: endpoint.authURL),
                           url.scheme == "http" || url.scheme == "https" {
                            Button {
                                NSWorkspace.shared.open(url)
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "safari.fill")
                                    Text(L("打开登录认证链接", "Open Login Auth URL"))
                                }
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(Color.accentColor.gradient)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(TactilePillButtonStyle())
                        }

                        HoverIconButton(
                            systemImage: "doc.on.doc",
                            size: 28,
                            iconSize: 11.5,
                            helpText: L("复制认证链接", "Copy auth URL")
                        ) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(endpoint.authURL, forType: .string)
                        }
                    }
                }
            }
        }
    }

    // MARK: - User Group Peer Sections

    @ViewBuilder
    private func peerSections(_ endpoint: TailscaleEndpointStatus) -> some View {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filteredGroups: [(TailscaleUserGroup, [TailscalePeer])] = endpoint.userGroups.compactMap { group in
            let peers = group.peers.filter { peer in
                guard !query.isEmpty else { return true }
                return peer.displayName.lowercased().contains(query)
                    || peer.hostName.lowercased().contains(query)
                    || peer.dnsName.lowercased().contains(query)
                    || peer.tailscaleIPs.contains(where: { $0.lowercased().contains(query) })
                    || group.headerTitle.lowercased().contains(query)
            }
            return peers.isEmpty ? nil : (group, peers)
        }

        if filteredGroups.isEmpty {
            VStack(spacing: 6) {
                Text(query.isEmpty ? L("暂无对等设备", "No peer devices") : L("没有匹配的设备", "No matching devices"))
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 22)
        } else {
            ForEach(filteredGroups, id: \.0.id) { group, peers in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(group.headerTitle.isEmpty ? L("网络设备", "Network Devices") : group.headerTitle)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                        Spacer()
                        let onlineCount = peers.filter(\.online).count
                        PillBadge(
                            text: L("\(onlineCount)/\(peers.count) 在线", "\(onlineCount)/\(peers.count) online"),
                            tint: onlineCount > 0 ? Color(red: 0.18, green: 0.80, blue: 0.44) : .secondary
                        )
                    }
                    .padding(.horizontal, 3)

                    VStack(spacing: 6) {
                        ForEach(peers) { peer in
                            TailscalePeerRowView(
                                peer: peer,
                                onOpen: {
                                    withAnimation(.snappy(duration: 0.22)) {
                                        selectedPeerTarget = .peer(stableID: peer.stableID)
                                    }
                                }
                            )
                        }
                    }
                }
            }
        }
    }

    private func placeholderView(icon: String, tint: Color, title: String, subtitle: String?) -> some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.13))
                    .frame(width: 48, height: 48)
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(tint)
            }
            Text(title)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 26)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func resolvePeer(_ target: PeerTarget, in endpoint: TailscaleEndpointStatus) -> TailscalePeer? {
        switch target {
        case .selfDevice:
            return endpoint.selfPeer
        case .peer(let stableID):
            return endpoint.allPeers.first { $0.stableID == stableID }
        }
    }

    private func backendStateColor(_ state: String) -> Color {
        switch state {
        case "Running": return Color(red: 0.18, green: 0.82, blue: 0.45)
        case "Starting": return Color(red: 0.98, green: 0.65, blue: 0.16)
        case "NeedsLogin", "NeedsMachineAuth": return Color(red: 0.96, green: 0.30, blue: 0.32)
        default: return .secondary
        }
    }
}

// MARK: - OS Icon Mapper

private enum TailscaleOSIcon {
    static func symbol(for os: String) -> String {
        let lower = os.lowercased()
        if lower.contains("mac") || lower.contains("darwin") {
            return "laptopcomputer"
        }
        if lower.contains("ios") || lower.contains("iphone") {
            return "iphone"
        }
        if lower.contains("ipad") {
            return "ipad"
        }
        if lower.contains("android") {
            return "iphone.gen2"
        }
        if lower.contains("windows") {
            return "pc"
        }
        if lower.contains("linux") || lower.contains("freebsd") {
            return "server.rack"
        }
        return "desktopcomputer"
    }
}

// MARK: - Peer Row Glass Card

private struct TailscalePeerRowView: View {
    let peer: TailscalePeer
    let onOpen: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        let onlineColor = Color(red: 0.18, green: 0.82, blue: 0.45)

        Button(action: onOpen) {
            HStack(spacing: 10) {
                ZStack(alignment: .bottomTrailing) {
                    IconSquircleBadge(
                        systemImage: TailscaleOSIcon.symbol(for: peer.os),
                        tint: peer.online ? .accentColor : .secondary,
                        size: 30,
                        iconSize: 13
                    )

                    Circle()
                        .fill(peer.online ? onlineColor : Color.secondary.opacity(0.45))
                        .frame(width: 7.5, height: 7.5)
                        .overlay(
                            Circle()
                                .strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1.4)
                        )
                        .offset(x: 2, y: 2)
                }

                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 4.5) {
                        Text(peer.displayName)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(peer.online ? .primary : .secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        if peer.exitNode {
                            PillBadge(text: L("出口", "Exit"), tint: .blue)
                        }
                        if peer.expired {
                            PillBadge(text: L("过期", "Expired"), tint: .red)
                        }
                        if peer.shareeNode {
                            PillBadge(text: L("共享", "Shared"), tint: .orange)
                        }
                        if peer.online && !peer.sshHostKeys.isEmpty {
                            PillBadge(text: "SSH", tint: onlineColor)
                        }
                    }

                    HStack(spacing: 5) {
                        if let ip = peer.ipv4 ?? peer.tailscaleIPs.first {
                            Text(ip)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if !peer.os.isEmpty {
                            Text("· \(peer.os)")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(isHovered ? .primary : .tertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 11.5, style: .continuous)
                    .fill(
                        isDark
                            ? Color.white.opacity(isHovered ? 0.105 : 0.06)
                            : Color.white.opacity(isHovered ? 0.88 : 0.66)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11.5, style: .continuous)
                    .strokeBorder(
                        isDark
                            ? Color.white.opacity(isHovered ? 0.18 : 0.08)
                            : Color.black.opacity(isHovered ? 0.10 : 0.05),
                        lineWidth: 0.6
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(TactilePillButtonStyle())
        .onHover { isHovered = $0 }
        .contextMenu {
            if let ip = peer.ipv4 ?? peer.tailscaleIPs.first {
                Button(L("复制 IP (\(ip))", "Copy IP (\(ip))")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(ip, forType: .string)
                }
            }
            if !peer.magicDNSName.isEmpty {
                Button(L("复制 MagicDNS", "Copy MagicDNS")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(peer.magicDNSName, forType: .string)
                }
            }
            Button(L("查看详情", "View Details")) {
                onOpen()
            }
        }
    }
}

// MARK: - Peer Inspector Detail View

private struct TailscalePeerDetailView: View {
    let appState: AppState
    let endpoint: TailscaleEndpointStatus
    let peer: TailscalePeer
    let isSelf: Bool
    let onBack: () -> Void

    @State private var copiedKey: String?
    @State private var hoveredCopyKey: String?
    @State private var backHovered: Bool = false
    @State private var logoutHovered: Bool = false
    @State private var confirmingLogout: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        let onlineColor = Color(red: 0.18, green: 0.80, blue: 0.44)

        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button(action: onBack) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10.5, weight: .bold))
                        Text("Tailscale")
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

                PillBadge(
                    text: peer.online ? L("在线", "Online") : L("离线", "Offline"),
                    tint: peer.online ? onlineColor : .secondary
                )
            }
            .padding(.horizontal, 14)
            .padding(.top, 2)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    // Device Hero Card
                    CardContainer(padding: 12, cornerRadius: 14, tint: peer.online ? .accentColor : nil) {
                        HStack(spacing: 11) {
                            IconSquircleBadge(
                                systemImage: TailscaleOSIcon.symbol(for: peer.os),
                                tint: peer.online ? .accentColor : .secondary,
                                size: 36,
                                iconSize: 16
                            )

                            VStack(alignment: .leading, spacing: 2.5) {
                                HStack(spacing: 5) {
                                    Text(peer.displayName)
                                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                        .lineLimit(1)
                                    if isSelf {
                                        PillBadge(text: L("本机", "Self"), tint: .accentColor)
                                    }
                                }

                                Text(deviceSubtitle)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 0)
                        }
                    }

                    sectionCard(L("网络地址（点击复制）", "Addresses (Click to Copy)"), icon: "link") {
                        if !peer.magicDNSName.isEmpty {
                            copyableLine(id: "dns", label: "MagicDNS", value: peer.magicDNSName)
                        }
                        if !peer.hostName.isEmpty {
                            copyableLine(id: "host", label: L("主机名", "Hostname"), value: peer.hostName)
                        }
                        if let ipv4 = peer.ipv4 {
                            copyableLine(id: "ipv4", label: "IPv4", value: ipv4)
                        }
                        if let ipv6 = peer.ipv6 {
                            copyableLine(id: "ipv6", label: "IPv6", value: ipv6)
                        }
                    }

                    if !isSelf && peer.online, let targetIP = peer.ipv4 ?? peer.tailscaleIPs.first {
                        TailscalePingCardView(
                            appState: appState,
                            endpointTag: endpoint.endpointTag,
                            peerIP: targetIP
                        )
                    }

                    sectionCard(L("设备详情", "Device Details"), icon: "info.circle") {
                        if isSelf && !endpoint.networkName.isEmpty {
                            infoLine("Tailnet", endpoint.networkName)
                        }
                        if !peer.os.isEmpty {
                            infoLine(L("操作系统", "OS"), peer.os)
                        }
                        infoLine(L("密钥有效期", "Key Expiry"), keyExpiryText)
                        if !peer.online && peer.lastSeen > 0 {
                            infoLine(L("最后在线", "Last Seen"), SingBoxFormatters.formatRelativeTime(seconds: peer.lastSeen))
                        }
                        if peer.exitNodeOption {
                            infoLine(L("出口节点", "Exit Node"), peer.exitNode ? L("使用中", "Active") : L("可用", "Available"))
                        }
                        if peer.shareeNode {
                            infoLine(L("外部共享", "Shared"), L("是", "Yes"))
                        }
                        if peer.rxBytes > 0 || peer.txBytes > 0 {
                            infoLine(L("接收流量", "Received"), SingBoxFormatters.formatBytes(peer.rxBytes))
                            infoLine(L("发送流量", "Sent"), SingBoxFormatters.formatBytes(peer.txBytes))
                        }
                    }

                    if isSelf && !endpoint.keyAuth {
                        Button {
                            confirmingLogout = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "rectangle.portrait.and.arrow.right")
                                Text(L("退出 Tailscale 网络", "Log Out of Tailscale"))
                            }
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8.5)
                            .background(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(Color.red.opacity(logoutHovered ? 0.18 : 0.11))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(
                                        Color.red.opacity(logoutHovered ? 0.40 : 0.20),
                                        lineWidth: 0.65
                                    )
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(TactilePillButtonStyle())
                        .onHover { logoutHovered = $0 }
                        .alert(L("确认退出 Tailscale？", "Log Out of Tailscale?"), isPresented: $confirmingLogout) {
                            Button(L("取消", "Cancel"), role: .cancel) {}
                            Button(L("退出登录", "Log Out"), role: .destructive) {
                                appState.tailscaleLogout(endpointTag: endpoint.endpointTag)
                                onBack()
                            }
                        } message: {
                            Text(L("退出后远程 sing-box 将断开当前 Tailscale 网络，需要重新认证登录。", "The remote sing-box will disconnect from this Tailnet and require re-authentication."))
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 2)
                .padding(.bottom, 12)
            }
        }
    }

    private var deviceSubtitle: String {
        var parts: [String] = []
        if !peer.os.isEmpty { parts.append(peer.os) }
        if !endpoint.networkName.isEmpty { parts.append(endpoint.networkName) }
        if parts.isEmpty, let ip = peer.ipv4 { parts.append(ip) }
        return parts.joined(separator: " · ")
    }

    private var keyExpiryText: String {
        if peer.expired { return L("已过期", "Expired") }
        if peer.keyExpiry > 0 {
            return SingBoxFormatters.formatRelativeTime(seconds: peer.keyExpiry)
        }
        return L("永不过期", "Never")
    }

    private func sectionCard<Content: View>(
        _ title: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        CardContainer(padding: 11, cornerRadius: 13) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    Image(systemName: icon)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                    Text(title)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                content()
            }
        }
    }

    private func infoLine(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 66, alignment: .leading)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .multilineTextAlignment(.trailing)
        }
    }

    private func copyableLine(id: String, label: String, value: String) -> some View {
        let isCopied = copiedKey == id
        let isHovered = hoveredCopyKey == id
        let isDark = colorScheme == .dark

        return Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(value, forType: .string)
            withAnimation(.snappy(duration: 0.2)) {
                copiedKey = id
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                if copiedKey == id {
                    withAnimation(.easeOut(duration: 0.2)) {
                        copiedKey = nil
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 62, alignment: .leading)

                Text(value)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .trailing)

                Image(systemName: isCopied ? "checkmark.circle.fill" : "doc.on.doc")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isCopied ? Color(red: 0.18, green: 0.80, blue: 0.44) : .secondary)
                    .frame(width: 16)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4.5)
            .background(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .fill(
                        isHovered
                            ? (isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.045))
                            : Color.clear
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hoveredCopyKey = $0 ? id : (hoveredCopyKey == id ? nil : hoveredCopyKey) }
    }
}

// MARK: - Live Streaming Ping Telemetry Card

private struct TailscalePingCardView: View {
    let appState: AppState
    let endpointTag: String
    let peerIP: String

    @State private var isRunning: Bool = false
    @State private var latest: TailscalePingResponse?
    @State private var historyMicros: [Int64] = []
    @State private var errorMessage: String?
    @State private var pingTask: Task<Void, Never>?

    var body: some View {
        let pingTint: Color = (latest?.isDirect ?? true)
            ? Color(red: 0.16, green: 0.80, blue: 0.50)
            : Color(red: 0.22, green: 0.60, blue: 1.0)

        CardContainer(padding: 11, cornerRadius: 13, tint: latest != nil ? pingTint : nil) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(pingTint)
                    Text(L("实时 Ping 探测", "Live Ping"))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)

                    Spacer()

                    Button {
                        if isRunning {
                            stopPing()
                        } else {
                            startPing()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: isRunning ? "stop.fill" : "play.fill")
                                .font(.system(size: 9))
                            Text(isRunning ? L("停止", "Stop") : L("开始", "Start"))
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            Capsule(style: .continuous)
                                .fill(isRunning ? Color.red.opacity(0.16) : Color.accentColor.opacity(0.16))
                        )
                        .foregroundStyle(isRunning ? Color.red : Color.accentColor)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(TactilePillButtonStyle())
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                }

                if let latest {
                    HStack(alignment: .firstTextBaseline) {
                        PillBadge(
                            text: connectionModeLabel(latest),
                            tint: pingTint
                        )
                        Spacer()
                        Text(String(format: "%.1f ms", latest.latencyMs))
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(pingTint)
                    }

                    if latest.isDirect && !latest.endpoint.isEmpty {
                        routeDetailRow(L("直连地址", "Direct Endpoint"), latest.endpoint)
                    } else if !latest.peerRelay.isEmpty {
                        routeDetailRow("Peer Relay", latest.peerRelay)
                    } else if !latest.derpRegionCode.isEmpty {
                        routeDetailRow(L("DERP 区域", "DERP Region"), latest.derpRegionCode.uppercased())
                    }

                    SparklineChartView(
                        values: historyMicros,
                        tint: pingTint
                    )
                    .frame(height: 38)
                } else if isRunning {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.mini)
                        Text(L("正在探测 \(peerIP)…", "Pinging \(peerIP)…"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                } else if errorMessage == nil {
                    Text(L("点击「开始」持续探测到 \(peerIP) 的延迟与直连/中继路径", "Click Start to continuously probe latency and direct/relay path to \(peerIP)"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .onDisappear {
            stopPing()
        }
    }

    private func routeDetailRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }

    private func connectionModeLabel(_ res: TailscalePingResponse) -> String {
        if res.isDirect { return L("直连 Direct", "Direct") }
        if !res.peerRelay.isEmpty { return L("Peer 中继", "Peer Relay") }
        return L("DERP 中继", "DERP Relay")
    }

    private func startPing() {
        stopPing()
        guard let stream = appState.startTailscalePing(endpointTag: endpointTag, peerIP: peerIP) else {
            return
        }
        isRunning = true
        latest = nil
        historyMicros = []
        errorMessage = nil

        pingTask = Task {
            defer {
                isRunning = false
            }
            do {
                for try await response in stream {
                    if Task.isCancelled { return }
                    if !response.error.isEmpty {
                        errorMessage = response.error
                        continue
                    }
                    errorMessage = nil
                    latest = response
                    historyMicros.append(Int64(max(0, response.latencyMs * 1000)))
                    if historyMicros.count > 30 {
                        historyMicros.removeFirst(historyMicros.count - 30)
                    }
                }
            } catch {
                if !Task.isCancelled {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func stopPing() {
        pingTask?.cancel()
        pingTask = nil
        isRunning = false
    }
}
