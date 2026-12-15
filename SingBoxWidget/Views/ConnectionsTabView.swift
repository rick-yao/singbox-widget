import SwiftUI

struct ConnectionsTabView: View {
    let appState: AppState

    @Namespace private var filterNamespace
    @State private var searchText: String = ""
    @State private var selectedConnectionId: String?
    @State private var expandedRuleKeys: Set<String> = []
    @Environment(\.colorScheme) private var colorScheme

    private var filter: ConnectionStateFilter { appState.connectionStateFilter }
    private var sortMode: ConnectionSortMode { appState.connectionSortMode }

    private static let displayLimit = 300

    private var stateCounts: (active: Int, closed: Int, all: Int, byRule: Int) {
        let active = appState.activeConnectionCount
        let closed = appState.closedConnectionCount
        let ruleCount: Int
        if !appState.routingRules.isEmpty {
            ruleCount = appState.routingRules.reduce(0) { $0 + ($1.isProtocolActionOnly ? 0 : 1) }
        } else {
            var distinctRules: Set<String> = []
            for row in appState.connectionRows.values where row.isActive {
                let raw = row.connection.rule.trimmingCharacters(in: .whitespacesAndNewlines)
                distinctRules.insert(raw.isEmpty ? "final" : raw)
            }
            ruleCount = distinctRules.count
        }
        return (active, closed, active + closed, ruleCount)
    }

    private var ruleGroups: [ConnectionRuleGroup] {
        ConnectionRuleGroup.buildGroups(
            connections: appState.connectionRows.values,
            configuredRules: appState.routingRules,
            searchText: searchText,
            sortMode: sortMode
        )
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
                GlassSearchField(placeholder: L("搜索域名、目标、出站或规则…", "Search domain, destination, outbound, or rule…"), text: $searchText)

                HoverIconButton(
                    systemImage: "trash",
                    size: 30,
                    iconSize: 12,
                    tint: .red,
                    helpText: L("关闭全部活跃连接", "Close all active connections")
                ) {
                    appState.closeAllConnections()
                }
            }

