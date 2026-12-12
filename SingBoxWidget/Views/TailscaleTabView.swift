import AppKit
import SwiftUI

struct TailscaleTabView: View {
    let appState: AppState

    @State private var selectedEndpointTag: String?
    @State private var selectedPeerTarget: PeerTarget?
    @State private var searchText: String = ""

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
        if let endpoint = activeEndpoint, let target = selectedPeerTarget, let peer = resolvePeer(target, in: endpoint) {
            TailscalePeerDetailView(
                appState: appState,
                endpoint: endpoint,
                peer: peer,
                isSelf: target == .selfDevice,
                onBack: { selectedPeerTarget = nil }
            )
        } else {
            mainView
        }
    }

    @ViewBuilder
    private var mainView: some View {
        if appState.tailscaleUnsupported {
            VStack(spacing: 8) {
                Image(systemName: "info.circle")
                    .font(.system(size: 22))
                    .foregroundStyle(.secondary)
                Text("后端不支持 Tailscale 状态接口")
                    .font(.system(size: 12, weight: .semibold))
                Text("请升级远程 sing-box 并确认已编译 with_tailscale 特性。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !appState.tailscaleLoaded && appState.tailscaleError == nil {
            VStack(spacing: 8) {
                ProgressView()
                Text("正在获取 Tailscale 状态…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = appState.tailscaleError, appState.tailscaleEndpoints.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 22))
                    .foregroundStyle(.orange)
                Text(err)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let endpoint = activeEndpoint {
            endpointContent(endpoint)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "network.slash")
                    .font(.system(size: 22))
                    .foregroundStyle(.secondary)
                Text("未配置 Tailscale 端点")
                    .font(.system(size: 12, weight: .semibold))
                Text("当前远程 sing-box 实例中没有启用的 Tailscale 端点。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func endpointContent(_ endpoint: TailscaleEndpointStatus) -> some View {
        VStack(spacing: 0) {
            if appState.tailscaleEndpoints.count > 1 {
                endpointPicker(active: endpoint)
                Divider()
            }

            if endpoint.isRunning && !endpoint.allPeers.isEmpty {
                searchBar
                Divider()
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    statusCard(endpoint)

                    if endpoint.isRunning {
                        peerSections(endpoint)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
        }
    }

    private func endpointPicker(active: TailscaleEndpointStatus) -> some View {
        HStack(spacing: 6) {
            Text("端点")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Picker("", selection: Binding(
                get: { active.endpointTag },
                set: {
                    selectedEndpointTag = $0
                    selectedPeerTarget = nil
                }
            )) {
                ForEach(appState.tailscaleEndpoints) { ep in
                    Text(ep.endpointTag.isEmpty ? "Tailscale" : ep.endpointTag)
                        .tag(ep.endpointTag)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    private var searchBar: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            TextField("搜索设备名、主机名或 IP", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    private func statusCard(_ endpoint: TailscaleEndpointStatus) -> some View {
        let candidates = endpoint.exitNodeCandidates
        return CardContainer(padding: 10) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "network")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text("状态")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    StatusDotView(color: backendStateColor(endpoint.backendState), size: 7)
                    Text(endpoint.stateText.isEmpty ? endpoint.backendState : endpoint.stateText)
                        .font(.system(size: 11.5, weight: .medium))
                }

                if endpoint.isRunning, let selfPeer = endpoint.selfPeer {
                    Divider()
                    Button {
                        selectedPeerTarget = .selfDevice
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "desktopcomputer")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Text("本机设备")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            Spacer()
                            VStack(alignment: .trailing, spacing: 1) {
                                Text(selfPeer.displayName)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .lineLimit(1)
                                if let ip = selfPeer.ipv4 {
                                    Text(ip)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                if endpoint.isRunning && !candidates.isEmpty {
                    Divider()
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.uturn.right.circle")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Text("出口节点")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Menu {
                            Button {
                                appState.setTailscaleExitNode(endpointTag: endpoint.endpointTag, stableID: "")
                            } label: {
                                HStack {
                                    Text("未启用")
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
                                        Text("\(peer.displayName)\(peer.online ? "" : " (离线)")")
                                        if endpoint.exitNode?.stableID == peer.stableID {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(endpoint.exitNode?.displayName ?? "未启用")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(endpoint.exitNode != nil ? Color.accentColor : Color.primary)
                                    .lineLimit(1)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.primary.opacity(0.06))
                            )
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                }

                if !endpoint.authURL.isEmpty {
                    Divider()
                    HStack(spacing: 8) {
                        if let url = URL(string: endpoint.authURL),
                           url.scheme == "http" || url.scheme == "https" {
                            Button {
                                NSWorkspace.shared.open(url)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "safari")
                                    Text("打开登录认证链接")
                                }
                                .font(.system(size: 11.5, weight: .medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(Color.accentColor.opacity(0.15))
                                )
                                .foregroundStyle(Color.accentColor)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(endpoint.authURL, forType: .string)
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 11))
                                .frame(width: 26, height: 24)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(Color.primary.opacity(0.06))
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("复制认证链接")
                    }
                }
            }
        }
    }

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
                Text(query.isEmpty ? "暂无对等设备" : "没有匹配的设备")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
        } else {
            ForEach(filteredGroups, id: \.0.id) { group, peers in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(group.headerTitle.isEmpty ? "设备" : group.headerTitle)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        let onlineCount = peers.filter(\.online).count
                        Text("\(onlineCount)/\(peers.count) 在线")
                            .font(.system(size: 10))
                            .monospacedDigit()
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 2)

                    VStack(spacing: 5) {
                        ForEach(peers) { peer in
                            TailscalePeerRowView(
                                peer: peer,
                                onOpen: { selectedPeerTarget = .peer(stableID: peer.stableID) }
                            )
                        }
                    }
                }
            }
        }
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
        case "Running": return .green
        case "Starting": return .orange
        case "NeedsLogin", "NeedsMachineAuth": return .red
        default: return .secondary
        }
    }
}

private struct TailscalePeerRowView: View {
    let peer: TailscalePeer
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 8) {
                StatusDotView(color: peer.online ? .green : Color.secondary.opacity(0.4), size: 7)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(peer.displayName)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(peer.online ? .primary : .secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        if peer.exitNode {
                            PillBadge(text: "出口", tint: .blue)
                        }
                        if peer.expired {
                            PillBadge(text: "过期", tint: .red)
                        }
                        if peer.shareeNode {
                            PillBadge(text: "共享", tint: .orange)
                        }
                        if peer.online && !peer.sshHostKeys.isEmpty {
                            PillBadge(text: "SSH", tint: .green)
                        }
                    }

                    if let ip = peer.ipv4 ?? peer.tailscaleIPs.first {
                        Text(ip)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                if !peer.os.isEmpty {
                    Text(peer.os)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.75))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let ip = peer.ipv4 ?? peer.tailscaleIPs.first {
                Button("复制 IP (\(ip))") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(ip, forType: .string)
                }
            }
            if !peer.magicDNSName.isEmpty {
                Button("复制 MagicDNS") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(peer.magicDNSName, forType: .string)
                }
            }
            Button("查看详情") {
                onOpen()
            }
        }
    }
}

private struct TailscalePeerDetailView: View {
    let appState: AppState
    let endpoint: TailscaleEndpointStatus
    let peer: TailscalePeer
    let isSelf: Bool
    let onBack: () -> Void

    @State private var copiedKey: String?
    @State private var confirmingLogout: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button(action: onBack) {
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Tailscale")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                Text(peer.displayName)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)

                PillBadge(
                    text: peer.online ? "在线" : "离线",
                    tint: peer.online ? .green : .secondary
                )
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if isSelf && !endpoint.networkName.isEmpty {
                        sectionCard("网络") {
                            infoLine("Tailnet", endpoint.networkName)
                        }
                    }

                    sectionCard("地址（点击复制）") {
                        if !peer.magicDNSName.isEmpty {
                            copyableLine(id: "dns", label: "MagicDNS", value: peer.magicDNSName)
                        }
                        if !peer.hostName.isEmpty {
                            copyableLine(id: "host", label: "主机名", value: peer.hostName)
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

                    sectionCard("详细信息") {
                        if !peer.os.isEmpty {
                            infoLine("系统", peer.os)
                        }
                        infoLine("密钥有效期", keyExpiryText)
                        if !peer.online && peer.lastSeen > 0 {
                            infoLine("最后在线", SingBoxFormatters.formatRelativeTime(seconds: peer.lastSeen))
                        }
                        if peer.exitNodeOption {
                            infoLine("出口节点", peer.exitNode ? "使用中" : "可用")
                        }
                        if peer.shareeNode {
                            infoLine("外部共享", "是")
                        }
                        if peer.rxBytes > 0 || peer.txBytes > 0 {
                            infoLine("接收流量", SingBoxFormatters.formatBytes(peer.rxBytes))
                            infoLine("发送流量", SingBoxFormatters.formatBytes(peer.txBytes))
                        }
                    }

                    if isSelf && !endpoint.keyAuth {
                        Button {
                            confirmingLogout = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "rectangle.portrait.and.arrow.right")
                                Text("退出 Tailscale 网络")
                            }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.red.opacity(0.1))
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .alert("确认退出 Tailscale？", isPresented: $confirmingLogout) {
                            Button("取消", role: .cancel) {}
                            Button("退出登录", role: .destructive) {
                                appState.tailscaleLogout(endpointTag: endpoint.endpointTag)
                                onBack()
                            }
                        } message: {
                            Text("退出后远程 sing-box 将断开当前 Tailscale 网络，需要重新认证登录。")
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
        }
    }

    private var keyExpiryText: String {
        if peer.expired { return "已过期" }
        if peer.keyExpiry > 0 {
            return SingBoxFormatters.formatRelativeTime(seconds: peer.keyExpiry)
        }
        return "永不过期"
    }

    private func sectionCard<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        CardContainer(padding: 9) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                content()
            }
        }
    }

    private func infoLine(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .leading)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .multilineTextAlignment(.trailing)
        }
    }

    private func copyableLine(id: String, label: String, value: String) -> some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(value, forType: .string)
            copiedKey = id
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                if copiedKey == id {
                    copiedKey = nil
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(label)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(width: 64, alignment: .leading)
                Text(value)
                    .font(.system(size: 11, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                Image(systemName: copiedKey == id ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 10))
                    .foregroundStyle(copiedKey == id ? .green : .secondary)
                    .frame(width: 14)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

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
        CardContainer(padding: 9) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("实时 Ping")
                        .font(.system(size: 11, weight: .semibold))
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
                            Text(isRunning ? "停止" : "开始")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isRunning ? Color.red.opacity(0.14) : Color.accentColor.opacity(0.14))
                        )
                        .foregroundStyle(isRunning ? Color.red : Color.accentColor)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                }

                if let latest {
                    HStack {
                        Text(connectionModeLabel(latest))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(String(format: "%.1f ms", latest.latencyMs))
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(latest.isDirect ? .green : .blue)
                    }

                    if latest.isDirect && !latest.endpoint.isEmpty {
                        HStack {
                            Text("直连地址")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(latest.endpoint)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    } else if !latest.peerRelay.isEmpty {
                        HStack {
                            Text("Peer Relay")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(latest.peerRelay)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    } else if !latest.derpRegionCode.isEmpty {
                        HStack {
                            Text("DERP 区域")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(latest.derpRegionCode.uppercased())
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }

                    SparklineChartView(
                        values: historyMicros,
                        tint: latest.isDirect ? .green : .blue
                    )
                    .frame(height: 36)
                } else if isRunning {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.mini)
                        Text("正在 Ping \(peerIP)…")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                } else if errorMessage == nil {
                    Text("点击「开始」测试到 \(peerIP) 的延迟与直连/中继状态")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .onDisappear {
            stopPing()
        }
    }

    private func connectionModeLabel(_ res: TailscalePingResponse) -> String {
        if res.isDirect { return "直连 (Direct)" }
        if !res.peerRelay.isEmpty { return "Peer 中继" }
        return "DERP 中继"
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
