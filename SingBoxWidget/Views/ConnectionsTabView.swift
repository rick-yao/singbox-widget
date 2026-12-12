import SwiftUI

struct ConnectionsTabView: View {
    let appState: AppState

    @State private var filter: ConnectionStateFilter = .active
    @State private var sortMode: ConnectionSortMode = .date
    @State private var searchText: String = ""
    @State private var selectedConnectionId: String?

    private static let displayLimit = 300

    private var filteredRows: [ConnectionRow] {
        var rows: [ConnectionRow] = []
        rows.reserveCapacity(appState.connectionRows.count)

        for row in appState.connectionRows.values {
            switch filter {
            case .active where !row.isActive:
                continue
            case .closed where row.isActive:
                continue
            default:
                break
            }
            if !SingBoxFormatters.matchesConnectionSearch(row, query: searchText) {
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
                onBack: { self.selectedConnectionId = nil },
                onCloseConnection: {
                    appState.closeConnection(id: detailRow.id)
                    self.selectedConnectionId = nil
                }
            )
        } else {
            listView
        }
    }

    private var listView: some View {
        VStack(spacing: 0) {
            controlsBar
            Divider()
            listContent
        }
    }

    private var controlsBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    TextField("搜索域名、目标、出站或规则", text: $searchText)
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

                Button {
                    appState.closeAllConnections()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .frame(width: 26, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.red.opacity(0.1))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("关闭全部活跃连接")
            }

            HStack(spacing: 6) {
                Picker("", selection: $filter) {
                    ForEach(ConnectionStateFilter.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)

                Menu {
                    ForEach(ConnectionSortMode.allCases) { mode in
                        Button {
                            sortMode = mode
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
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 10))
                        Text(sortMode.title)
                            .font(.system(size: 10.5))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    )
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var listContent: some View {
        if appState.connectionsUnsupported {
            VStack(spacing: 8) {
                Image(systemName: "info.circle")
                    .font(.system(size: 22))
                    .foregroundStyle(.secondary)
                Text("连接追踪不可用")
                    .font(.system(size: 12, weight: .semibold))
                Text("需要在远程 sing-box 配置中启用 Clash API 才可查看实时连接。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !appState.connectionsLoaded && appState.connectionsError == nil {
            VStack(spacing: 8) {
                ProgressView()
                Text("正在订阅连接流…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = appState.connectionsError, appState.connectionRows.isEmpty {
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
        } else {
            let rows = filteredRows
            if rows.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 20))
                        .foregroundStyle(.secondary)
                    Text(emptyMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(rows.prefix(Self.displayLimit)) { row in
                            ConnectionRowCard(
                                row: row,
                                onOpen: { selectedConnectionId = row.id },
                                onClose: { appState.closeConnection(id: row.id) }
                            )
                        }
                        if rows.count > Self.displayLimit {
                            Text("仅显示前 \(Self.displayLimit) 条（共 \(rows.count) 条）")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 6)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
            }
        }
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

private struct ConnectionRowCard: View {
    let row: ConnectionRow
    let onOpen: () -> Void
    let onClose: () -> Void

    var body: some View {
        let conn = row.connection
        let chain = conn.displayChain

        HStack(spacing: 6) {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        PillBadge(
                            text: conn.network.uppercased(),
                            tint: conn.network.lowercased() == "udp" ? .purple : .blue
                        )
                        Text(conn.displayTarget)
                            .font(.system(size: 11.5, weight: .medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 4)
                        StatusDotView(color: row.isActive ? .green : .secondary, size: 6)
                    }

                    HStack(spacing: 6) {
                        if row.isActive {
                            Text("↑\(SingBoxFormatters.formatBytes(row.uplinkRate))/s ↓\(SingBoxFormatters.formatBytes(row.downlinkRate))/s")
                                .font(.system(size: 10))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        } else {
                            let duration = (row.closedAt ?? conn.createdAt) - conn.createdAt
                            Text("↑\(SingBoxFormatters.formatBytes(row.uplinkTotal)) ↓\(SingBoxFormatters.formatBytes(row.downlinkTotal)) · \(SingBoxFormatters.formatDurationMs(duration))")
                                .font(.system(size: 10))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 4)

                        Text(chain.first ?? conn.outbound)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if row.isActive {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .background(
                            Circle()
                                .fill(Color.primary.opacity(0.06))
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("关闭此连接")
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.75))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
        )
    }
}

private struct ConnectionDetailView: View {
    let row: ConnectionRow
    let onBack: () -> Void
    let onCloseConnection: () -> Void

    var body: some View {
        let conn = row.connection
        let chain = conn.displayChain

        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button(action: onBack) {
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .semibold))
                        Text("连接列表")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                PillBadge(
                    text: row.isActive ? "活跃" : "已关闭",
                    tint: row.isActive ? .green : .red
                )
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    detailSection("流量与时间") {
                        detailLine("创建时间", SingBoxFormatters.formatDateTime(milliseconds: conn.createdAt))
                        if let closedAt = row.closedAt {
                            detailLine("关闭时间", SingBoxFormatters.formatDateTime(milliseconds: closedAt))
                            detailLine("持续时长", SingBoxFormatters.formatDurationMs(closedAt - conn.createdAt))
                        }
                        detailLine("上传流量", SingBoxFormatters.formatBytes(row.uplinkTotal))
                        detailLine("下载流量", SingBoxFormatters.formatBytes(row.downlinkTotal))
                    }

                    detailSection("路由与元数据") {
                        detailLine("网络协议", conn.network.uppercased())
                        if conn.ipVersion > 0 {
                            detailLine("IP 版本", "IPv\(conn.ipVersion)")
                        }
                        detailLine("域名", conn.domain)
                        detailLine("目标地址", conn.destination)
                        detailLine("源地址", conn.source)
                        detailLine("协议识别", conn.protocolName)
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

                    if let process = conn.processInfo {
                        detailSection("进程信息") {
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
                            HStack(spacing: 5) {
                                Image(systemName: "xmark.circle")
                                Text("关闭此连接")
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
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
        }
    }

    private func detailSection<Content: View>(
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

    @ViewBuilder
    private func detailLine(_ label: String, _ value: String) -> some View {
        if !value.isEmpty {
            HStack(alignment: .top, spacing: 8) {
                Text(label)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(width: 60, alignment: .leading)
                Text(value)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .multilineTextAlignment(.trailing)
            }
        }
    }
}
