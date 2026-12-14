import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct LogsTabView: View {
    let appState: AppState

    @State private var searchText: String = ""
    @State private var frozenEntries: [DaemonLogEntry]?
    @State private var copiedFeedback: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    private var sourceEntries: [DaemonLogEntry] {
        if !appState.logAutoScroll, let frozenEntries {
            return frozenEntries
        }
        return appState.logEntries
    }

    private var filteredEntries: [DaemonLogEntry] {
        let effective = appState.effectiveLogLevel
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty {
            return sourceEntries.filter { $0.level <= effective }
        }
        return sourceEntries.filter { entry in
            entry.level <= effective
                && entry.plainText.range(of: query, options: [.caseInsensitive, .literal]) != nil
        }
    }

    private var pausedNewCount: Int {
        guard !appState.logAutoScroll, let frozenEntries, let lastFrozenId = frozenEntries.last?.id else {
            return 0
        }
        return appState.logEntries.filter { $0.id > lastFrozenId }.count
    }

    var body: some View {
        VStack(spacing: 8) {
            controlsBar
                .padding(.horizontal, 14)
                .padding(.top, 2)

            logConsoleBody
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: appState.logAutoScroll) { _, newValue in
            if newValue {
                frozenEntries = nil
            }
        }
    }

    // MARK: - Top Controls Bar

    private var controlsBar: some View {
        let isDark = colorScheme == .dark
        let entries = filteredEntries

        return VStack(spacing: 7) {
            HStack(spacing: 7) {
                GlassSearchField(placeholder: L("搜索日志关键词…", "Search logs…"), text: $searchText)

                // Pause / Auto-Scroll Toggle (persisted)
                HoverIconButton(
                    systemImage: appState.logAutoScroll ? "pause.fill" : "play.fill",
                    size: 30,
                    iconSize: 11,
                    tint: appState.logAutoScroll ? .primary : Color(red: 0.98, green: 0.65, blue: 0.16),
                    helpText: appState.logAutoScroll ? L("暂停自动滚动", "Pause auto-scroll") : L("恢复自动滚动", "Resume auto-scroll")
                ) {
                    toggleAutoScroll()
                }

                // Actions Menu (Copy / Export / Clear)
                Menu {
                    Button {
                        copyFilteredLogs(entries)
                    } label: {
                        Label(L("复制当前日志到剪贴板", "Copy Visible Logs"), systemImage: "doc.on.doc")
                    }
                    .disabled(entries.isEmpty)

                    Button {
                        exportFilteredLogs(entries)
                    } label: {
                        Label(L("导出日志到文件…", "Export Logs to File…"), systemImage: "square.and.arrow.down")
                    }
                    .disabled(entries.isEmpty)

                    Divider()

                    Button(role: .destructive) {
                        frozenEntries = nil
                        appState.clearLogs()
                    } label: {
                        Label(
                            appState.activeResolvedAPIMode.supportsServerLogClear
                                ? L("清空后端日志", "Clear Server Logs")
                                : L("清空当前日志", "Clear Logs"),
                            systemImage: "trash"
                        )
                    }
                } label: {
                    Image(systemName: copiedFeedback ? "checkmark" : "ellipsis")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(copiedFeedback ? Color(red: 0.18, green: 0.80, blue: 0.44) : .primary)
                        .frame(width: 30, height: 30)
                        .background(
                            RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                                .fill(isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.045))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                                .strokeBorder(
                                    Color.white.opacity(isDark ? 0.10 : 0.45),
                                    lineWidth: 0.5
                                )
                        )
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(L("导出或清空日志", "Export or clear logs"))
            }

            HStack(spacing: 7) {
                LogLevelFilterButton(
                    currentPreference: appState.logLevelFilter,
                    defaultLevel: appState.defaultLogLevel,
                    tint: levelTint(appState.effectiveLogLevel)
                ) { pref in
                    appState.setLogLevelFilter(pref)
                }

                LogWrapToggleButton(isWrapped: appState.logWrapLines) {
                    appState.setLogWrapLines(!appState.logWrapLines)
                }

                Spacer(minLength: 4)

                if !appState.logAutoScroll {
                    Button {
                        toggleAutoScroll()
                    } label: {
                        PillBadge(
                            text: pausedNewCount > 0 ? L("已暂停 +\(pausedNewCount)", "Paused +\(pausedNewCount)") : L("已暂停", "Paused"),
                            tint: Color(red: 0.98, green: 0.65, blue: 0.16)
                        )
                    }
                    .buttonStyle(TactilePillButtonStyle())
                    .help(L("点击恢复自动滚动", "Click to resume auto-scroll"))
                } else {
                    Text(L("\(entries.count) 条", "\(entries.count) lines"))
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Translucent Log Console

    @ViewBuilder
    private var logConsoleBody: some View {
        let isDark = colorScheme == .dark
        let entries = filteredEntries

        if !appState.logsLoaded && appState.logsError == nil && sourceEntries.isEmpty {
            VStack(spacing: 10) {
                ProgressView()
                Text(L("正在订阅实时日志流…", "Subscribing to live logs…"))
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = appState.logsError, sourceEntries.isEmpty {
            VStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Color.orange.opacity(0.14))
                        .frame(width: 48, height: 48)
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.orange)
                }
                Text(L("日志流连接异常", "Log Stream Error"))
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                Text(err)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if entries.isEmpty {
            VStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Color.secondary.opacity(0.12))
                        .frame(width: 48, height: 48)
                    Image(systemName: "terminal")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                Text(searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? L("暂无日志记录", "No logs yet") : L("没有匹配的日志", "No matching logs"))
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView(appState.logWrapLines ? [.vertical] : [.vertical, .horizontal], showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(entries) { entry in
                            LogLineRowView(
                                entry: entry,
                                highlight: searchText,
                                wrapLines: appState.logWrapLines,
                                isDark: isDark
                            )
                            .equatable()
                            .id(entry.id)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(
                    RoundedRectangle(cornerRadius: 12.5, style: .continuous)
                        .fill(isDark ? Color.black.opacity(0.32) : Color.white.opacity(0.72))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12.5, style: .continuous)
                        .strokeBorder(
                            isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.08),
                            lineWidth: 0.6
                        )
                )
                .onAppear {
                    if appState.logAutoScroll, let lastId = entries.last?.id {
                        proxy.scrollTo(lastId, anchor: .bottom)
                    }
                }
                .onChange(of: entries.last?.id) { _, newLastId in
                    if appState.logAutoScroll, let newLastId {
                        proxy.scrollTo(newLastId, anchor: .bottom)
                    }
                }
                .onChange(of: appState.logAutoScroll) { _, autoScroll in
                    if autoScroll, let lastId = entries.last?.id {
                        withAnimation(.easeOut(duration: 0.16)) {
                            proxy.scrollTo(lastId, anchor: .bottom)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func toggleAutoScroll() {
        if appState.logAutoScroll {
            frozenEntries = appState.logEntries
            appState.setLogAutoScroll(false)
        } else {
            frozenEntries = nil
            appState.setLogAutoScroll(true)
        }
    }

    private func copyFilteredLogs(_ entries: [DaemonLogEntry]) {
        let text = entries.map(\.plainText).joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        withAnimation(.snappy(duration: 0.2)) {
            copiedFeedback = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
            withAnimation(.easeOut(duration: 0.2)) {
                copiedFeedback = false
            }
        }
    }

    private func exportFilteredLogs(_ entries: [DaemonLogEntry]) {
        let text = entries.map(\.plainText).joined(separator: "\n")
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = SingBoxFormatters.logExportFileName()
        panel.title = L("导出 sing-box 日志", "Export sing-box Logs")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            appState.presentToast(L("导出日志失败：\(error.localizedDescription)", "Failed to export logs: \(error.localizedDescription)"))
        }
    }

    private func levelTint(_ level: DaemonLogLevel) -> Color {
        switch level {
        case .panic, .fatal, .error:
            return Color(red: 0.96, green: 0.30, blue: 0.32)
        case .warn:
            return Color(red: 0.98, green: 0.65, blue: 0.16)
        case .info:
            return Color(red: 0.22, green: 0.60, blue: 1.0)
        case .debug:
            return .purple
        case .trace:
            return .secondary
        }
    }
}

private struct LogLevelFilterButton: View {
    let currentPreference: LogLevelFilterPreference
    let defaultLevel: DaemonLogLevel?
    let tint: Color
    let onSelect: (LogLevelFilterPreference) -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        Menu {
            ForEach(LogLevelFilterPreference.allCases) { pref in
                Button {
                    onSelect(pref)
                } label: {
                    HStack {
                        Text(pref.displayTitle(defaultLevel: defaultLevel))
                        if currentPreference == pref {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4.5) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(tint)
                Text(L("级别：\(currentPreference.displayTitle(defaultLevel: defaultLevel))", "Level: \(currentPreference.displayTitle(defaultLevel: defaultLevel))"))
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                    .fill(
                        isDark
                            ? Color.white.opacity(isHovered ? 0.13 : 0.07)
                            : Color.white.opacity(isHovered ? 0.90 : 0.70)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                    .strokeBorder(
                        isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.07),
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

private struct LogWrapToggleButton: View {
    let isWrapped: Bool
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "text.word.spacing")
                    .font(.system(size: 10, weight: .semibold))
                Text(L("自动换行", "Wrap"))
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(isWrapped ? Color.accentColor : Color.secondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                    .fill(
                        isWrapped
                            ? Color.accentColor.opacity(isDark ? 0.20 : 0.13)
                            : (isDark
                                ? Color.white.opacity(isHovered ? 0.12 : 0.06)
                                : Color.black.opacity(isHovered ? 0.08 : 0.04))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                    .strokeBorder(
                        isWrapped ? Color.accentColor.opacity(0.32) : Color.clear,
                        lineWidth: 0.5
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(TactilePillButtonStyle())
        .onHover { isHovered = $0 }
    }
}

private struct LogLineRowView: View, Equatable {
    let entry: DaemonLogEntry
    let highlight: String
    let wrapLines: Bool
    let isDark: Bool

    nonisolated static func == (lhs: LogLineRowView, rhs: LogLineRowView) -> Bool {
        lhs.entry.id == rhs.entry.id
            && lhs.highlight == rhs.highlight
            && lhs.wrapLines == rhs.wrapLines
            && lhs.isDark == rhs.isDark
    }

    var body: some View {
        Text(ANSIParser.attributedString(for: entry.message, highlight: highlight, isDark: isDark))
            .font(.system(size: 10.5, design: .monospaced))
            .lineSpacing(1.5)
            .fixedSize(horizontal: !wrapLines, vertical: true)
            .frame(maxWidth: wrapLines ? .infinity : nil, alignment: .leading)
            .textSelection(.enabled)
            .contextMenu {
                Button(L("复制此行日志", "Copy Log Line")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(entry.plainText, forType: .string)
                }
            }
    }
}
