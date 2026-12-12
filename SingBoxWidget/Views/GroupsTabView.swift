import SwiftUI

struct GroupsTabView: View {
    let appState: AppState
    @State private var searchText: String = ""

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
        VStack(spacing: 0) {
            toolbar
            Divider()
            content
        }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField("筛选策略组或节点", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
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
                appState.urlTestAllGroups()
            } label: {
                HStack(spacing: 4) {
                    if appState.testingAllGroups {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Image(systemName: "speedometer")
                            .font(.system(size: 11))
                    }
                    Text("全部测速")
                        .font(.system(size: 11, weight: .medium))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(appState.testingAllGroups || appState.groups.isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var content: some View {
        if !appState.groupsLoaded && appState.groupsError == nil {
            VStack(spacing: 8) {
                ProgressView()
                Text("正在加载策略组…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = appState.groupsError, appState.groups.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 22))
                    .foregroundStyle(.orange)
                Text(err)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if filteredGroups.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "tray")
                    .font(.system(size: 22))
                    .foregroundStyle(.secondary)
                Text(searchText.isEmpty ? "暂无可用策略组" : "没有匹配的策略组或节点")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(filteredGroups) { group in
                        GroupCardView(
                            group: group,
                            isFiltering: !searchText.trimmingCharacters(in: .whitespaces).isEmpty,
                            appState: appState
                        )
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
    }
}

private struct GroupCardView: View {
    let group: OutboundGroup
    let isFiltering: Bool
    let appState: AppState

    private var expanded: Bool {
        if isFiltering { return true }
        return appState.isGroupExpanded(group.tag)
    }

    private var selectedTag: String {
        appState.pendingSelections[group.tag] ?? group.selected
    }

    private var isTesting: Bool {
        appState.testingGroupTags.contains(group.tag)
    }

    var body: some View {
        CardContainer(padding: 9) {
            VStack(alignment: .leading, spacing: 8) {
                header
                if expanded {
                    nodeGrid
                } else {
                    collapsedDots
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Button {
                appState.toggleGroupExpand(group: group)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 12)
                    Text(group.tag)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Text(SingBoxFormatters.proxyDisplayType(group.type))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if !expanded && !selectedTag.isEmpty {
                        Text(selectedTag)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: 110, alignment: .trailing)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            PillBadge(text: "\(group.items.count)")

            Button {
                appState.urlTest(tag: group.tag)
            } label: {
                Group {
                    if isTesting {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Image(systemName: "speedometer")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("对该策略组进行延迟测速")
            .disabled(isTesting)
        }
    }

    private var nodeGrid: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: 6),
                GridItem(.flexible(), spacing: 6),
            ],
            spacing: 6
        ) {
            ForEach(group.items) { item in
                let isSelected = item.tag == selectedTag
                NodeCellView(
                    item: item,
                    isSelected: isSelected,
                    selectable: group.selectable,
                    onSelect: {
                        guard group.selectable, !isSelected else { return }
                        appState.selectOutbound(groupTag: group.tag, outboundTag: item.tag)
                    },
                    onURLTest: {
                        appState.urlTest(tag: item.tag)
                    }
                )
            }
        }
    }

    private var collapsedDots: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 10, maximum: 10), spacing: 4)],
            alignment: .leading,
            spacing: 4
        ) {
            ForEach(group.items) { item in
                let tone = DelayTone.from(delayMs: item.urlTestDelay)
                let isSelected = item.tag == selectedTag
                Circle()
                    .fill(item.urlTestDelay > 0 ? tone.color : Color.secondary.opacity(0.35))
                    .frame(width: isSelected ? 8 : 6, height: isSelected ? 8 : 6)
                    .overlay {
                        if isSelected {
                            Circle()
                                .strokeBorder(Color.accentColor, lineWidth: 1.5)
                                .frame(width: 10, height: 10)
                        }
                    }
                    .frame(width: 10, height: 10)
                    .help(
                        item.urlTestDelay > 0
                            ? "\(item.tag) (\(item.urlTestDelay)ms)"
                            : item.tag
                    )
            }
        }
        .padding(.top, 2)
    }
}

private struct NodeCellView: View {
    let item: OutboundGroupItem
    let isSelected: Bool
    let selectable: Bool
    let onSelect: () -> Void
    let onURLTest: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.accentColor)
                    }
                    Text(item.tag)
                        .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                }

                HStack(spacing: 4) {
                    Text(SingBoxFormatters.proxyDisplayType(item.type))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if item.urlTestDelay > 0 {
                        let tone = DelayTone.from(delayMs: item.urlTestDelay)
                        Text("\(item.urlTestDelay)ms")
                            .font(.system(size: 9.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(tone.color)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.accentColor.opacity(0.65) : Color.primary.opacity(0.06),
                        lineWidth: isSelected ? 1 : 0.5
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(item.tag) · \(SingBoxFormatters.proxyDisplayType(item.type))" + (item.urlTestDelay > 0 ? " (\(item.urlTestDelay)ms)" : ""))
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
}
