import SwiftUI

struct OverviewTabView: View {
    let appState: AppState

    @Namespace private var modeNamespace
    @Environment(\.colorScheme) private var colorScheme

    private let uploadTint = Color(red: 0.22, green: 0.60, blue: 1.0)
    private let downloadTint = Color(red: 0.16, green: 0.80, blue: 0.50)

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 11) {
                trafficBentoRow

                if appState.clashModeList.count > 1 {
                    clashModeModule
                }

                telemetryBentoGrid

                quickActionsRow
            }
            .padding(.horizontal, 14)
            .padding(.top, 4)
            .padding(.bottom, 10)
        }
    }

    // MARK: - Dual Hero Speed Bento Cards

    private var trafficBentoRow: some View {
        let trafficReady = appState.status?.trafficAvailable == true
        return HStack(spacing: 10) {
            speedHeroCard(
                title: L("上传速率", "Uplink"),
                symbol: "arrow.up.right",
                tint: uploadTint,
                bytesPerSec: trafficReady ? (appState.status?.uplink ?? 0) : nil,
                totalText: trafficReady
                    ? SingBoxFormatters.formatBytes(appState.status?.uplinkTotal ?? 0)
                    : "--",
                history: appState.uplinkHistory
            )

            speedHeroCard(
                title: L("下载速率", "Downlink"),
                symbol: "arrow.down.left",
                tint: downloadTint,
                bytesPerSec: trafficReady ? (appState.status?.downlink ?? 0) : nil,
                totalText: trafficReady
                    ? SingBoxFormatters.formatBytes(appState.status?.downlinkTotal ?? 0)
                    : "--",
                history: appState.downlinkHistory
            )
        }
    }

    private func speedHeroCard(
        title: String,
        symbol: String,
        tint: Color,
        bytesPerSec: Int64?,
        totalText: String,
        history: [Int64]
    ) -> some View {
        let split = splitRateParts(bytesPerSec)

        return CardContainer(padding: 12, cornerRadius: 14, tint: tint) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    IconSquircleBadge(systemImage: symbol, tint: tint, size: 24, iconSize: 11)
                    Text(title)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }

                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(split.number)
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    if !split.unit.isEmpty {
                        Text(split.unit)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 4) {
                    Text(L("累计", "Total"))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    Text(totalText)
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                SparklineChartView(values: history, tint: tint)
                    .frame(height: 34)
                    .padding(.top, 2)
            }
        }
    }

    private func splitRateParts(_ bytesPerSec: Int64?) -> (number: String, unit: String) {
        guard let bytesPerSec else { return ("--", "") }
        let formatted = SingBoxFormatters.formatBytes(bytesPerSec)
        let parts = formatted.split(separator: " ", maxSplits: 1)
        if parts.count == 2 {
            return (String(parts[0]), "\(parts[1])/s")
        }
        return (formatted, "/s")
    }

    // MARK: - Control Center Mode Switcher

    private var clashModeModule: some View {
        let isDark = colorScheme == .dark

        return CardContainer(padding: 11, cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.branch")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                    Text(L("路由模式", "Clash Mode"))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                HStack(spacing: 4) {
                    ForEach(appState.clashModeList, id: \.self) { mode in
                        let selected = appState.displayedClashMode == mode
                        Button {
                            guard !selected else { return }
                            withAnimation(.snappy(duration: 0.24, extraBounce: 0.05)) {
                                appState.setClashMode(mode)
                            }
                        } label: {
                            HStack(spacing: 4.5) {
                                Image(systemName: modeSymbol(mode))
                                    .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                Text(modeDisplayTitle(mode))
                                    .font(.system(size: 12, weight: selected ? .semibold : .medium, design: .rounded))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6.5)
                            .background {
                                if selected {
                                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                        .fill(Color.accentColor.gradient)
                                        .shadow(
                                            color: Color.accentColor.opacity(0.32),
                                            radius: 5,
                                            x: 0,
                                            y: 2
                                        )
                                        .matchedGeometryEffect(id: "clashModePill", in: modeNamespace)
                                }
                            }
                            .foregroundStyle(selected ? Color.white : Color.primary.opacity(0.85))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3.5)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(isDark ? Color.black.opacity(0.24) : Color.black.opacity(0.05))
                )
            }
        }
    }

    // MARK: - 2x2 Bento System Telemetry

    private var telemetryBentoGrid: some View {
        let detailed = appState.activeResolvedAPIMode.supportsDetailedRuntimeMetrics
        let memoryValue: String = {
            guard let status = appState.status else { return "--" }
            if !detailed && status.memory == 0 {
                return "--"
            }
            return SingBoxFormatters.formatMemoryBytes(status.memory)
        }()

        return LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: 10),
                GridItem(.flexible(), spacing: 10),
            ],
            spacing: 10
        ) {
            telemetryTile(
                icon: "memorychip",
                tint: .purple,
                label: L("内存占用", "Memory"),
                value: memoryValue
            )
            if detailed {
                telemetryTile(
                    icon: "bolt.horizontal.fill",
                    tint: .orange,
                    label: L("活跃协程", "Goroutines"),
                    value: appState.status.map { "\($0.goroutines)" } ?? "--"
                )
                telemetryTile(
                    icon: "arrow.down.circle",
                    tint: .cyan,
                    label: L("入站连接", "Inbound"),
                    value: appState.status.map { "\($0.connectionsIn)" } ?? "--"
                )
                telemetryTile(
                    icon: "arrow.up.circle",
                    tint: .indigo,
                    label: L("出站连接", "Outbound"),
                    value: appState.status.map { "\($0.connectionsOut)" } ?? "--"
                )
            } else {
                telemetryTile(
                    icon: "arrow.left.arrow.right.circle",
                    tint: .cyan,
                    label: L("活跃连接", "Active Connections"),
                    value: appState.status.map { "\($0.connectionsIn)" } ?? "--"
                )
            }
        }
    }

    private func telemetryTile(icon: String, tint: Color, label: String, value: String) -> some View {
        CardContainer(padding: 10, cornerRadius: 12) {
            HStack(spacing: 9) {
                IconSquircleBadge(systemImage: icon, tint: tint, size: 28, iconSize: 12.5)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(label)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(value)
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
        }
    }

    // MARK: - Tactile Quick Action Pills

    private var quickActionsRow: some View {
        HStack(spacing: 10) {
            OverviewQuickActionButton(
                title: L("全部测速", "Test All"),
                symbol: "bolt.badge.clock.fill",
                tint: .accentColor,
                isDestructive: false,
                isLoading: appState.testingAllGroups
            ) {
                appState.urlTestAllGroups()
            }

            OverviewQuickActionButton(
                title: L("清空连接", "Close All"),
                symbol: "xmark.circle.fill",
                tint: .red,
                isDestructive: true,
                isLoading: false
            ) {
                appState.closeAllConnections()
            }
        }
    }

    private func modeDisplayTitle(_ mode: String) -> String {
        switch mode.lowercased() {
        case "rule": return L("规则", "Rule")
        case "global": return L("全局", "Global")
        case "direct": return L("直连", "Direct")
        default: return mode
        }
    }

    private func modeSymbol(_ mode: String) -> String {
        switch mode.lowercased() {
        case "rule": return "shield.lefthalf.filled"
        case "global": return "globe"
        case "direct": return "paperplane.fill"
        default: return "circle.grid.cross"
        }
    }
}

private struct OverviewQuickActionButton: View {
    let title: String
    let symbol: String
    let tint: Color
    let isDestructive: Bool
    let isLoading: Bool
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        Button(action: action) {
            HStack(spacing: 6) {
                if isLoading {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(tint)
                }
                Text(title)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(isDestructive ? tint : .primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8.5)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(
                        isDestructive
                            ? tint.opacity(isHovered ? 0.18 : 0.11)
                            : (isDark
                                ? Color.white.opacity(isHovered ? 0.13 : 0.075)
                                : Color.white.opacity(isHovered ? 0.88 : 0.70))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        tint.opacity(isHovered ? 0.42 : 0.20),
                        lineWidth: 0.65
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(TactilePillButtonStyle())
        .onHover { isHovered = $0 }
        .disabled(isLoading)
    }
}
