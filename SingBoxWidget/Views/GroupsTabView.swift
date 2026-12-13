import SwiftUI

struct GroupsTabView: View {
    let appState: AppState

    @State private var searchText: String = ""
    @State private var testAllHovered: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    private var isFiltering: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var filteredGroups: [OutboundGroup] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return appState.groups }
        return appState.groups.compactMap { group in
            if group.tag.lowercased().contains(query) {
                return group
            }
            let matchingItems = group.items.filter { $0.tag.lowercased().contains(query) }
            guard !matchingItems.isEmpty else { return nil }
            var copy = group
            copy.items = matchingItems
            copy.isExpand = true
            return copy
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            toolbar
                .padding(.horizontal, 14)
                .padding(.top, 2)

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Spotlight Toolbar

    private var toolbar: some View {
        let isDark = colorScheme == .dark

        return HStack(spacing: 8) {
            GlassSearchField(placeholder: "搜索策略组或节点…", text: $searchText)

            Button {
                appState.urlTestAllGroups()
            } label: {
                HStack(spacing: 5) {
                    if appState.testingAllGroups {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Image(systemName: "bolt.badge.clock.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    Text("测速")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6.5)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(
                            isDark
                                ? Color.white.opacity(testAllHovered ? 0.14 : 0.08)
                                : Color.white.opacity(testAllHovered ? 0.90 : 0.72)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(
                            Color.accentColor.opacity(testAllHovered ? 0.42 : 0.20),
                            lineWidth: 0.6
                        )
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(TactilePillButtonStyle())
            .onHover { testAllHovered = $0 }
            .disabled(appState.testingAllGroups || appState.groups.isEmpty)
            .help("对所有策略组进行延迟测速")
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if !appState.groupsLoaded && appState.groupsError == nil {
            statePlaceholder(
                icon: nil,
                tint: .accentColor,
                title: "正在同步策略组…",
                subtitle: nil,
                showSpinner: true
            )
        } else if let err = appState.groupsError, appState.groups.isEmpty {
            statePlaceholder(
                icon: "exclamationmark.triangle.fill",
                tint: .orange,
                title: "加载策略组失败",
                subtitle: err,
                showSpinner: false
            )
        } else if filteredGroups.isEmpty {
            statePlaceholder(
                icon: isFiltering ? "magnifyingglass" : "point.3.connected.trianglepath.dotted",
                tint: .secondary,
                title: isFiltering ? "没有匹配的策略组或节点" : "暂无可用策略组",
                subtitle: isFiltering ? "请尝试更换搜索关键词" : nil,
                showSpinner: false
            )
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 9) {
                    ForEach(filteredGroups) { group in
                        GroupCardView(
                            group: group,
                            isFiltering: isFiltering,
                            appState: appState
                        )
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 2)
                .padding(.bottom, 10)
            }
        }
    }

    private func statePlaceholder(
        icon: String?,
        tint: Color,
        title: String,
        subtitle: String?,
        showSpinner: Bool
    ) -> some View {
        VStack(spacing: 10) {
            if showSpinner {
                ProgressView()
                    .controlSize(.regular)
            } else if let icon {
                ZStack {
                    Circle()
                        .fill(tint.opacity(0.13))
                        .frame(width: 48, height: 48)
                    Image(systemName: icon)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(tint)
                }
            }
            Text(title)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Group Bento Card

private struct GroupCardView: View {
    let group: OutboundGroup
    let isFiltering: Bool
    let appState: AppState

    @State private var headerHovered = false
    @Environment(\.colorScheme) private var colorScheme

    private var expanded: Bool {
        if isFiltering { return true }
        return appState.isGroupExpanded(group.tag)
    }

    private var selectedTag: String {
        appState.pendingSelections[group.tag] ?? group.selected
    }

    private var selectedItem: OutboundGroupItem? {
        group.items.first { $0.tag == selectedTag }
    }

    private var isTesting: Bool {
        appState.testingGroupTags.contains(group.tag)
    }

    private var groupVisual: (symbol: String, tint: Color) {
        switch group.type.lowercased() {
        case "selector":
            return ("hand.tap.fill", Color(red: 0.24, green: 0.58, blue: 1.0))
        case "urltest":
            return ("bolt.fill", Color(red: 0.16, green: 0.80, blue: 0.48))
        case "fallback":
            return ("shield.lefthalf.filled", .orange)
        case "loadbalance", "load-balance":
            return ("arrow.triangle.branch", .purple)
        default:
            return ("point.3.connected.trianglepath.dotted", .accentColor)
        }
    }

    var body: some View {
        CardContainer(padding: 11, cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 9) {
                headerRow

                if expanded {
                    nodeGrid
                } else if !group.items.isEmpty {
                    collapsedSpectrumBar
                }
            }
        }
    }

    private var headerRow: some View {
        let visual = groupVisual

        return HStack(spacing: 8) {
            Button {
                withAnimation(.snappy(duration: 0.24, extraBounce: 0.03)) {
                    appState.toggleGroupExpand(group: group)
                }
            } label: {
                HStack(spacing: 9) {
                    IconSquircleBadge(
                        systemImage: visual.symbol,
                        tint: visual.tint,
                        size: 30,
                        iconSize: 13
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(group.tag)
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            PillBadge(text: "\(group.items.count)", tint: .secondary)
                        }

                        HStack(spacing: 4) {
                            Text(SingBoxFormatters.proxyDisplayType(group.type))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)

                            if !selectedTag.isEmpty {
                                Text("·")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(.quaternary)

                                Text(selectedTag)
                                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(headerHovered ? Color.accentColor : Color.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)

                                if let delay = selectedItem?.urlTestDelay, delay > 0 {
                                    let tone = DelayTone.from(delayMs: delay)
                                    Text("\(delay)ms")
                                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(tone.color)
                                }
                            }
                        }
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(headerHovered ? .primary : .tertiary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .frame(width: 16, height: 16)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { headerHovered = $0 }

            HoverIconButton(
                systemImage: "speedometer",
                size: 26,
                iconSize: 11.5,
                tint: visual.tint,
                isSpinning: isTesting,
                helpText: "对该策略组进行延迟测速"
            ) {
                appState.urlTest(tag: group.tag)
            }
            .disabled(isTesting)
        }
    }

    // MARK: - Collapsed Latency Spectrum

    private var collapsedSpectrumBar: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 9, maximum: 11), spacing: 3.5)],
            alignment: .leading,
            spacing: 3.5
        ) {
            ForEach(group.items) { item in
                let hasDelay = item.urlTestDelay > 0
                let tone = DelayTone.from(delayMs: item.urlTestDelay)
                let isSelected = item.tag == selectedTag

                Capsule(style: .continuous)
                    .fill(hasDelay ? tone.color.opacity(isSelected ? 1.0 : 0.78) : Color.secondary.opacity(0.25))
                    .frame(width: isSelected ? 10 : 7, height: 4.5)
                    .overlay {
                        if isSelected {
                            Capsule(style: .continuous)
                                .strokeBorder(Color.white.opacity(0.85), lineWidth: 0.8)
                        }
                    }
                    .shadow(
                        color: isSelected && hasDelay ? tone.color.opacity(0.55) : .clear,
                        radius: 2.5
                    )
                    .frame(width: 10, height: 6)
                    .help(
                        hasDelay
                            ? "\(item.tag) · \(item.urlTestDelay)ms"
                            : item.tag
                    )
            }
        }
        .padding(.leading, 2)
    }

    // MARK: - Expanded 2-Column Bento Node Grid

    private var nodeGrid: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: 7),
                GridItem(.flexible(), spacing: 7),
            ],
            spacing: 7
        ) {
            ForEach(group.items) { item in
                let isSelected = item.tag == selectedTag
                NodeCellView(
                    item: item,
                    isSelected: isSelected,
                    selectable: group.selectable,
                    onSelect: {
                        guard group.selectable, !isSelected else { return }
                        withAnimation(.snappy(duration: 0.2)) {
                            appState.selectOutbound(groupTag: group.tag, outboundTag: item.tag)
                        }
                    },
                    onURLTest: {
                        appState.urlTest(tag: item.tag)
                    }
                )
            }
        }
        .padding(.top, 2)
    }
}

