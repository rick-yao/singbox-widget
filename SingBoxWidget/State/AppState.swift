import AppKit
import Darwin
import Foundation
import Network
import Observation

public enum PopoverTab: String, CaseIterable, Identifiable, Sendable {
    case overview
    case groups
    case connections
    case logs
    case tools
    case tailscale

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .overview: return L("概览", "Overview")
        case .groups: return L("节点", "Groups")
        case .connections: return L("连接", "Connections")
        case .logs: return L("日志", "Logs")
        case .tools: return L("工具", "Tools")
        case .tailscale: return "Tailscale"
        }
    }

    public var systemImage: String {
        switch self {
        case .overview: return "gauge.with.dots.needle.33percent"
        case .groups: return "point.3.connected.trianglepath.dotted"
        case .connections: return "arrow.left.arrow.right"
        case .logs: return "terminal"
        case .tools: return "wrench.and.screwdriver"
        case .tailscale: return "network"
        }
    }
}

public enum ConnectionPhase: Equatable, Sendable {
    case noServer
    case connecting
    case connected
    case error(message: String, isTerminal: Bool)

    public var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    public var isError: Bool {
        if case .error = self { return true }
        return false
    }
}

public enum MenuBarStatusIndicator: Equatable, Sendable {
    case noServer
    case connecting
    case running
    case stopped
    case error
}

@MainActor
@Observable
public final class AppState {
    public static let statusHistoryLength = 30
    public static let closedConnectionsMax = 300
    public static let maxLogEntries = 500

    // MARK: - Stored Servers
    public private(set) var servers: [ServerConfig] = []
    public private(set) var activeServerId: String?

    public var activeServer: ServerConfig? {
        guard let activeServerId else { return nil }
        return servers.first { $0.id == activeServerId }
    }

    // MARK: - UI Navigation
    public var selectedTab: PopoverTab = .overview {
        didSet {
            if oldValue != selectedTab {
                updateOnDemandStreams()
            }
        }
    }

    public private(set) var isPopoverVisible: Bool = false

    // MARK: - Active Server Runtime State
    public private(set) var activeResolvedAPIMode: ResolvedAPIMode = .singbox
    public private(set) var connectionPhase: ConnectionPhase = .noServer
    public private(set) var serverVersion: DaemonVersion?
    public private(set) var serviceStatus: ServiceStatusMessage?
    public private(set) var status: DaemonStatus?
    public private(set) var uplinkHistory: [Int64] = []
    public private(set) var downlinkHistory: [Int64] = []

    public private(set) var clashModeList: [String] = []
    public private(set) var currentClashMode: String = ""
    public private(set) var clashModeLoaded: Bool = false

    public private(set) var groups: [OutboundGroup] = []
    public private(set) var groupsLoaded: Bool = false
    public private(set) var groupsError: String?

    public private(set) var connectionRows: [String: ConnectionRow] = [:]
    public private(set) var routingRules: [DaemonRoutingRule] = []
    public private(set) var activeConnectionCount: Int = 0
    public private(set) var closedConnectionCount: Int = 0
    public private(set) var connectionsLoaded: Bool = false
    public private(set) var connectionsError: String?
    public private(set) var connectionsUnsupported: Bool = false

    public private(set) var tailscaleEndpoints: [TailscaleEndpointStatus] = []
    public private(set) var tailscaleLoaded: Bool = false
    public private(set) var tailscaleError: String?
    public private(set) var tailscaleUnsupported: Bool = false

    public private(set) var logEntries: [DaemonLogEntry] = []
    public private(set) var defaultLogLevel: DaemonLogLevel?
    public private(set) var logsLoaded: Bool = false
    public private(set) var logsError: String?

    public private(set) var outbounds: [OutboundGroupItem] = []
    public private(set) var outboundsLoaded: Bool = false
    public private(set) var outboundsError: String?

    public private(set) var deprecatedWarnings: [DaemonDeprecatedWarning] = []
    public private(set) var deprecatedWarningsDismissedInSession: Bool = false

    public private(set) var testingGroupTags: Set<String> = []
    public private(set) var testingAllGroups: Bool = false
    public private(set) var pendingClashMode: String?
    public private(set) var pendingSelections: [String: String] = [:]
    public private(set) var expandedGroupTags: Set<String> = []

    public var toastError: String?
    public var launchAtLogin: Bool = false
    public private(set) var languagePreference: AppLanguagePreference = .system
    public private(set) var resolvedLanguage: ResolvedLanguage = Localization.currentLanguage
    public private(set) var hideMenuBarSpeed: Bool = false
    public private(set) var connectionStateFilter: ConnectionStateFilter = .active
    public private(set) var connectionSortMode: ConnectionSortMode = .date
    public private(set) var logLevelFilter: LogLevelFilterPreference = .default
    public private(set) var logWrapLines: Bool = true
    public private(set) var logAutoScroll: Bool = true
    public private(set) var disableDeprecatedWarnings: Bool = false
    public private(set) var selectedToolMode: NetworkToolMode = .networkQuality
    public private(set) var networkQualityConfigURL: String = NetworkQualityTestRequest.defaultConfigURL
    public private(set) var networkQualitySerial: Bool = false
    public private(set) var networkQualityHTTP3: Bool = false
    public private(set) var networkQualityMaxRuntime: Int32 = 20
    public private(set) var stunServer: String = STUNTestRequest.defaultServer

    private static let languagePreferenceKey = "appLanguagePreference"
    private static let hideMenuBarSpeedKey = "hideMenuBarSpeed"
    private static let connectionStateFilterKey = "connectionStateFilter"
    private static let connectionSortModeKey = "connectionSortMode"
    private static let logLevelFilterKey = "logLevelFilter"
    private static let logWrapLinesKey = "logWrapLines"
    private static let logAutoScrollKey = "logAutoScroll"
    private static let disableDeprecatedWarningsKey = "disableDeprecatedWarnings"
    private static let selectedToolModeKey = "selectedToolMode"
    private static let networkQualityConfigURLKey = "networkQualityConfigURL"
    private static let networkQualitySerialKey = "networkQualitySerial"
    private static let networkQualityHTTP3Key = "networkQualityHTTP3"
    private static let networkQualityMaxRuntimeKey = "networkQualityMaxRuntime"
    private static let stunServerKey = "stunServer"

    // MARK: - Computed Status
    public var isServiceStarted: Bool {
        connectionPhase.isConnected && serviceStatus?.status == .started
    }

