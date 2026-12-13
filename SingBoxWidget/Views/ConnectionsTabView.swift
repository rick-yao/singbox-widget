import SwiftUI

struct ConnectionsTabView: View {
    let appState: AppState

    @Namespace private var filterNamespace
    @State private var searchText: String = ""
    @State private var selectedConnectionId: String?
    @Environment(\.colorScheme) private var colorScheme

    private var filter: ConnectionStateFilter { appState.connectionStateFilter }
    private var sortMode: ConnectionSortMode { appState.connectionSortMode }

    private static let displayLimit = 300

    private var stateCounts: (active: Int, closed: Int, all: Int) {
        let active = appState.activeConnectionCount
        let closed = appState.closedConnectionCount
        return (active, closed, active + closed)
    }

    private var filteredRows: [ConnectionRow] {
        let compiledQuery = CompiledConnectionQuery(searchText)
        let hasQuery = !compiledQuery.isEmpty
        var rows: [ConnectionRow] = []
        rows.reserveCapacity(
            filter == .active
                ? appState.activeConnectionCount
                : (filter == .closed ? appState.closedConnectionCount : appState.connectionRows.count)
        )

        for row in appState.connectionRows.values {
            switch filter {
            case .active where !row.isActive:
                continue
            case .closed where row.isActive:
                continue
            default:
                break
            }
            if hasQuery && !compiledQuery.matches(row) {
                continue
            }
            rows.append(row)
        }

        rows.sort { lhs, rhs in
            switch sortMode {
            case .traffic:
                let leftRate = lhs.uplinkRate + lhs.downlinkRate
                let rightRate = rhs.uplinkRate + rhs.downlinkRate
                if leftRate != rightRate { return leftRate > rightRate }
            case .trafficTotal:
                let leftTotal = lhs.uplinkTotal + lhs.downlinkTotal
                let rightTotal = rhs.uplinkTotal + rhs.downlinkTotal
                if leftTotal != rightTotal { return leftTotal > rightTotal }
            case .date:
                break
            }
            if lhs.connection.createdAt != rhs.connection.createdAt {
                return lhs.connection.createdAt > rhs.connection.createdAt
            }
            return lhs.id < rhs.id
        }
        return rows
    }

    var body: some View {
        if let selectedConnectionId, let detailRow = appState.connectionRows[selectedConnectionId] {
            ConnectionDetailView(
                row: detailRow,
                onBack: {
                    withAnimation(.snappy(duration: 0.22)) {
                        self.selectedConnectionId = nil
                    }
                },
                onCloseConnection: {
                    appState.closeConnection(id: detailRow.id)
                    withAnimation(.snappy(duration: 0.22)) {
                        self.selectedConnectionId = nil
                    }
                }
            )
        } else {
            listView
        }
    }