// MARK: - Individual Node Bento Tile

private struct NodeCellView: View {
    let item: OutboundGroupItem
    let isSelected: Bool
    let selectable: Bool
    let onSelect: () -> Void
    let onURLTest: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        let hasDelay = item.urlTestDelay > 0
        let tone = DelayTone.from(delayMs: item.urlTestDelay)

        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4.5) {
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    Text(item.tag)
                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium, design: .rounded))
                        .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.9))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                }

                HStack(spacing: 4) {
                    Text(SingBoxFormatters.proxyDisplayType(item.type))
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 2)

                    if hasDelay {
                        HStack(spacing: 3) {
                            Circle()
                                .fill(tone.color)
                                .frame(width: 4.5, height: 4.5)
                            Text("\(item.urlTestDelay)ms")
                                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(tone.color)
                        }
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(tone.color.opacity(isDark ? 0.16 : 0.11))
                        )
                    } else {
                        Text("--")
                            .font(.system(size: 9.5, design: .rounded))
                            .foregroundStyle(.quaternary)
                    }
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(tileBackground(isDark: isDark))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        tileBorder(isDark: isDark),
                        lineWidth: isSelected ? 1.1 : 0.55
                    )
            )
            .shadow(
                color: isSelected ? Color.accentColor.opacity(isDark ? 0.18 : 0.10) : .clear,
                radius: 4,
                x: 0,
                y: 1.5
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(TactilePillButtonStyle())
        .onHover { isHovered = $0 }
        .help(
            "\(item.tag) · \(SingBoxFormatters.proxyDisplayType(item.type))"
                + (hasDelay ? " (\(item.urlTestDelay)ms)" : "")
        )
        .contextMenu {
            if selectable && !isSelected {
                Button("切换到此节点") {
                    onSelect()
                }
            }
            Button("延迟测速") {
                onURLTest()
            }
        }
    }

    private func tileBackground(isDark: Bool) -> AnyShapeStyle {
        if isSelected {
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        Color.accentColor.opacity(isDark ? 0.24 : 0.16),
                        Color.accentColor.opacity(isDark ? 0.11 : 0.07),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }
        if isHovered && selectable {
            return AnyShapeStyle(isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.055))
        }
        return AnyShapeStyle(isDark ? Color.black.opacity(0.20) : Color.black.opacity(0.03))
    }

    private func tileBorder(isDark: Bool) -> Color {
        if isSelected {
            return Color.accentColor.opacity(0.75)
        }
        if isHovered && selectable {
            return isDark ? Color.white.opacity(0.20) : Color.black.opacity(0.12)
        }
        return isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.05)
    }
}