    public var menuBarIndicator: MenuBarStatusIndicator {
        guard activeServer != nil else { return .noServer }
        switch connectionPhase {
        case .noServer:
            return .noServer
        case .connecting:
            return .connecting
        case .error:
            return .error
        case .connected:
            switch serviceStatus?.status {
            case .started:
                return .running
            case .fatal:
                return .error
            case .starting, .stopping, .idle, .none:
                return .stopped
            }
        }
    }

    public var menuBarUplinkText: String {
        guard isServiceStarted, let status, status.trafficAvailable else { return "--" }
        return SingBoxFormatters.formatCompactMenuBarSpeed(status.uplink)
    }

    public var menuBarDownlinkText: String {
        guard isServiceStarted, let status, status.trafficAvailable else { return "--" }
        return SingBoxFormatters.formatCompactMenuBarSpeed(status.downlink)
    }

    public var displayedClashMode: String {
        pendingClashMode ?? currentClashMode
    }

    public var effectiveLogLevel: DaemonLogLevel {
        logLevelFilter.logLevel ?? defaultLogLevel ?? .info
    }

    public var availableTabs: [PopoverTab] {
        switch activeResolvedAPIMode {
        case .singbox:
            return PopoverTab.allCases
        case .clash:
            return [.overview, .groups, .connections, .logs]
        }
    }

    public var visibleDeprecatedWarnings: [DaemonDeprecatedWarning] {
        guard activeResolvedAPIMode.supportsDeprecatedWarnings,
              !disableDeprecatedWarnings,
              !deprecatedWarningsDismissedInSession else {
            return []
        }
        return deprecatedWarnings
    }

    public var onMenuBarNeedsRefresh: (() -> Void)?

    // MARK: - Internals
    private let store: ServerStore
    private let defaults: UserDefaults
    private var client: (any BackendTransport)?
    private var generation: UInt64 = 0
    private var logSequence: UInt64 = 0
    private var statusIncludesOverviewMetrics: Bool = false
    private var resolvedAutoModeCache: [String: ResolvedAPIMode] = [:]

    private var serviceStatusTask: Task<Void, Never>?
    private var statusTask: Task<Void, Never>?
    private var clashModeTask: Task<Void, Never>?
    private var groupsTask: Task<Void, Never>?
    private var connectionsTask: Task<Void, Never>?
    private var tailscaleTask: Task<Void, Never>?
    private var logsTask: Task<Void, Never>?
    private var outboundsTask: Task<Void, Never>?
    private var warningsTask: Task<Void, Never>?
    private var versionTask: Task<Void, Never>?
    private var toastClearTask: Task<Void, Never>?

    private var wakeObserver: NSObjectProtocol?
    private var pathMonitor: NWPathMonitor?
    private var lastPathStatus: NWPath.Status?

    public init(store: ServerStore = ServerStore(), defaults: UserDefaults = .standard) {
        self.store = store
        self.defaults = defaults
        self.launchAtLogin = LaunchAtLoginManager.shared.isEnabled
        if let rawLanguage = defaults.string(forKey: Self.languagePreferenceKey),
           let savedLanguage = AppLanguagePreference(rawValue: rawLanguage) {
            self.languagePreference = savedLanguage
        }
        self.resolvedLanguage = Localization.apply(preference: self.languagePreference)
        self.hideMenuBarSpeed = defaults.bool(forKey: Self.hideMenuBarSpeedKey)
        if let rawFilter = defaults.string(forKey: Self.connectionStateFilterKey),
           let savedFilter = ConnectionStateFilter(rawValue: rawFilter) {
            self.connectionStateFilter = savedFilter
        }
        if let rawSort = defaults.string(forKey: Self.connectionSortModeKey),
           let savedSort = ConnectionSortMode(rawValue: rawSort) {
            self.connectionSortMode = savedSort
        }
        if let rawLogLevel = defaults.string(forKey: Self.logLevelFilterKey),
           let savedLogLevel = LogLevelFilterPreference(rawValue: rawLogLevel) {
            self.logLevelFilter = savedLogLevel
        }
        if defaults.object(forKey: Self.logWrapLinesKey) != nil {
            self.logWrapLines = defaults.bool(forKey: Self.logWrapLinesKey)
        }
        if defaults.object(forKey: Self.logAutoScrollKey) != nil {
            self.logAutoScroll = defaults.bool(forKey: Self.logAutoScrollKey)
        }
        self.disableDeprecatedWarnings = defaults.bool(forKey: Self.disableDeprecatedWarningsKey)
        if let rawToolMode = defaults.string(forKey: Self.selectedToolModeKey),
           let savedToolMode = NetworkToolMode(rawValue: rawToolMode) {
            self.selectedToolMode = savedToolMode
        }
        if let savedConfigURL = defaults.string(forKey: Self.networkQualityConfigURLKey),
           !savedConfigURL.isEmpty {
            self.networkQualityConfigURL = savedConfigURL
        }
        self.networkQualitySerial = defaults.bool(forKey: Self.networkQualitySerialKey)
        self.networkQualityHTTP3 = defaults.bool(forKey: Self.networkQualityHTTP3Key)
        let savedRuntime = Int32(defaults.integer(forKey: Self.networkQualityMaxRuntimeKey))
        if [20, 30, 60].contains(savedRuntime) {
            self.networkQualityMaxRuntime = savedRuntime
        }
        if let savedSTUN = defaults.string(forKey: Self.stunServerKey),
           !savedSTUN.isEmpty {
            self.stunServer = savedSTUN
        }
        let loaded = store.load()
        self.servers = loaded.servers
        self.activeServerId = loaded.activeId
        installSystemObservers()
        if activeServer != nil {
            connectActiveServer()
        } else {
            connectionPhase = .noServer
        }
    }

    public func shutdown() {
        stopAllTasks()
        client?.invalidate()
        client = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        pathMonitor?.cancel()
        pathMonitor = nil
    }

    // MARK: - Popover Visibility
    public func setPopoverVisible(_ visible: Bool) {
        guard isPopoverVisible != visible else { return }
        isPopoverVisible = visible
        if visible {
            if case .error(_, let isTerminal) = connectionPhase, !isTerminal {
                reconnectNow()
            } else {
                updateStatusStream()
                updateOnDemandStreams()
            }
        } else {
            stopOnDemandStreams(releaseData: true)
            updateStatusStream()
        }
    }