            HStack(spacing: 8) {
                // Sliding glass state filter bar
                ProportionalTabBarLayout(spacing: 2) {
                    ForEach(ConnectionStateFilter.allCases) { option in
                        filterPillButton(option, counts: counts, isDark: isDark)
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

    private func filterPillButton(
        _ option: ConnectionStateFilter,
        counts: (active: Int, closed: Int, all: Int, byRule: Int),
        isDark: Bool
    ) -> some View {
        let isSelected = filter == option
        let count = countForFilter(option, counts: counts)
        return Button {
            withAnimation(.snappy(duration: 0.22, extraBounce: 0.04)) {
                appState.setConnectionStateFilter(option)
            }
        } label: {
            ZStack {
                filterPillLabel(title: option.title, count: count, weight: .semibold, isSelected: isSelected)
                    .hidden()
                    .accessibilityHidden(true)
                filterPillLabel(title: option.title, count: count, weight: isSelected ? .semibold : .medium, isSelected: isSelected)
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

    @ViewBuilder
    private func filterPillLabel(title: String, count: Int, weight: Font.Weight, isSelected: Bool) -> some View {
        HStack(spacing: 3) {
            Text(title)
                .font(.system(size: 11, weight: weight, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            if count > 0 {
                Text("\(count)")
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .lineLimit(1)
            }
        }
    }

    private func countForFilter(
        _ option: ConnectionStateFilter,
        counts: (active: Int, closed: Int, all: Int, byRule: Int)
    ) -> Int {
        switch option {
        case .active: return counts.active
        case .closed: return counts.closed
        case .all: return counts.all
        case .byRule: return counts.byRule
        }
    }

    // MARK: - List Content

    @ViewBuilder
    private var listContent: some View {
        if appState.connectionsUnsupported {
            placeholderView(
                icon: "info.circle.fill",
                tint: .secondary,
                title: L("连接追踪不可用", "Connection Tracking Unavailable"),
                subtitle: L("需要在远程 sing-box 配置中启用 Clash API 才可查看实时连接。", "Enable Clash API in your remote sing-box config to inspect live connections.")
            )
        } else if !appState.connectionsLoaded && appState.connectionsError == nil {
            VStack(spacing: 10) {
                ProgressView()
                Text(L("正在订阅实时连接流…", "Subscribing to live connections…"))
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = appState.connectionsError, appState.connectionRows.isEmpty {
            placeholderView(
                icon: "exclamationmark.triangle.fill",
                tint: .orange,
                title: L("连接流订阅异常", "Connection Stream Error"),
                subtitle: err
            )
        } else if filter == .byRule {
            byRuleListContent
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
                            Text(L("仅显示前 \(Self.displayLimit) 条（共 \(rows.count) 条）", "Showing first \(Self.displayLimit) of \(rows.count)"))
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

    @ViewBuilder
    private var byRuleListContent: some View {
        let groups = ruleGroups
        if groups.isEmpty {
            placeholderView(
                icon: "line.3.horizontal.decrease.circle",
                tint: .secondary,
                title: emptyMessage,
                subtitle: nil
            )
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 7) {
                    ForEach(groups) { group in
                        ConnectionRuleGroupCard(
                            group: group,
                            isExpanded: expandedRuleKeys.contains(group.id),
                            onToggleExpand: {
                                guard !group.rows.isEmpty else { return }
                                withAnimation(.snappy(duration: 0.22)) {
                                    if expandedRuleKeys.contains(group.id) {
                                        expandedRuleKeys.remove(group.id)
                                    } else {
                                        expandedRuleKeys.insert(group.id)
                                    }
                                }
                            },
                            onOpenConnection: { rowId in
                                withAnimation(.snappy(duration: 0.22)) {
                                    selectedConnectionId = rowId
                                }
                            },
                            onCloseConnection: { rowId in
                                appState.closeConnection(id: rowId)
                            }
                        )
                    }

                    if appState.activeResolvedAPIMode == .singbox {
                        Text(L("原生模式仅显示当前有活跃连接命中的规则", "Native mode shows rules matched by active connections"))
                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.tertiary)
                            .padding(.top, 4)
                            .padding(.bottom, 2)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 2)
                .padding(.bottom, 10)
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
            return L("没有匹配的连接", "No matching connections")
        }
        switch filter {
        case .active: return L("暂无活跃连接", "No active connections")
        case .closed: return L("暂无已关闭连接", "No closed connections")
        case .all: return L("暂无连接记录", "No connections")
        case .byRule: return L("暂无匹配的规则或连接", "No matching rules or connections")
        }
    }
}

// MARK: - Expandable Rule Group Card

private struct ConnectionRuleGroupCard: View {
    let group: ConnectionRuleGroup
    let isExpanded: Bool
    let onToggleExpand: () -> Void
    let onOpenConnection: (String) -> Void
    let onCloseConnection: (String) -> Void

    @State private var headerHovered = false
    @Environment(\.colorScheme) private var colorScheme

    private static let expandedDisplayLimit = 100

    private var targetTint: Color {
        let lower = group.targetLabel.lowercased()
        if lower == "direct" {
            return Color(red: 0.16, green: 0.78, blue: 0.48)
        }
        if lower == "reject" || lower == "block" {
            return .red
        }
        return .accentColor
    }

    var body: some View {
        let isDark = colorScheme == .dark
        let hasHits = !group.rows.isEmpty
        let cardFill: Color = isDark
            ? Color.white.opacity(hasHits ? (headerHovered ? 0.10 : 0.065) : 0.035)
            : Color.white.opacity(hasHits ? (headerHovered ? 0.88 : 0.68) : 0.45)

        VStack(spacing: 0) {
            ruleHeader(hasHits: hasHits, isDark: isDark)

            if isExpanded && hasHits {
                Divider()
                    .opacity(0.45)
                    .padding(.horizontal, 10)

                ruleExpandedRows
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(
                    isDark
                        ? Color.white.opacity(headerHovered && hasHits ? 0.18 : 0.08)
                        : Color.black.opacity(headerHovered && hasHits ? 0.10 : 0.05),
                    lineWidth: 0.6
                )
        )
    }

    private func ruleHeader(hasHits: Bool, isDark: Bool) -> some View {
        let totalRate = group.totalUplinkRate + group.totalDownlinkRate

        return Button(action: onToggleExpand) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(group.conditionTitle)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(hasHits ? .primary : .secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    HStack(spacing: 6) {
                        if !group.targetLabel.isEmpty {
                            PillBadge(text: group.targetLabel, tint: targetTint)
                        }

                        if totalRate > 0 {
                            Text("↑\(SingBoxFormatters.formatBytes(group.totalUplinkRate))/s ↓\(SingBoxFormatters.formatBytes(group.totalDownlinkRate))/s")
                                .font(.system(size: 9.5, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        } else if !hasHits {
                            Text(L("暂无命中", "No hits"))
                                .font(.system(size: 9.5, weight: .medium, design: .rounded))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }

                Spacer(minLength: 4)

                Text("\(group.activeCount)")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(hasHits ? Color.accentColor : Color.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(
                                hasHits
                                    ? Color.accentColor.opacity(isDark ? 0.22 : 0.14)
                                    : Color.primary.opacity(isDark ? 0.08 : 0.05)
                            )
                    )

                if hasHits {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8.5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!hasHits)
        .onHover { headerHovered = $0 }
        .help(group.rawRuleText)
    }

    private var ruleExpandedRows: some View {
        LazyVStack(spacing: 6) {
            ForEach(group.rows.prefix(Self.expandedDisplayLimit)) { row in
                ConnectionRowCard(
                    row: row,
                    onOpen: { onOpenConnection(row.id) },
                    onClose: { onCloseConnection(row.id) }
                )
            }
            if group.rows.count > Self.expandedDisplayLimit {
                Text(L("仅显示前 \(Self.expandedDisplayLimit) 条（共 \(group.rows.count) 条）", "Showing first \(Self.expandedDisplayLimit) of \(group.rows.count)"))
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 2)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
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
        let cardFill: Color = isDark
            ? Color.white.opacity(rowHovered ? 0.10 : 0.06)
            : Color.white.opacity(rowHovered ? 0.86 : 0.66)

        HStack(spacing: 8) {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 5) {
                    rowHeader(conn: conn, protoTint: protoTint)
                    rowMetrics(conn: conn)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if row.isActive {
                closeButton(isDark: isDark)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(cardFill)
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

    private func rowHeader(conn: DaemonConnection, protoTint: Color) -> some View {
        let dotColor: Color = row.isActive
            ? Color(red: 0.18, green: 0.82, blue: 0.45)
            : Color.secondary.opacity(0.45)

        return HStack(spacing: 6) {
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
                color: dotColor,
                size: 5.5,
                glowing: row.isActive
            )
        }
    }

    private func rowMetrics(conn: DaemonConnection) -> some View {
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

    private func closeButton(isDark: Bool) -> some View {
        let iconTint: Color = closeHovered ? Color.red : Color.secondary
        let circleFill: Color = closeHovered
            ? Color.red.opacity(0.16)
            : (isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.05))

        return Button(action: onClose) {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(iconTint)
                .frame(width: 22, height: 22)
                .background(Circle().fill(circleFill))
                .contentShape(Circle())
        }
        .buttonStyle(TactilePillButtonStyle())
        .onHover { closeHovered = $0 }
        .help(L("关闭此连接", "Close connection"))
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
                        Text(L("连接列表", "Connections"))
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
                    text: row.isActive ? L("活跃连接", "Active") : L("已关闭", "Closed"),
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

                    detailSection(L("路由与元数据", "Routing & Metadata"), icon: "point.topleft.down.curvedto.point.bottomright.up") {
                        if conn.ipVersion > 0 {
                            detailLine(L("IP 版本", "IP Version"), "IPv\(conn.ipVersion)")
                        }
                        detailLine(L("域名", "Domain"), conn.domain)
                        detailLine(L("目标地址", "Destination"), conn.destination)
                        detailLine(L("源地址", "Source"), conn.source)
                        detailLine(L("入站", "Inbound"), conn.inbound)
                        detailLine(L("入站类型", "Inbound Type"), conn.inboundType)
                        detailLine(L("匹配规则", "Rule"), conn.rule)
                        detailLine(L("出站", "Outbound"), conn.outbound)
                        detailLine(L("出站类型", "Outbound Type"), SingBoxFormatters.proxyDisplayType(conn.outboundType))
                        if chain.count > 1 {
                            detailLine(L("代理链", "Chain"), chain.joined(separator: " → "))
                        }
                        detailLine(L("用户", "User"), conn.user)
                    }

                    detailSection(L("时间记录", "Timestamps"), icon: "clock") {
                        detailLine(L("创建时间", "Created"), SingBoxFormatters.formatDateTime(milliseconds: conn.createdAt))
                        if let closedAt = row.closedAt {
                            detailLine(L("关闭时间", "Closed"), SingBoxFormatters.formatDateTime(milliseconds: closedAt))
                            detailLine(L("持续时长", "Duration"), SingBoxFormatters.formatDurationMs(closedAt - conn.createdAt))
                        }
                    }

                    if let process = conn.processInfo {
                        detailSection(L("进程信息", "Process"), icon: "terminal") {
                            if !process.processPath.isEmpty {
                                detailLine(L("进程路径", "Path"), "\(process.processPath) (\(process.processId))")
                            } else if process.processId > 0 {
                                detailLine("PID", "\(process.processId)")
                            }
                            detailLine(L("系统用户", "OS User"), process.userName)
                        }
                    }

                    if row.isActive {
                        Button(action: onCloseConnection) {
                            HStack(spacing: 6) {
                                Image(systemName: "xmark.circle.fill")
                                Text(L("关闭此连接", "Close Connection"))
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
