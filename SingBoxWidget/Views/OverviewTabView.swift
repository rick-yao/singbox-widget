import SwiftUI

struct OverviewTabView: View {
    let appState: AppState

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                trafficRow

                if appState.clashModeList.count > 1 {
                    clashModeCard
                }

                metricsCard

                quickActionsRow
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
    }

    private var trafficRow: some View {
        HStack(spacing: 8) {
            trafficCard(
                title: "上传",
                symbol: "arrow.up.circle.fill",
                tint: .blue,
                rate: appState.status?.trafficAvailable == true
                    ? SingBoxFormatters.formatRate(appState.status?.uplink ?? 0)
                    : "--",
                total: appState.status?.trafficAvailable == true
                    ? SingBoxFormatters.formatBytes(appState.status?.uplinkTotal ?? 0)
                    : "--",
                history: appState.uplinkHistory
            )
            trafficCard(
                title: "下载",
                symbol: "arrow.down.circle.fill",
                tint: .green,
                rate: appState.status?.trafficAvailable == true
                    ? SingBoxFormatters.formatRate(appState.status?.downlink ?? 0)
                    : "--",
                total: appState.status?.trafficAvailable == true
                    ? SingBoxFormatters.formatBytes(appState.status?.downlinkTotal ?? 0)
                    : "--",
                history: appState.downlinkHistory
            )
        }
    }

    private func trafficCard(
        title: String,
        symbol: String,
        tint: Color,
        rate: String,
        total: String,
        history: [Int64]
    ) -> some View {
        CardContainer(padding: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: symbol)
                        .font(.system(size: 12))
                        .foregroundStyle(tint)
                    Text(title)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                Text(rate)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text("总计 \(total)")
                    .font(.system(size: 10))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                SparklineChartView(values: history, tint: tint)
                    .frame(height: 28)
            }
        }
    }

    private var clashModeCard: some View {
        CardContainer(padding: 10) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.triangle.branch")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text("运行模式")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                HStack(spacing: 6) {
                    ForEach(appState.clashModeList, id: \.self) { mode in
                        let selected = appState.displayedClashMode == mode
                        Button {
                            guard !selected else { return }
                            appState.setClashMode(mode)
                        } label: {
                            Text(modeDisplayTitle(mode))
                                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(selected ? Color.accentColor : Color.primary.opacity(0.05))
                                )
                                .foregroundStyle(selected ? Color.white : Color.primary)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var metricsCard: some View {
        CardContainer(padding: 10) {
            VStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "cpu")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text("运行状态")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 8),
                        GridItem(.flexible(), spacing: 8),
                    ],
                    spacing: 8
                ) {
                    metricItem(
                        label: "内存占用",
                        value: appState.status.map { SingBoxFormatters.formatMemoryBytes($0.memory) } ?? "--"
                    )
                    metricItem(
                        label: "Goroutines",
                        value: appState.status.map { "\($0.goroutines)" } ?? "--"
                    )
                    metricItem(
                        label: "入站连接",
                        value: appState.status.map { "\($0.connectionsIn)" } ?? "--"
                    )
                    metricItem(
                        label: "出站连接",
                        value: appState.status.map { "\($0.connectionsOut)" } ?? "--"
                    )
                }
            }
        }
    }

    private func metricItem(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }

    private var quickActionsRow: some View {
        HStack(spacing: 8) {
            Button {
                appState.urlTestAllGroups()
            } label: {
                HStack(spacing: 5) {
                    if appState.testingAllGroups {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Image(systemName: "speedometer")
                            .font(.system(size: 12))
                    }
                    Text("全部测速")
                        .font(.system(size: 12, weight: .medium))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(appState.testingAllGroups)

            Button {
                appState.closeAllConnections()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "xmark.circle")
                        .font(.system(size: 12))
                    Text("关闭全部连接")
                        .font(.system(size: 12, weight: .medium))
                }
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

    private func modeDisplayTitle(_ mode: String) -> String {
        switch mode.lowercased() {
        case "rule": return "规则"
        case "global": return "全局"
        case "direct": return "直连"
        default: return mode
        }
    }
}