    // MARK: - Server CRUD & Selection
    public func selectServer(id: String) {
        guard servers.contains(where: { $0.id == id }) else { return }
        if activeServerId == id {
            return
        }
        activeServerId = id
        persistServers()
        connectActiveServer()
    }

    public func upsertServer(_ server: ServerConfig, makeActiveIfFirst: Bool = true) {
        let normalized = ServerConfig(
            id: server.id,
            name: server.name.trimmingCharacters(in: .whitespacesAndNewlines),
            url: server.url,
            secret: server.secret,
            allowInsecureTLS: server.allowInsecureTLS,
            apiMode: server.apiMode
        )
        let isEditingActive = (activeServerId == normalized.id)
        clearAutoModeCache(forServerId: normalized.id)
        if let index = servers.firstIndex(where: { $0.id == normalized.id }) {
            servers[index] = normalized
        } else {
            servers.append(normalized)
        }
        if activeServerId == nil && makeActiveIfFirst {
            activeServerId = normalized.id
        }
        persistServers()
        if isEditingActive || activeServerId == normalized.id {
            connectActiveServer()
        } else {
            notifyMenuBar()
        }
    }

    public func deleteServer(id: String) {
        let wasActive = (activeServerId == id)
        clearAutoModeCache(forServerId: id)
        servers.removeAll { $0.id == id }
        if wasActive {
            activeServerId = servers.first?.id
        }
        persistServers()
        if wasActive {
            connectActiveServer()
        } else {
            notifyMenuBar()
        }
    }

    public func moveServers(from source: IndexSet, to destination: Int) {
        servers.move(fromOffsets: source, toOffset: destination)
        persistServers()
        notifyMenuBar()
    }

    public func exportServersData() throws -> Data {
        try store.exportData(for: ServersFileState(servers: servers, activeId: activeServerId))
    }