    private var listView: some View {
        VStack(spacing: 8) {
            controlsBar
                .padding(.horizontal, 14)
                .padding(.top, 2)

            listContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Controls Bar

    private var controlsBar: some View {
        let isDark = colorScheme == .dark
        let counts = stateCounts

        return VStack(spacing: 7) {
            HStack(spacing: 8) {
                GlassSearchField(placeholder: "搜索域名、目标、出站或规则…", text: $searchText)

                HoverIconButton(
                    systemImage: "trash",
                    size: 30,
                    iconSize: 12,
                    tint: .red,
                    helpText: "关闭全部活跃连接"
                ) {
                    appState.closeAllConnections()
                }
            }

            HStack(spacing: 8) {
                // Sliding glass state filter bar
                HStack(spacing: 3) {
                    ForEach(ConnectionStateFilter.allCases) { option in
                        let isSelected = filter == option
                        let count = countForFilter(option, counts: counts)
                        Button {
                            withAnimation(.snappy(duration: 0.22, extraBounce: 0.04)) {
                                appState.setConnectionStateFilter(option)
                            }
                        } label: {
                            HStack(spacing: 3.5) {
                                Text(option.title)
                                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium, design: .rounded))
                                if count > 0 {
                                    Text("\(count)")
                                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4.5)
                            .padding(.horizontal, 4)
                            .background {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(
                                            isDark
                                                ? Color.white.opacity(0.14)
                                                : Color.white.opacity(0.92)
                                        )
                                        .shadow(
                                            color: Color.black.opacity(isDark ? 0.22 : 0.06),
                                            radius: 3,
                                            x: 0,
                                            y: 1
                                        )
                                        .matchedGeometryEffect(id: "connFilterPill", in: filterNamespace)
                                }
                            }
                            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(
                    RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                        .fill(isDark ? Color.black.opacity(0.24) : Color.black.opacity(0.05))
                )

                ConnectionSortMenuButton(
                    sortMode: sortMode,
                    onSelect: { appState.setConnectionSortMode($0) }
                )
            }
        }
    }

    private func countForFilter(
        _ option: ConnectionStateFilter,
        counts: (active: Int, closed: Int, all: Int)
    ) -> Int {
        switch option {
        case .active: return counts.active
        case .closed: return counts.closed
        case .all: return counts.all
        }
    }

    // MARK: - List Content

    @ViewBuilder
    private var listContent: some View {
        if appState.connectionsUnsupported {
            placeholderView(
                icon: "info.circle.fill",
                tint: .secondary,
                title: "连接追踪不可用",
                subtitle: "需要在远程 sing-box 配置中启用 Clash API 才可查看实时连接。"
            )
        } else if !appState.connectionsLoaded && appState.connectionsError == nil {
            VStack(spacing: 10) {
                ProgressView()
                Text("正在订阅实时连接流…")
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = appState.connectionsError, appState.connectionRows.isEmpty {
            placeholderView(
                icon: "exclamationmark.triangle.fill",
                tint: .orange,
                title: "连接流订阅异常",
                subtitle: err
            )
        } else {
            let rows = filteredRows
            if rows.isEmpty {
                placeholderView(
                    icon: "arrow.left.arrow.right",
                    tint: .secondary,
                    title: emptyMessage,
                    subtitle: nil
                )
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 7) {
                        ForEach(rows.prefix(Self.displayLimit)) { row in
                            ConnectionRowCard(
                                row: row,
                                onOpen: {
                                    withAnimation(.snappy(duration: 0.22)) {
                                        selectedConnectionId = row.id
                                    }
                                },
                                onClose: { appState.closeConnection(id: row.id) }
                            )
                        }
                        if rows.count > Self.displayLimit {
                            Text("仅显示前 \(Self.displayLimit) 条（共 \(rows.count) 条）")
                                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                .foregroundStyle(.tertiary)
                                .padding(.vertical, 6)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 2)
                    .padding(.bottom, 10)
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

    private var emptyMessage: String {
        if !searchText.trimmingCharacters(in: .whitespaces).isEmpty {
            return "没有匹配的连接"
        }
        switch filter {
        case .active: return "暂无活跃连接"
        case .closed: return "暂无已关闭连接"
        case .all: return "暂无连接记录"
        }
    }
}

// MARK: - Connection Row Glass Card

private struct ConnectionRowCard: View {
    let row: ConnectionRow
    let onOpen: () -> Void
    let onClose: () -> Void

    @State private var rowHovered = false
    @State private var closeHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        let conn = row.connection
        let isUDP = conn.network.lowercased() == "udp"
        let protoTint: Color = isUDP ? .purple : Color(red: 0.22, green: 0.60, blue: 1.0)

        HStack(spacing: 8) {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        PillBadge(
                            text: conn.network.uppercased(),
                            tint: protoTint
                        )

                        Text(conn.displayTarget)
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        Spacer(minLength: 4)

                        StatusDotView(
                            color: row.isActive
                                ? Color(red: 0.18, green: 0.82, blue: 0.45)
                                : Color.secondary.opacity(0.45),
                            size: 5.5,
                            glowing: row.isActive
                        )
                    }

                    HStack(spacing: 6) {
                        if row.isActive {
                            HStack(spacing: 6) {
                                Label {
                                    Text("\(SingBoxFormatters.formatBytes(row.uplinkRate))/s")
                                } icon: {
                                    Image(systemName: "arrow.up")
                                        .foregroundStyle(Color(red: 0.24, green: 0.60, blue: 1.0))
                                }

                                Label {
                                    Text("\(SingBoxFormatters.formatBytes(row.downlinkRate))/s")
                                } icon: {
                                    Image(systemName: "arrow.down")
                                        .foregroundStyle(Color(red: 0.16, green: 0.80, blue: 0.50))
                                }
                            }
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        } else {
                            let duration = (row.closedAt ?? conn.createdAt) - conn.createdAt
                            Text("↑\(SingBoxFormatters.formatBytes(row.uplinkTotal)) ↓\(SingBoxFormatters.formatBytes(row.downlinkTotal)) · \(SingBoxFormatters.formatDurationMs(duration))")
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 4)

                        HStack(spacing: 3) {
                            Image(systemName: "arrow.turn.down.right")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(.tertiary)
                            Text(conn.primaryOutbound)
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .foregroundStyle(Color.accentColor.opacity(0.9))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .frame(maxWidth: 112, alignment: .trailing)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if row.isActive {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(closeHovered ? Color.red : Color.secondary)
                        .frame(width: 22, height: 22)
                        .background(
                            Circle()
                                .fill(
                                    closeHovered
                                        ? Color.red.opacity(0.16)
                                        : (isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.05))
                                )
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(TactilePillButtonStyle())
                .onHover { closeHovered = $0 }
                .help("关闭此连接")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(
                    isDark
                        ? Color.white.opacity(rowHovered ? 0.10 : 0.06)
                        : Color.white.opacity(rowHovered ? 0.86 : 0.66)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(
                    isDark
                        ? Color.white.opacity(rowHovered ? 0.18 : 0.08)
                        : Color.black.opacity(rowHovered ? 0.10 : 0.05),
                    lineWidth: 0.6
                )
        )
        .onHover { rowHovered = $0 }
    }
}

private struct ConnectionSortMenuButton: View {
    let sortMode: ConnectionSortMode
    let onSelect: (ConnectionSortMode) -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        Menu {
            ForEach(ConnectionSortMode.allCases) { mode in
                Button {
                    onSelect(mode)
                } label: {
                    HStack {
                        Text(mode.title)
                        if sortMode == mode {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text(sortMode.title)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5.5)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(
                        isDark
                            ? Color.white.opacity(isHovered ? 0.13 : 0.07)
                            : Color.white.opacity(isHovered ? 0.90 : 0.70)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(
                        isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.07),
                        lineWidth: 0.5
                    )
            )
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .onHover { isHovered = $0 }
    }
}

// MARK: - Connection Inspector Detail View

private struct ConnectionDetailView: View {
    let row: ConnectionRow
    let onBack: () -> Void
    let onCloseConnection: () -> Void

    @State private var backHovered = false
    @State private var closeHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        let conn = row.connection
        let chain = conn.displayChain
        let isUDP = conn.network.lowercased() == "udp"

        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button(action: onBack) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10.5, weight: .bold))
                        Text("连接列表")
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
                    text: row.isActive ? "活跃连接" : "已关闭",
                    tint: row.isActive ? Color(red: 0.18, green: 0.80, blue: 0.44) : .secondary
                )
            }
            .padding(.horizontal, 14)
            .padding(.top, 2)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    // Hero Summary Card
                    CardContainer(padding: 12, cornerRadius: 14, tint: isUDP ? .purple : .blue) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                PillBadge(
                                    text: conn.network.uppercased(),
                                    tint: isUDP ? .purple : .blue
                                )
                                if !conn.protocolName.isEmpty {
                                    PillBadge(text: conn.protocolName.uppercased(), tint: .teal)
                                }
                                Spacer()
                            }

                            Text(conn.displayTarget)
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .textSelection(.enabled)
                                .lineLimit(2)

                            HStack(spacing: 12) {
                                Label(
                                    SingBoxFormatters.formatBytes(row.uplinkTotal),
                                    systemImage: "arrow.up.circle.fill"
                                )
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(Color(red: 0.24, green: 0.60, blue: 1.0))

                                Label(
                                    SingBoxFormatters.formatBytes(row.downlinkTotal),
                                    systemImage: "arrow.down.circle.fill"
                                )
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(Color(red: 0.16, green: 0.80, blue: 0.50))
                            }
                        }
                    }

                    detailSection("路由与元数据", icon: "point.topleft.down.curvedto.point.bottomright.up") {
                        if conn.ipVersion > 0 {
                            detailLine("IP 版本", "IPv\(conn.ipVersion)")
                        }
                        detailLine("域名", conn.domain)
                        detailLine("目标地址", conn.destination)
                        detailLine("源地址", conn.source)
                        detailLine("入站", conn.inbound)
                        detailLine("入站类型", conn.inboundType)
                        detailLine("匹配规则", conn.rule)
                        detailLine("出站", conn.outbound)
                        detailLine("出站类型", SingBoxFormatters.proxyDisplayType(conn.outboundType))
                        if chain.count > 1 {
                            detailLine("代理链", chain.joined(separator: " → "))
                        }
                        detailLine("用户", conn.user)
                    }

                    detailSection("时间记录", icon: "clock") {
                        detailLine("创建时间", SingBoxFormatters.formatDateTime(milliseconds: conn.createdAt))
                        if let closedAt = row.closedAt {
                            detailLine("关闭时间", SingBoxFormatters.formatDateTime(milliseconds: closedAt))
                            detailLine("持续时长", SingBoxFormatters.formatDurationMs(closedAt - conn.createdAt))
                        }
                    }

                    if let process = conn.processInfo {
                        detailSection("进程信息", icon: "terminal") {
                            if !process.processPath.isEmpty {
                                detailLine("进程路径", "\(process.processPath) (\(process.processId))")
                            } else if process.processId > 0 {
                                detailLine("PID", "\(process.processId)")
                            }
                            detailLine("系统用户", process.userName)
                        }
                    }

                    if row.isActive {
                        Button(action: onCloseConnection) {
                            HStack(spacing: 6) {
                                Image(systemName: "xmark.circle.fill")
                                Text("关闭此连接")
                            }
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8.5)
                            .background(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(Color.red.opacity(closeHovered ? 0.18 : 0.11))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(
                                        Color.red.opacity(closeHovered ? 0.40 : 0.20),
                                        lineWidth: 0.65
                                    )
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(TactilePillButtonStyle())
                        .onHover { closeHovered = $0 }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 2)
                .padding(.bottom, 12)
            }
        }
    }

    private func detailSection<Content: View>(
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

    @ViewBuilder
    private func detailLine(_ label: String, _ value: String) -> some View {
        if !value.isEmpty {
            HStack(alignment: .top, spacing: 8) {
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 62, alignment: .leading)
                Text(value)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .multilineTextAlignment(.trailing)
            }
        }
    }
}
