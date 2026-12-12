import SwiftUI

struct PopoverRootView: View {
    @Bindable var appState: AppState
    let onOpenSettings: () -> Void
    let onQuit: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            if let toast = appState.toastError {
                toastBanner(toast)
            }

            if appState.activeServer != nil {
                tabSelector
                Divider()
            }

            mainContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
            footerBar
        }
        .frame(width: 364, height: 500)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5)
        )
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            Menu {
                if appState.servers.isEmpty {
                    Text("尚未添加远程实例")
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
                Button("管理远程实例…") {
                    onOpenSettings()
                }
            } label: {
                HStack(spacing: 6) {
                    StatusDotView(color: appState.menuBarIndicator.color, size: 8)
                    Text(appState.activeServer?.displayName ?? "未配置实例")
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            if appState.activeServer != nil {
                Button {
                    appState.reconnectNow()
                } label: {
                    Group {
                        if case .connecting = appState.connectionPhase {
                            ProgressView()
                                .controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 12, weight: .medium))
                        }
                    }
                    .frame(width: 26, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("重新连接当前实例")
            }

            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 12.5, weight: .medium))
                    .frame(width: 26, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("实例与偏好设置")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private func toastBanner(_ message: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.orange)
            Text(message)
                .font(.system(size: 11))
                .lineLimit(2)
            Spacer(minLength: 4)
            Button {
                appState.dismissToast()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.14))
    }

    private var tabSelector: some View {
        HStack(spacing: 3) {
            ForEach(PopoverTab.allCases) { tab in
                let isSelected = appState.selectedTab == tab
                Button {
                    appState.selectedTab = tab
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 10.5))
                        Text(tab.title)
                            .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .padding(.horizontal, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.001))
                    )
                    .contentShape(Rectangle())
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private var mainContent: some View {
        if appState.activeServer == nil {
            noServerView
        } else if case .error(let message, _) = appState.connectionPhase {
            errorStateView(message: message)
        } else if case .connecting = appState.connectionPhase, appState.serviceStatus == nil {
            VStack(spacing: 10) {
                ProgressView()
                Text("正在连接 \(appState.activeServer?.displayName ?? "")…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !appState.isServiceStarted {
            serviceNotStartedView
        } else {
            switch appState.selectedTab {
            case .overview:
                OverviewTabView(appState: appState)
            case .groups:
                GroupsTabView(appState: appState)
            case .connections:
                ConnectionsTabView(appState: appState)
            case .tailscale:
                TailscaleTabView(appState: appState)
            }
        }
    }

    private var noServerView: some View {
        VStack(spacing: 12) {
            Image(systemName: "server.rack")
                .font(.system(size: 32))
                .foregroundStyle(.secondary)
            Text("尚未配置远程 sing-box 实例")
                .font(.system(size: 13, weight: .semibold))
            Text("添加一个或多个远程后端地址和 Secret Key，即可在菜单栏实时监控与切换节点。")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            Button("添加远程实例") {
                onOpenSettings()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorStateView(message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 30))
                .foregroundStyle(.red)
            Text("无法连接到远程实例")
                .font(.system(size: 13, weight: .semibold))
            Text(message)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            HStack(spacing: 8) {
                Button("立即重试") {
                    appState.reconnectNow()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("检查实例配置") {
                    onOpenSettings()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var serviceNotStartedView: some View {
        let statusType = appState.serviceStatus?.status ?? .idle
        let errMsg = appState.serviceStatus?.errorMessage ?? ""
        return VStack(spacing: 10) {
            Image(systemName: statusType == .fatal ? "exclamationmark.octagon" : "pause.circle")
                .font(.system(size: 30))
                .foregroundStyle(statusType == .fatal ? .red : .secondary)
            Text("sing-box 服务\(statusType.displayTitle)")
                .font(.system(size: 13, weight: .semibold))
            if !errMsg.isEmpty {
                Text(errMsg)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footerBar: some View {
        HStack(spacing: 8) {
            if let version = appState.serverVersion, !version.version.isEmpty {
                Text("sing-box \(version.version)")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            } else if let server = appState.activeServer {
                Text(server.url)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else {
                Text("SingBox Widget")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text(appState.menuBarIndicator.title)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)

            Button("退出") {
                onQuit()
            }
            .buttonStyle(.plain)
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}