    public func importServersData(_ data: Data) throws -> Int {
        let imported = try store.parseImportData(data)
        let hadActive = activeServer
        let merged = ServerStore.mergeImported(
            existing: ServersFileState(servers: servers, activeId: activeServerId),
            imported: imported
        )
        servers = merged.servers
        activeServerId = merged.activeId
        resolvedAutoModeCache.removeAll()
        persistServers()
        if hadActive != activeServer {
            connectActiveServer()
        } else {
            notifyMenuBar()
        }
        return imported.count
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLoginManager.shared.setEnabled(enabled)
            launchAtLogin = LaunchAtLoginManager.shared.isEnabled
        } catch {
            launchAtLogin = LaunchAtLoginManager.shared.isEnabled
            presentToast(L("开机自启设置失败：\(error.localizedDescription)", "Failed to update Launch at Login: \(error.localizedDescription)"))
        }
    }

    public func setLanguagePreference(_ preference: AppLanguagePreference) {
        let resolved = Localization.apply(preference: preference)
        let changed = (languagePreference != preference || resolvedLanguage != resolved)
        languagePreference = preference
        resolvedLanguage = resolved
        defaults.set(preference.rawValue, forKey: Self.languagePreferenceKey)
        if changed {
            notifyMenuBar()
        }
    }

    public func setHideMenuBarSpeed(_ hide: Bool) {
        guard hideMenuBarSpeed != hide else { return }
        hideMenuBarSpeed = hide
        defaults.set(hide, forKey: Self.hideMenuBarSpeedKey)
        updateStatusStream()
        notifyMenuBar()
    }

    public func setConnectionStateFilter(_ filter: ConnectionStateFilter) {
        guard connectionStateFilter != filter else { return }
        connectionStateFilter = filter
        defaults.set(filter.rawValue, forKey: Self.connectionStateFilterKey)
    }

    public func setConnectionSortMode(_ mode: ConnectionSortMode) {
        guard connectionSortMode != mode else { return }
        connectionSortMode = mode
        defaults.set(mode.rawValue, forKey: Self.connectionSortModeKey)
    }

    public func setLogLevelFilter(_ preference: LogLevelFilterPreference) {
        guard logLevelFilter != preference else { return }
        logLevelFilter = preference
        defaults.set(preference.rawValue, forKey: Self.logLevelFilterKey)
        if activeResolvedAPIMode == .clash,
           selectedTab == .logs,
           isPopoverVisible,
           isServiceStarted,
           let client {
            logsTask?.cancel()
            logsTask = nil
            startLogsLoop(client: client, gen: generation)
        }
    }

    public func setLogWrapLines(_ wrap: Bool) {
        guard logWrapLines != wrap else { return }
        logWrapLines = wrap
        defaults.set(wrap, forKey: Self.logWrapLinesKey)
    }

    public func setLogAutoScroll(_ autoScroll: Bool) {
        guard logAutoScroll != autoScroll else { return }
        logAutoScroll = autoScroll
        defaults.set(autoScroll, forKey: Self.logAutoScrollKey)
    }

    public func setDisableDeprecatedWarnings(_ disabled: Bool) {
        guard disableDeprecatedWarnings != disabled else { return }
        disableDeprecatedWarnings = disabled
        defaults.set(disabled, forKey: Self.disableDeprecatedWarningsKey)
    }

    public func dismissDeprecatedWarningsForSession() {
        deprecatedWarningsDismissedInSession = true
    }

    public func setSelectedToolMode(_ mode: NetworkToolMode) {
        guard selectedToolMode != mode else { return }
        selectedToolMode = mode
        defaults.set(mode.rawValue, forKey: Self.selectedToolModeKey)
    }

    public func setNetworkQualityConfigURL(_ url: String) {
        guard networkQualityConfigURL != url else { return }
        networkQualityConfigURL = url
        defaults.set(url, forKey: Self.networkQualityConfigURLKey)
    }

    public func setNetworkQualitySerial(_ serial: Bool) {
        guard networkQualitySerial != serial else { return }
        networkQualitySerial = serial
        defaults.set(serial, forKey: Self.networkQualitySerialKey)
    }

    public func setNetworkQualityHTTP3(_ http3: Bool) {
        guard networkQualityHTTP3 != http3 else { return }
        networkQualityHTTP3 = http3
        defaults.set(http3, forKey: Self.networkQualityHTTP3Key)
    }

    public func setNetworkQualityMaxRuntime(_ seconds: Int32) {
        guard networkQualityMaxRuntime != seconds else { return }
        networkQualityMaxRuntime = seconds
        defaults.set(Int(seconds), forKey: Self.networkQualityMaxRuntimeKey)
    }

    public func setSTUNServer(_ server: String) {
        guard stunServer != server else { return }
        stunServer = server
        defaults.set(server, forKey: Self.stunServerKey)
    }

    // MARK: - Actions (RPCs)
    public func reconnectNow() {
        guard activeServer != nil else { return }
        connectActiveServer()
    }

    public func setClashMode(_ mode: String) {
        guard let client else { return }
        pendingClashMode = mode
        Task {
            do {
                try await client.setClashMode(mode)
            } catch {
                self.pendingClashMode = nil
                self.presentToast(L("切换模式失败：\(error.localizedDescription)", "Failed to switch mode: \(error.localizedDescription)"))
            }
        }
    }

    public func selectOutbound(groupTag: String, outboundTag: String) {
        guard let client else { return }
        pendingSelections[groupTag] = outboundTag
        Task {
            do {
                try await client.selectOutbound(groupTag: groupTag, outboundTag: outboundTag)
            } catch {
                self.pendingSelections.removeValue(forKey: groupTag)
                self.presentToast(L("切换节点失败：\(error.localizedDescription)", "Failed to select outbound: \(error.localizedDescription)"))
            }
        }
    }

    public func isGroupExpanded(_ tag: String) -> Bool {
        expandedGroupTags.contains(tag)
    }

    public func toggleGroupExpand(group: OutboundGroup) {
        if expandedGroupTags.contains(group.tag) {
            expandedGroupTags.remove(group.tag)
        } else {
            expandedGroupTags.insert(group.tag)
        }
    }

    public func urlTest(tag: String) {
        guard let client else { return }
        guard !testingGroupTags.contains(tag) else { return }
        testingGroupTags.insert(tag)
        Task {
            defer { self.testingGroupTags.remove(tag) }
            do {
                try await client.urlTest(outboundTag: tag)
            } catch {
                self.presentToast(L("测速失败（\(tag)）：\(error.localizedDescription)", "Latency test failed (\(tag)): \(error.localizedDescription)"))
            }
        }
    }

    public func urlTestAllGroups() {
        guard let client else { return }
        guard !testingAllGroups else { return }
        testingAllGroups = true
        let cachedTags = groups.map(\.tag)

        Task {
            defer { self.testingAllGroups = false }
            var tags = cachedTags
            if tags.isEmpty {
                do {
                    for try await fetched in client.subscribeGroups() {
                        tags = fetched.map(\.tag)
                        break
                    }
                } catch {
                    self.presentToast(L("获取策略组失败：\(error.localizedDescription)", "Failed to fetch outbound groups: \(error.localizedDescription)"))
                    return
                }
            }
            guard !tags.isEmpty else { return }
            for tag in tags {
                self.testingGroupTags.insert(tag)
            }
            defer {
                for tag in tags {
                    self.testingGroupTags.remove(tag)
                }
            }
            await withTaskGroup(of: Void.self) { taskGroup in
                for tag in tags {
                    taskGroup.addTask {
                        try? await client.urlTest(outboundTag: tag)
                    }
                }
            }
        }
    }

    public func closeConnection(id: String) {
        guard let client else { return }
        Task {
            do {
                try await client.closeConnection(id: id)
            } catch {
                self.presentToast(L("断开连接失败：\(error.localizedDescription)", "Failed to close connection: \(error.localizedDescription)"))
            }
        }
    }

    public func closeAllConnections() {
        guard let client else { return }
        Task {
            do {
                try await client.closeAllConnections()
            } catch {
                self.presentToast(L("断开全部连接失败：\(error.localizedDescription)", "Failed to close all connections: \(error.localizedDescription)"))
            }
        }
    }

    public func setTailscaleExitNode(endpointTag: String, stableID: String) {
        guard let client else { return }
        Task {
            do {
                try await client.setTailscaleExitNode(endpointTag: endpointTag, stableID: stableID)
            } catch {
                self.presentToast(L("切换出口节点失败：\(error.localizedDescription)", "Failed to switch exit node: \(error.localizedDescription)"))
            }
        }
    }

    public func tailscaleLogout(endpointTag: String) {
        guard let client else { return }
        Task {
            do {
                try await client.tailscaleLogout(endpointTag: endpointTag)
            } catch {
                self.presentToast(L("退出 Tailscale 失败：\(error.localizedDescription)", "Failed to log out of Tailscale: \(error.localizedDescription)"))
            }
        }
    }

    public func startTailscalePing(
        endpointTag: String,
        peerIP: String
    ) -> AsyncThrowingStream<TailscalePingResponse, Error>? {
        client?.startTailscalePing(endpointTag: endpointTag, peerIP: peerIP)
    }

    public func clearLogs() {
        guard let client else { return }
        Task {
            do {
                try await client.clearLogs()
                self.logEntries = []
            } catch {
                self.presentToast(L("清空日志失败：\(error.localizedDescription)", "Failed to clear logs: \(error.localizedDescription)"))
            }
        }
    }

    public func startNetworkQualityTest(
        _ request: NetworkQualityTestRequest
    ) -> AsyncThrowingStream<NetworkQualityTestProgress, Error>? {
        client?.startNetworkQualityTest(request)
    }

    public func startSTUNTest(
        _ request: STUNTestRequest
    ) -> AsyncThrowingStream<STUNTestProgress, Error>? {
        client?.startSTUNTest(request)
    }

    public func dismissToast() {
        toastClearTask?.cancel()
        toastClearTask = nil
        toastError = nil
    }

    public func presentToast(_ message: String) {
        toastError = message
        toastClearTask?.cancel()
        toastClearTask = Task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if !Task.isCancelled {
                self.toastError = nil
            }
        }
    }

    // MARK: - Connection Lifecycle
    private func applyResolvedAPIMode(_ mode: ResolvedAPIMode) {
        activeResolvedAPIMode = mode
        if !availableTabs.contains(selectedTab) {
            selectedTab = .overview
        }
    }

    private func connectActiveServer() {
        stopAllTasks()
        client?.invalidate()
        client = nil
        generation &+= 1
        let currentGen = generation

        resetRuntimeState()

        guard let server = activeServer else {
            applyResolvedAPIMode(.singbox)
            connectionPhase = .noServer
            notifyMenuBar()
            return
        }

        connectionPhase = .connecting
        applyResolvedAPIMode(server.apiMode == .clash ? .clash : .singbox)
        notifyMenuBar()

        switch server.apiMode {
        case .singbox:
            let newClient = DaemonClient(server: server, language: "zh-CN")
            self.client = newClient
            startConnectedLoops(client: newClient, gen: currentGen)
        case .clash:
            let newClient = ClashAPIClient(server: server)
            self.client = newClient
            startConnectedLoops(client: newClient, gen: currentGen)
        case .auto:
            startAutoDetectAndConnect(server: server, gen: currentGen)
        }
    }

    private func startConnectedLoops(client: any BackendTransport, gen: UInt64) {
        startServiceStatusLoop(client: client, gen: gen)
        updateStatusStream()
        startClashModeLoop(client: client, gen: gen)
        updateOnDemandStreams()
    }

    private static func autoCacheKey(for server: ServerConfig) -> String {
        "\(server.id)|\(server.url)"
    }

    private func clearAutoModeCache(forServerId id: String) {
        let prefix = "\(id)|"
        resolvedAutoModeCache = resolvedAutoModeCache.filter { !$0.key.hasPrefix(prefix) }
    }

    private func startAutoDetectAndConnect(server: ServerConfig, gen: UInt64) {
        serviceStatusTask?.cancel()
        let cacheKey = Self.autoCacheKey(for: server)
        serviceStatusTask = Task { [weak self] in
            var attempt = 0
            while !Task.isCancelled {
                let preferredMode = self?.resolvedAutoModeCache[cacheKey]
                do {
                    let resolved = try await BackendDetector.resolveClient(
                        for: server,
                        language: "zh-CN",
                        timeoutSeconds: 8,
                        preferredMode: preferredMode
                    )
                    guard let self, self.generation == gen else {
                        resolved.client.invalidate()
                        return
                    }
                    self.resolvedAutoModeCache[cacheKey] = resolved.client.resolvedMode
                    self.client = resolved.client
                    self.serverVersion = resolved.version
                    self.applyResolvedAPIMode(resolved.client.resolvedMode)
                    self.connectionPhase = .connected
                    self.serviceStatus = resolved.initialStatus
                    self.notifyMenuBar()

                    if resolved.initialStatus.status == .started {
                        self.updateStatusStream()
                        self.updateOnDemandStreams()
                        self.startClashModeLoop(client: resolved.client, gen: gen)
                        if resolved.client.resolvedMode.supportsDeprecatedWarnings {
                            self.fetchDeprecatedWarningsOnce(client: resolved.client, gen: gen)
                        }
                    }
                    self.startServiceStatusLoop(client: resolved.client, gen: gen)
                    return
                } catch {
                    if Task.isCancelled { return }
                    guard let self, self.generation == gen else { return }
                    let (msg, terminal) = Self.describeError(error)
                    self.connectionPhase = .error(message: msg, isTerminal: terminal)
                    self.status = nil
                    self.stopOnDemandStreams(releaseData: true)
                    self.notifyMenuBar()
                    if terminal {
                        return
                    }
                }
                attempt += 1
                let delaySec = min(attempt, 5)
                try? await Task.sleep(nanoseconds: UInt64(delaySec) * 1_000_000_000)
            }
        }
    }

    private func updateStatusStream() {
        guard let client else {
            statusTask?.cancel()
            statusTask = nil
            statusIncludesOverviewMetrics = false
            return
        }
        let needsStatus = isPopoverVisible || !hideMenuBarSpeed
        let wantOverview = isPopoverVisible
        if needsStatus {
            let needsModeRestart = (client.resolvedMode == .clash && statusIncludesOverviewMetrics != wantOverview)
            if statusTask == nil || needsModeRestart {
                statusIncludesOverviewMetrics = wantOverview
                startStatusLoop(client: client, gen: generation, includeOverviewMetrics: wantOverview)
            }
        } else {
            statusTask?.cancel()
            statusTask = nil
            statusIncludesOverviewMetrics = false
            status = nil
            uplinkHistory.removeAll(keepingCapacity: false)
            downlinkHistory.removeAll(keepingCapacity: false)
        }
    }

    private func resetRuntimeState() {
        serverVersion = nil
        serviceStatus = nil
        status = nil
        uplinkHistory = []
        downlinkHistory = []
        clashModeList = []
        currentClashMode = ""
        clashModeLoaded = false
        pendingClashMode = nil
        groups = []
        groupsLoaded = false
        groupsError = nil
        pendingSelections = [:]
        expandedGroupTags = []
        connectionRows = [:]
        routingRules = []
        activeConnectionCount = 0
        closedConnectionCount = 0
        connectionsLoaded = false
        connectionsError = nil
        connectionsUnsupported = false
        tailscaleEndpoints = []
        tailscaleLoaded = false
        tailscaleError = nil
        tailscaleUnsupported = false
        logEntries = []
        defaultLogLevel = nil
        logsLoaded = false
        logsError = nil
        outbounds = []
        outboundsLoaded = false
        outboundsError = nil
        deprecatedWarnings = []
        deprecatedWarningsDismissedInSession = false
        testingGroupTags = []
        testingAllGroups = false
    }

    private func stopAllTasks() {
        serviceStatusTask?.cancel()
        serviceStatusTask = nil
        statusTask?.cancel()
        statusTask = nil
        statusIncludesOverviewMetrics = false
        clashModeTask?.cancel()
        clashModeTask = nil
        versionTask?.cancel()
        versionTask = nil
        warningsTask?.cancel()
        warningsTask = nil
        stopOnDemandStreams(releaseData: true)
    }

    private func stopOnDemandStreams(releaseData: Bool = false) {
        groupsTask?.cancel()
        groupsTask = nil
        connectionsTask?.cancel()
        connectionsTask = nil
        tailscaleTask?.cancel()
        tailscaleTask = nil
        logsTask?.cancel()
        logsTask = nil
        outboundsTask?.cancel()
        outboundsTask = nil

        if releaseData {
            releaseGroupsData()
            releaseConnectionsData()
            releaseLogsData()
            releaseOutboundsData()
            releaseTailscaleData()
            malloc_zone_pressure_relief(nil, 0)
        }
    }

    private func releaseGroupsData() {
        if !groups.isEmpty { groups.removeAll(keepingCapacity: false) }
        groupsLoaded = false
        groupsError = nil
        if !expandedGroupTags.isEmpty { expandedGroupTags.removeAll(keepingCapacity: false) }
    }

    private func releaseConnectionsData() {
        if !connectionRows.isEmpty { connectionRows.removeAll(keepingCapacity: false) }
        if !routingRules.isEmpty { routingRules.removeAll(keepingCapacity: false) }
        activeConnectionCount = 0
        closedConnectionCount = 0
        connectionsLoaded = false
        connectionsError = nil
    }

    private func releaseLogsData() {
        if !logEntries.isEmpty { logEntries.removeAll(keepingCapacity: false) }
        logsLoaded = false
        logsError = nil
        ANSIParser.clearRenderCache()
    }

    private func releaseOutboundsData() {
        if !outbounds.isEmpty { outbounds.removeAll(keepingCapacity: false) }
        outboundsLoaded = false
        outboundsError = nil
    }

    private func releaseTailscaleData() {
        if !tailscaleEndpoints.isEmpty { tailscaleEndpoints.removeAll(keepingCapacity: false) }
        tailscaleLoaded = false
        tailscaleError = nil
    }

    private func updateOnDemandStreams() {
        guard let client, isPopoverVisible, isServiceStarted else {
            stopOnDemandStreams(releaseData: true)
            return
        }
        let currentGen = generation
        var freedHeavyData = false

        // Strictly single-tab on-demand streaming + immediate reclamation of inactive tab buffers
        if selectedTab == .groups {
            if groupsTask == nil {
                startGroupsLoop(client: client, gen: currentGen)
            }
        } else if groupsTask != nil || !groups.isEmpty {
            groupsTask?.cancel()
            groupsTask = nil
            releaseGroupsData()
            freedHeavyData = true
        }

        if selectedTab == .connections {
            if connectionsTask == nil {
                startConnectionsLoop(client: client, gen: currentGen)
            }
        } else if connectionsTask != nil || !connectionRows.isEmpty {
            connectionsTask?.cancel()
            connectionsTask = nil
            releaseConnectionsData()
            freedHeavyData = true
        }

        if selectedTab == .logs {
            if logsTask == nil {
                startLogsLoop(client: client, gen: currentGen)
            }
        } else if logsTask != nil || !logEntries.isEmpty {
            logsTask?.cancel()
            logsTask = nil
            releaseLogsData()
            freedHeavyData = true
        }

        if selectedTab == .tools && activeResolvedAPIMode.supportsTools {
            if outboundsTask == nil {
                startOutboundsLoop(client: client, gen: currentGen)
            }
        } else if outboundsTask != nil || !outbounds.isEmpty {
            outboundsTask?.cancel()
            outboundsTask = nil
            releaseOutboundsData()
            freedHeavyData = true
        }

        if selectedTab == .tailscale && activeResolvedAPIMode.supportsTailscale {
            if tailscaleTask == nil {
                startTailscaleLoop(client: client, gen: currentGen)
            }
        } else if tailscaleTask != nil || !tailscaleEndpoints.isEmpty {
            tailscaleTask?.cancel()
            tailscaleTask = nil
            releaseTailscaleData()
            freedHeavyData = true
        }

        if freedHeavyData {
            malloc_zone_pressure_relief(nil, 0)
        }
    }

    // MARK: - Stream Loops
    private func startServiceStatusLoop(client: any BackendTransport, gen: UInt64) {
        serviceStatusTask?.cancel()
        serviceStatusTask = Task { [weak self] in
            var attempt = 0
            while !Task.isCancelled {
                do {
                    for try await message in client.subscribeServiceStatus() {
                        guard let self, self.generation == gen else { return }
                        attempt = 0
                        let wasStarted = self.isServiceStarted
                        let wasConnected = self.connectionPhase.isConnected
                        self.connectionPhase = .connected
                        self.serviceStatus = message
                        if !wasConnected {
                            self.fetchServerVersionOnce(client: client, gen: gen)
                        }
                        if message.status == .started && !wasStarted {
                            self.updateStatusStream()
                            self.updateOnDemandStreams()
                            self.restartClashModeIfNeeded(client: client, gen: gen)
                            if client.resolvedMode.supportsDeprecatedWarnings {
                                self.fetchDeprecatedWarningsOnce(client: client, gen: gen)
                            }
                        } else if message.status != .started && wasStarted {
                            self.stopOnDemandStreams(releaseData: true)
                            self.status = nil
                        }
                        self.notifyMenuBar()
                    }
                    guard let self, self.generation == gen else { return }
                    self.connectionPhase = .error(message: L("连接已关闭，正在重试…", "Connection closed, retrying…"), isTerminal: false)
                    self.notifyMenuBar()
                } catch {
                    if Task.isCancelled { return }
                    guard let self, self.generation == gen else { return }
                    let (msg, terminal) = Self.describeError(error)
                    self.connectionPhase = .error(message: msg, isTerminal: terminal)
                    self.status = nil
                    self.stopOnDemandStreams(releaseData: true)
                    self.notifyMenuBar()
                    if terminal {
                        return
                    }
                }
                attempt += 1
                let delaySec = min(attempt, 5)
                try? await Task.sleep(nanoseconds: UInt64(delaySec) * 1_000_000_000)
            }
        }
    }

    private func fetchServerVersionOnce(client: any BackendTransport, gen: UInt64) {
        guard serverVersion == nil else { return }
        versionTask?.cancel()
        versionTask = Task { [weak self] in
            if let version = try? await client.getVersion(timeout: 8) {
                guard let self, self.generation == gen else { return }
                self.serverVersion = version
            }
        }
    }

    private func fetchDeprecatedWarningsOnce(client: any BackendTransport, gen: UInt64) {
        guard client.resolvedMode.supportsDeprecatedWarnings else { return }
        warningsTask?.cancel()
        warningsTask = Task { [weak self] in
            if let warnings = try? await client.getDeprecatedWarnings(timeout: 10) {
                guard let self, self.generation == gen else { return }
                self.deprecatedWarnings = warnings
            }
        }
    }

    private func startStatusLoop(
        client: any BackendTransport,
        gen: UInt64,
        includeOverviewMetrics: Bool
    ) {
        statusTask?.cancel()
        statusTask = Task { [weak self] in
            var attempt = 0
            while !Task.isCancelled {
                do {
                    for try await message in client.subscribeStatus(includeOverviewMetrics: includeOverviewMetrics) {
                        guard let self, self.generation == gen else { return }
                        attempt = 0
                        self.status = message
                        self.uplinkHistory = Self.appendHistory(self.uplinkHistory, message.uplink)
                        self.downlinkHistory = Self.appendHistory(self.downlinkHistory, message.downlink)
                        self.notifyMenuBar()
                    }
                } catch {
                    if Task.isCancelled { return }
                    let (_, terminal) = Self.describeError(error)
                    if terminal { return }
                }
                attempt += 1
                let delaySec = min(attempt, 5)
                try? await Task.sleep(nanoseconds: UInt64(delaySec) * 1_000_000_000)
            }
        }
    }

    private func startClashModeLoop(client: any BackendTransport, gen: UInt64) {
        clashModeTask?.cancel()
        clashModeTask = Task { [weak self] in
            var attempt = 0
            while !Task.isCancelled {
                do {
                    let initial = try await client.getClashModeStatus(timeout: 10)
                    guard let self, self.generation == gen else { return }
                    attempt = 0
                    self.clashModeList = initial.modeList
                    self.currentClashMode = initial.currentMode
                    self.pendingClashMode = nil
                    self.clashModeLoaded = true

                    for try await mode in client.subscribeClashMode() {
                        guard self.generation == gen else { return }
                        self.currentClashMode = mode
                        if self.pendingClashMode == mode {
                            self.pendingClashMode = nil
                        }
                    }
                } catch {
                    if Task.isCancelled { return }
                    let (_, terminal) = Self.describeError(error)
                    if terminal { return }
                }
                attempt += 1
                let delaySec = min(attempt, 5)
                try? await Task.sleep(nanoseconds: UInt64(delaySec) * 1_000_000_000)
            }
        }
    }

    private func restartClashModeIfNeeded(client: any BackendTransport, gen: UInt64) {
        if clashModeList.isEmpty {
            startClashModeLoop(client: client, gen: gen)
        }
    }

    private func startGroupsLoop(client: any BackendTransport, gen: UInt64) {
        groupsTask?.cancel()
        groupsTask = Task { [weak self] in
            var attempt = 0
            while !Task.isCancelled {
                do {
                    for try await fetched in client.subscribeGroups() {
                        guard let self, self.generation == gen else { return }
                        attempt = 0
                        if self.groups != fetched {
                            self.groups = fetched
                        }
                        if !self.groupsLoaded {
                            self.groupsLoaded = true
                        }
                        if self.groupsError != nil {
                            self.groupsError = nil
                        }
                        for group in fetched {
                            if self.pendingSelections[group.tag] == group.selected {
                                self.pendingSelections.removeValue(forKey: group.tag)
                            }
                        }
                    }
                } catch {
                    if Task.isCancelled { return }
                    guard let self, self.generation == gen else { return }
                    let (msg, terminal) = Self.describeError(error)
                    self.groupsError = msg
                    if terminal { return }
                }
                attempt += 1
                let delaySec = min(attempt, 5)
                try? await Task.sleep(nanoseconds: UInt64(delaySec) * 1_000_000_000)
            }
        }
    }

    private func startConnectionsLoop(client: any BackendTransport, gen: UInt64) {
        connectionsTask?.cancel()
        connectionsTask = Task { [weak self] in
            var attempt = 0
            while !Task.isCancelled {
                if let self, self.generation == gen {
                    self.connectionRows = [:]
                    self.activeConnectionCount = 0
                    self.closedConnectionCount = 0
                    self.connectionsLoaded = false
                    self.connectionsError = nil
                    self.connectionsUnsupported = false
                    if client.resolvedMode == .clash && self.routingRules.isEmpty {
                        Task { [weak self] in
                            if let fetchedRules = try? await client.getRules(timeout: 8) {
                                guard let self, self.generation == gen, self.selectedTab == .connections else { return }
                                self.routingRules = fetchedRules
                            }
                        }
                    }
                }
                do {
                    for try await batch in client.subscribeConnections() {
                        guard let self, self.generation == gen else { return }
                        attempt = 0
                        self.applyConnectionEvents(batch)
                        self.connectionsLoaded = true
                        self.connectionsError = nil
                        self.connectionsUnsupported = false
                    }
                } catch {
                    if Task.isCancelled { return }
                    guard let self, self.generation == gen else { return }
                    let (msg, terminal) = Self.describeError(error)
                    if let grpcErr = error as? GRPCWebError, grpcErr.grpcCode == .unimplemented {
                        self.connectionsUnsupported = true
                    }
                    self.connectionsError = msg
                    if terminal { return }
                }
                attempt += 1
                let delaySec = min(attempt, 5)
                try? await Task.sleep(nanoseconds: UInt64(delaySec) * 1_000_000_000)
            }
        }
    }

    private func startTailscaleLoop(client: any BackendTransport, gen: UInt64) {
        tailscaleTask?.cancel()
        tailscaleTask = Task { [weak self] in
            var attempt = 0
            while !Task.isCancelled {
                do {
                    for try await endpoints in client.subscribeTailscaleStatus() {
                        guard let self, self.generation == gen else { return }
                        attempt = 0
                        if self.tailscaleEndpoints != endpoints {
                            self.tailscaleEndpoints = endpoints
                        }
                        if !self.tailscaleLoaded {
                            self.tailscaleLoaded = true
                        }
                        if self.tailscaleError != nil {
                            self.tailscaleError = nil
                        }
                        if self.tailscaleUnsupported {
                            self.tailscaleUnsupported = false
                        }
                    }
                } catch {
                    if Task.isCancelled { return }
                    guard let self, self.generation == gen else { return }
                    let (msg, terminal) = Self.describeError(error)
                    if let grpcErr = error as? GRPCWebError, grpcErr.grpcCode == .unimplemented {
                        self.tailscaleUnsupported = true
                    }
                    self.tailscaleError = msg
                    if terminal { return }
                }
                attempt += 1
                let delaySec = min(attempt, 5)
                try? await Task.sleep(nanoseconds: UInt64(delaySec) * 1_000_000_000)
            }
        }
    }

    private func startLogsLoop(client: any BackendTransport, gen: UInt64) {
        logsTask?.cancel()
        let requestedLevel = self.logLevelFilter.logLevel
        logsTask = Task { [weak self] in
            var attempt = 0
            while !Task.isCancelled {
                if let self, self.generation == gen {
                    self.logsError = nil
                }
                do {
                    if let level = try? await client.getDefaultLogLevel(timeout: 10) {
                        guard let self, self.generation == gen else { return }
                        self.defaultLogLevel = level
                    }
                    for try await batch in client.subscribeLog(level: requestedLevel) {
                        guard let self, self.generation == gen else { return }
                        attempt = 0
                        if batch.reset {
                            if let level = try? await client.getDefaultLogLevel(timeout: 10),
                               self.generation == gen {
                                self.defaultLogLevel = level
                            }
                        }
                        self.applyLogBatch(batch)
                        self.logsLoaded = true
                        self.logsError = nil
                    }
                } catch {
                    if Task.isCancelled { return }
                    guard let self, self.generation == gen else { return }
                    let (msg, terminal) = Self.describeError(error)
                    self.logsError = msg
                    if terminal { return }
                }
                attempt += 1
                let delaySec = min(attempt, 5)
                try? await Task.sleep(nanoseconds: UInt64(delaySec) * 1_000_000_000)
            }
        }
    }

    private func applyLogBatch(_ batch: DaemonLogBatch) {
        guard batch.reset || !batch.messages.isEmpty else { return }
        var next = batch.reset ? [] : logEntries
        next.reserveCapacity(min(next.count + batch.messages.count, Self.maxLogEntries))
        for item in batch.messages {
            logSequence &+= 1
            next.append(DaemonLogEntry(id: logSequence, level: item.level, message: item.message))
        }
        if next.count > Self.maxLogEntries {
            next.removeFirst(next.count - Self.maxLogEntries)
        }
        logEntries = next
    }

    private func startOutboundsLoop(client: any BackendTransport, gen: UInt64) {
        outboundsTask?.cancel()
        outboundsTask = Task { [weak self] in
            var attempt = 0
            while !Task.isCancelled {
                do {
                    for try await list in client.subscribeOutbounds() {
                        guard let self, self.generation == gen else { return }
                        attempt = 0
                        if self.outbounds != list {
                            self.outbounds = list
                        }
                        if !self.outboundsLoaded {
                            self.outboundsLoaded = true
                        }
                        if self.outboundsError != nil {
                            self.outboundsError = nil
                        }
                    }
                } catch {
                    if Task.isCancelled { return }
                    guard let self, self.generation == gen else { return }
                    let (msg, terminal) = Self.describeError(error)
                    self.outboundsError = msg
                    if terminal { return }
                }
                attempt += 1
                let delaySec = min(attempt, 5)
                try? await Task.sleep(nanoseconds: UInt64(delaySec) * 1_000_000_000)
            }
        }
    }

    private func applyConnectionEvents(_ batch: ConnectionEventsMessage) {
        guard batch.reset || !batch.events.isEmpty else { return }

        var rows = batch.reset ? [:] : connectionRows
        var activeCount = batch.reset ? 0 : activeConnectionCount
        var closedCount = batch.reset ? 0 : closedConnectionCount
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        for event in batch.events {
            switch event.type {
            case .new:
                guard let conn = event.connection else { continue }
                if let existing = rows[event.id] {
                    if existing.isActive { activeCount -= 1 } else { closedCount -= 1 }
                }
                let closedAt: Int64? = conn.closedAt > 0 ? conn.closedAt : nil
                if closedAt == nil { activeCount += 1 } else { closedCount += 1 }
                rows[event.id] = ConnectionRow(
                    connection: conn,
                    uplinkRate: 0,
                    downlinkRate: 0,
                    uplinkTotal: conn.uplinkTotal,
                    downlinkTotal: conn.downlinkTotal,
                    closedAt: closedAt
                )
            case .update:
                guard var row = rows[event.id] else { continue }
                row.uplinkRate = event.uplinkDelta
                row.downlinkRate = event.downlinkDelta
                row.uplinkTotal += event.uplinkDelta
                row.downlinkTotal += event.downlinkDelta
                rows[event.id] = row
            case .closed:
                let closedAt = event.closedAt > 0 ? event.closedAt : nowMs
                if let existing = rows[event.id] {
                    if existing.isActive {
                        activeCount -= 1
                        closedCount += 1
                    }
                } else {
                    closedCount += 1
                }
                if let conn = event.connection {
                    rows[event.id] = ConnectionRow(
                        connection: conn,
                        uplinkRate: 0,
                        downlinkRate: 0,
                        uplinkTotal: conn.uplinkTotal,
                        downlinkTotal: conn.downlinkTotal,
                        closedAt: closedAt
                    )
                } else if var row = rows[event.id] {
                    row.uplinkRate = 0
                    row.downlinkRate = 0
                    row.closedAt = closedAt
                    rows[event.id] = row
                }
            }
        }

        if closedCount > Self.closedConnectionsMax {
            let removed = Self.pruneClosedRows(&rows)
            closedCount -= removed
        }
        connectionRows = rows
        activeConnectionCount = max(0, activeCount)
        closedConnectionCount = max(0, closedCount)
    }

    @discardableResult
    private static func pruneClosedRows(_ rows: inout [String: ConnectionRow]) -> Int {
        let closedEntries = rows.compactMap { (id, row) -> (String, Int64)? in
            guard let closedAt = row.closedAt else { return nil }
            return (id, closedAt)
        }
        guard closedEntries.count > closedConnectionsMax else { return 0 }
        let sorted = closedEntries.sorted { $0.1 < $1.1 }
        let toRemove = sorted.count - closedConnectionsMax
        for idx in 0..<toRemove {
            rows.removeValue(forKey: sorted[idx].0)
        }
        return toRemove
    }

    private static func appendHistory(_ history: [Int64], _ value: Int64) -> [Int64] {
        var next = history
        next.append(max(0, value))
        if next.count > statusHistoryLength {
            next.removeFirst(next.count - statusHistoryLength)
        }
        return next
    }

    private static func describeError(_ error: Error) -> (String, Bool) {
        if let grpc = error as? GRPCWebError {
            return (grpc.localizedDescription, grpc.isTerminal)
        }
        return (error.localizedDescription, false)
    }

    private func persistServers() {
        do {
            try store.save(ServersFileState(servers: servers, activeId: activeServerId))
        } catch {
            presentToast(L("保存实例配置失败：\(error.localizedDescription)", "Failed to save server configuration: \(error.localizedDescription)"))
        }
    }

    private func notifyMenuBar() {
        onMenuBarNeedsRefresh?()
    }

    // MARK: - Sleep/Wake & Network Change Resilience
    private func installSystemObservers() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.activeServer != nil else { return }
                self.reconnectNow()
            }
        }

        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let status = path.status
            Task { @MainActor in
                guard let self else { return }
                let previous = self.lastPathStatus
                self.lastPathStatus = status
                if previous != nil && previous != status && status == .satisfied && self.activeServer != nil {
                    self.reconnectNow()
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.rick.singbox-widget.netmonitor", qos: .utility))
        self.pathMonitor = monitor
    }
}
