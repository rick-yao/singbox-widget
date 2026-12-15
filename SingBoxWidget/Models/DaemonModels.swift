import Foundation

public struct DaemonVersion: Equatable, Sendable {
    public var version: String
    public var apiVersion: Int32

    public init(version: String = "", apiVersion: Int32 = 0) {
        self.version = version
        self.apiVersion = apiVersion
    }
}

public enum ServiceStatusType: Int32, Equatable, Sendable {
    case idle = 0
    case starting = 1
    case started = 2
    case stopping = 3
    case fatal = 4

    public var displayTitle: String {
        switch self {
        case .idle: return L("未启动", "Idle")
        case .starting: return L("启动中", "Starting")
        case .started: return L("运行中", "Running")
        case .stopping: return L("停止中", "Stopping")
        case .fatal: return L("启动异常", "Fatal")
        }
    }
}

public struct ServiceStatusMessage: Equatable, Sendable {
    public var status: ServiceStatusType
    public var errorMessage: String

    public init(status: ServiceStatusType = .idle, errorMessage: String = "") {
        self.status = status
        self.errorMessage = errorMessage
    }
}

public struct DaemonStatus: Equatable, Sendable {
    public var memory: UInt64
    public var goroutines: Int32
    public var connectionsIn: Int32
    public var connectionsOut: Int32
    public var trafficAvailable: Bool
    public var uplink: Int64
    public var downlink: Int64
    public var uplinkTotal: Int64
    public var downlinkTotal: Int64

    public init(
        memory: UInt64 = 0,
        goroutines: Int32 = 0,
        connectionsIn: Int32 = 0,
        connectionsOut: Int32 = 0,
        trafficAvailable: Bool = false,
        uplink: Int64 = 0,
        downlink: Int64 = 0,
        uplinkTotal: Int64 = 0,
        downlinkTotal: Int64 = 0
    ) {
        self.memory = memory
        self.goroutines = goroutines
        self.connectionsIn = connectionsIn
        self.connectionsOut = connectionsOut
        self.trafficAvailable = trafficAvailable
        self.uplink = uplink
        self.downlink = downlink
        self.uplinkTotal = uplinkTotal
        self.downlinkTotal = downlinkTotal
    }
}

public struct OutboundGroupItem: Identifiable, Equatable, Sendable {
    public var id: String { tag }
    public var tag: String
    public var type: String
    public var urlTestTime: Int64
    public var urlTestDelay: Int32

    public init(
        tag: String = "",
        type: String = "",
        urlTestTime: Int64 = 0,
        urlTestDelay: Int32 = 0
    ) {
        self.tag = tag
        self.type = type
        self.urlTestTime = urlTestTime
        self.urlTestDelay = urlTestDelay
    }
}

public struct OutboundGroup: Identifiable, Equatable, Sendable {
    public var id: String { tag }
    public var tag: String
    public var type: String
    public var selectable: Bool
    public var selected: String
    public var isExpand: Bool
    public var items: [OutboundGroupItem]

    public init(
        tag: String = "",
        type: String = "",
        selectable: Bool = false,
        selected: String = "",
        isExpand: Bool = false,
        items: [OutboundGroupItem] = []
    ) {
        self.tag = tag
        self.type = type
        self.selectable = selectable
        self.selected = selected
        self.isExpand = isExpand
        self.items = items
    }
}

public struct ClashModeStatusMessage: Equatable, Sendable {
    public var modeList: [String]
    public var currentMode: String

    public init(modeList: [String] = [], currentMode: String = "") {
        self.modeList = modeList
        self.currentMode = currentMode
    }
}

public enum ConnectionEventType: Int32, Equatable, Sendable {
    case new = 0
    case update = 1
    case closed = 2
}

public struct ConnectionProcessInfo: Equatable, Sendable {
    public var processId: UInt32
    public var userId: Int32
    public var userName: String
    public var processPath: String
    public var packageNames: [String]

    public init(
        processId: UInt32 = 0,
        userId: Int32 = 0,
        userName: String = "",
        processPath: String = "",
        packageNames: [String] = []
    ) {
        self.processId = processId
        self.userId = userId
        self.userName = userName
        self.processPath = processPath
        self.packageNames = packageNames
    }
}

public struct DaemonConnection: Identifiable, Equatable, Sendable {
    public var id: String
    public var inbound: String
    public var inboundType: String
    public var ipVersion: Int32
    public var network: String
    public var source: String
    public var destination: String
    public var domain: String
    public var protocolName: String
    public var user: String
    public var fromOutbound: String
    public var createdAt: Int64
    public var closedAt: Int64
    public var uplink: Int64
    public var downlink: Int64
    public var uplinkTotal: Int64
    public var downlinkTotal: Int64
    public var rule: String
    public var outbound: String
    public var outboundType: String
    public var chainList: [String]
    public var processInfo: ConnectionProcessInfo?

    public init(
        id: String = "",
        inbound: String = "",
        inboundType: String = "",
        ipVersion: Int32 = 0,
        network: String = "",
        source: String = "",
        destination: String = "",
        domain: String = "",
        protocolName: String = "",
        user: String = "",
        fromOutbound: String = "",
        createdAt: Int64 = 0,
        closedAt: Int64 = 0,
        uplink: Int64 = 0,
        downlink: Int64 = 0,
        uplinkTotal: Int64 = 0,
        downlinkTotal: Int64 = 0,
        rule: String = "",
        outbound: String = "",
        outboundType: String = "",
        chainList: [String] = [],
        processInfo: ConnectionProcessInfo? = nil
    ) {
        self.id = id
        self.inbound = inbound
        self.inboundType = inboundType
        self.ipVersion = ipVersion
        self.network = network
        self.source = source
        self.destination = destination
        self.domain = domain
        self.protocolName = protocolName
        self.user = user
        self.fromOutbound = fromOutbound
        self.createdAt = createdAt
        self.closedAt = closedAt
        self.uplink = uplink
        self.downlink = downlink
        self.uplinkTotal = uplinkTotal
        self.downlinkTotal = downlinkTotal
        self.rule = rule
        self.outbound = outbound
        self.outboundType = outboundType
        self.chainList = chainList
        self.processInfo = processInfo
    }

    public var displayTarget: String {
        domain.isEmpty ? destination : domain
    }

    public var primaryOutbound: String {
        chainList.last ?? outbound
    }

    public var displayChain: [String] {
        Array(chainList.reversed())
    }
}

public struct DaemonConnectionEvent: Equatable, Sendable {
    public var type: ConnectionEventType
    public var id: String
    public var connection: DaemonConnection?
    public var uplinkDelta: Int64
    public var downlinkDelta: Int64
    public var closedAt: Int64

    public init(
        type: ConnectionEventType = .new,
        id: String = "",
        connection: DaemonConnection? = nil,
        uplinkDelta: Int64 = 0,
        downlinkDelta: Int64 = 0,
        closedAt: Int64 = 0
    ) {
        self.type = type
        self.id = id
        self.connection = connection
        self.uplinkDelta = uplinkDelta
        self.downlinkDelta = downlinkDelta
        self.closedAt = closedAt
    }
}

public struct ConnectionEventsMessage: Equatable, Sendable {
    public var events: [DaemonConnectionEvent]
    public var reset: Bool

    public init(events: [DaemonConnectionEvent] = [], reset: Bool = false) {
        self.events = events
        self.reset = reset
    }
}

public struct ConnectionRow: Identifiable, Equatable, Sendable {
    public var id: String { connection.id }
    public var connection: DaemonConnection
    public var uplinkRate: Int64
    public var downlinkRate: Int64
    public var uplinkTotal: Int64
    public var downlinkTotal: Int64
    public var closedAt: Int64?

    public var isActive: Bool { closedAt == nil }

    public init(
        connection: DaemonConnection,
        uplinkRate: Int64 = 0,
        downlinkRate: Int64 = 0,
        uplinkTotal: Int64? = nil,
        downlinkTotal: Int64? = nil,
        closedAt: Int64? = nil
    ) {
        self.connection = connection
        self.uplinkRate = uplinkRate
        self.downlinkRate = downlinkRate
        self.uplinkTotal = uplinkTotal ?? connection.uplinkTotal
        self.downlinkTotal = downlinkTotal ?? connection.downlinkTotal
        self.closedAt = closedAt ?? (connection.closedAt > 0 ? connection.closedAt : nil)
    }
}

public enum ConnectionStateFilter: String, CaseIterable, Identifiable, Sendable {
    case active
    case closed
    case all
    case byRule

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .active: return L("活跃", "Active")
        case .closed: return L("已关闭", "Closed")
        case .all: return L("全部", "All")
        case .byRule: return L("按规则", "By Rule")
        }
    }
}

public struct DaemonRoutingRule: Equatable, Sendable, Identifiable {
    public var id: String
    public var type: String
    public var payload: String
    public var proxy: String
    public var orderIndex: Int

    public init(
        id: String,
        type: String,
        payload: String,
        proxy: String,
        orderIndex: Int = 0
    ) {
        self.id = id
        self.type = type
        self.payload = payload
        self.proxy = proxy
        self.orderIndex = orderIndex
    }

    /// True for non-routing protocol action entries (e.g. sing-box `sniff`, `hijack-dns`, `resolve`).
    public var isProtocolActionOnly: Bool {
        switch proxy.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "sniff", "hijack-dns", "resolve":
            return true
        default:
            return false
        }
    }
}

public struct ConnectionRuleGroup: Identifiable, Sendable {
    public let id: String
    public let conditionTitle: String
    public let targetLabel: String
    public let rawRuleText: String
    public let isConfigured: Bool
    public let orderIndex: Int
    public let rows: [ConnectionRow]
    public let totalUplinkRate: Int64
    public let totalDownlinkRate: Int64
    public let totalUplinkTotal: Int64
    public let totalDownlinkTotal: Int64
    public let latestCreatedAt: Int64

    public var activeCount: Int { rows.count }

    /// Strips sing-box `route(...)` wrapper from a rule target/action for clean display.
    public static func cleanTargetLabel(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("route("), trimmed.hasSuffix(")"), trimmed.count > 7 {
            let start = trimmed.index(trimmed.startIndex, offsetBy: 6)
            let end = trimmed.index(before: trimmed.endIndex)
            return String(trimmed[start..<end])
        }
        return trimmed
    }

    /// Splits a sing-box or Clash `connection.rule` string into `(conditionTitle, targetLabel)`.
    public static func parseRuleDisplay(_ rawRule: String, fallbackOutbound: String) -> (condition: String, target: String) {
        let trimmed = rawRule.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.caseInsensitiveCompare("final") == .orderedSame || trimmed.caseInsensitiveCompare("match") == .orderedSame {
            return (L("默认兜底 (final)", "Final (Default)"), fallbackOutbound)
        }
        if let arrowRange = trimmed.range(of: " => ") {
            let cond = String(trimmed[..<arrowRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            let rawTarget = String(trimmed[arrowRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanedTarget = cleanTargetLabel(rawTarget)
            return (cond.isEmpty ? trimmed : cond, cleanedTarget.isEmpty ? fallbackOutbound : cleanedTarget)
        }
        return (trimmed, fallbackOutbound)
    }

    /// Builds grouped active-connection rule cards, combining configured rules (when available from Clash API `GET /rules`)
    /// with live active connections, applying search and sort preferences.
    public static func buildGroups(
        connections: Dictionary<String, ConnectionRow>.Values,
        configuredRules: [DaemonRoutingRule],
        searchText: String,
        sortMode: ConnectionSortMode
    ) -> [ConnectionRuleGroup] {
        let trimmedQuery = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let loweredQuery = trimmedQuery.lowercased()
        let compiledQuery = CompiledConnectionQuery(searchText)
        let hasQuery = !compiledQuery.isEmpty

        // 1. Index configured routing rules (skipping pure protocol-action rules like sniff/hijack-dns).
        let routingRules = configuredRules.filter { !$0.isProtocolActionOnly }
        var keyToConfiguredIndex: [String: Int] = [:]
        keyToConfiguredIndex.reserveCapacity(routingRules.count * 2)

        for (idx, rule) in routingRules.enumerated() {
            let payload = rule.payload.trimmingCharacters(in: .whitespacesAndNewlines)
            let proxy = rule.proxy.trimmingCharacters(in: .whitespacesAndNewlines)
            let type = rule.type.trimmingCharacters(in: .whitespacesAndNewlines)

            if !payload.isEmpty && !proxy.isEmpty {
                let singboxKey = "\(payload) => \(proxy)"
                if keyToConfiguredIndex[singboxKey] == nil {
                    keyToConfiguredIndex[singboxKey] = idx
                }
            }
            if !payload.isEmpty && !type.isEmpty {
                let clashKey = "\(type)=\(payload)"
                if keyToConfiguredIndex[clashKey] == nil {
                    keyToConfiguredIndex[clashKey] = idx
                }
            }
            if !payload.isEmpty, keyToConfiguredIndex[payload] == nil {
                keyToConfiguredIndex[payload] = idx
            }
            if payload.isEmpty && type.caseInsensitiveCompare("match") == .orderedSame {
                if keyToConfiguredIndex["Match"] == nil { keyToConfiguredIndex["Match"] = idx }
                if keyToConfiguredIndex["match"] == nil { keyToConfiguredIndex["match"] = idx }
                if keyToConfiguredIndex["final"] == nil { keyToConfiguredIndex["final"] = idx }
                if keyToConfiguredIndex[""] == nil { keyToConfiguredIndex[""] = idx }
            }
        }

        // 2. Bucket all active connections into either a configured rule slot or a dynamic rule bucket.
        var configuredBuckets: [[ConnectionRow]] = Array(repeating: [], count: routingRules.count)
        var dynamicBuckets: [String: [ConnectionRow]] = [:]

        for row in connections where row.isActive {
            let rawRule = row.connection.rule.trimmingCharacters(in: .whitespacesAndNewlines)
            if let matchedIndex = keyToConfiguredIndex[rawRule] {
                configuredBuckets[matchedIndex].append(row)
            } else {
                let normalizedKey: String
                if rawRule.isEmpty || rawRule.caseInsensitiveCompare("final") == .orderedSame {
                    normalizedKey = "final"
                } else {
                    normalizedKey = rawRule
                }
                dynamicBuckets[normalizedKey, default: []].append(row)
            }
        }

        func sortRows(_ list: inout [ConnectionRow]) {
            list.sort { lhs, rhs in
                switch sortMode {
                case .traffic:
                    let l = lhs.uplinkRate + lhs.downlinkRate
                    let r = rhs.uplinkRate + rhs.downlinkRate
                    if l != r { return l > r }
                case .trafficTotal:
                    let l = lhs.uplinkTotal + lhs.downlinkTotal
                    let r = rhs.uplinkTotal + rhs.downlinkTotal
                    if l != r { return l > r }
                case .date:
                    break
                }
                if lhs.connection.createdAt != rhs.connection.createdAt {
                    return lhs.connection.createdAt > rhs.connection.createdAt
                }
                return lhs.id < rhs.id
            }
        }

        func makeGroup(
            id: String,
            conditionTitle: String,
            targetLabel: String,
            rawRuleText: String,
            isConfigured: Bool,
            orderIndex: Int,
            rawRows: [ConnectionRow]
        ) -> ConnectionRuleGroup? {
            var matchedRows = rawRows
            if hasQuery {
                let ruleTextMatches =
                    conditionTitle.lowercased().contains(loweredQuery)
                    || targetLabel.lowercased().contains(loweredQuery)
                    || rawRuleText.lowercased().contains(loweredQuery)
                if !ruleTextMatches {
                    matchedRows = rawRows.filter { compiledQuery.matches($0) }
                    if matchedRows.isEmpty {
                        return nil
                    }
                }
            }

            sortRows(&matchedRows)

            var upRate: Int64 = 0
            var downRate: Int64 = 0
            var upTotal: Int64 = 0
            var downTotal: Int64 = 0
            var latest: Int64 = 0
            for row in matchedRows {
                upRate += row.uplinkRate
                downRate += row.downlinkRate
                upTotal += row.uplinkTotal
                downTotal += row.downlinkTotal
                if row.connection.createdAt > latest {
                    latest = row.connection.createdAt
                }
            }

            return ConnectionRuleGroup(
                id: id,
                conditionTitle: conditionTitle,
                targetLabel: targetLabel,
                rawRuleText: rawRuleText,
                isConfigured: isConfigured,
                orderIndex: orderIndex,
                rows: matchedRows,
                totalUplinkRate: upRate,
                totalDownlinkRate: downRate,
                totalUplinkTotal: upTotal,
                totalDownlinkTotal: downTotal,
                latestCreatedAt: latest
            )
        }

        var result: [ConnectionRuleGroup] = []
        result.reserveCapacity(routingRules.count + dynamicBuckets.count)

        // 3. Emit configured rules.
        for (idx, rule) in routingRules.enumerated() {
            let payload = rule.payload.trimmingCharacters(in: .whitespacesAndNewlines)
            let type = rule.type.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanedTarget = cleanTargetLabel(rule.proxy)
            let condition: String
            if payload.isEmpty {
                if type.caseInsensitiveCompare("match") == .orderedSame || type.isEmpty {
                    condition = L("默认兜底 (final)", "Final (Default)")
                } else {
                    condition = type
                }
            } else if !type.isEmpty && type.caseInsensitiveCompare("default") != .orderedSame && type.caseInsensitiveCompare("logical") != .orderedSame {
                condition = "\(type)=\(payload)"
            } else {
                condition = payload
            }
            let rawText = payload.isEmpty ? rule.proxy : "\(condition) => \(rule.proxy)"
            if let group = makeGroup(
                id: "cfg:\(rule.id):\(idx)",
                conditionTitle: condition,
                targetLabel: cleanedTarget,
                rawRuleText: rawText,
                isConfigured: true,
                orderIndex: rule.orderIndex,
                rawRows: configuredBuckets[idx]
            ) {
                result.append(group)
            }
        }

        // 4. Emit dynamic rules (e.g. sing-box `final`, or all matched rules in native mode).
        let dynamicBaseOrder = routingRules.count + 10_000
        for (rawKey, rows) in dynamicBuckets {
            let fallbackOutbound = rows.first?.connection.primaryOutbound ?? ""
            let parsed = parseRuleDisplay(rawKey, fallbackOutbound: fallbackOutbound)
            if let group = makeGroup(
                id: "dyn:\(rawKey)",
                conditionTitle: parsed.condition,
                targetLabel: parsed.target,
                rawRuleText: rawKey,
                isConfigured: false,
                orderIndex: dynamicBaseOrder,
                rawRows: rows
            ) {
                result.append(group)
            }
        }

        // 5. Sort groups: rules with active connections first, then 0-hit configured rules in config order.
        result.sort { lhs, rhs in
            let lHas = !lhs.rows.isEmpty
            let rHas = !rhs.rows.isEmpty
            if lHas != rHas {
                return lHas
            }
            if !lHas && !rHas {
                if lhs.orderIndex != rhs.orderIndex {
                    return lhs.orderIndex < rhs.orderIndex
                }
                return lhs.conditionTitle < rhs.conditionTitle
            }
            switch sortMode {
            case .traffic:
                let lRate = lhs.totalUplinkRate + lhs.totalDownlinkRate
                let rRate = rhs.totalUplinkRate + rhs.totalDownlinkRate
                if lRate != rRate { return lRate > rRate }
            case .trafficTotal:
                let lTotal = lhs.totalUplinkTotal + lhs.totalDownlinkTotal
                let rTotal = rhs.totalUplinkTotal + rhs.totalDownlinkTotal
                if lTotal != rTotal { return lTotal > rTotal }
            case .date:
                break
            }
            if lhs.rows.count != rhs.rows.count {
                return lhs.rows.count > rhs.rows.count
            }
            if lhs.latestCreatedAt != rhs.latestCreatedAt {
                return lhs.latestCreatedAt > rhs.latestCreatedAt
            }
            if lhs.orderIndex != rhs.orderIndex {
                return lhs.orderIndex < rhs.orderIndex
            }
            return lhs.conditionTitle < rhs.conditionTitle
        }

        return result
    }
}

public enum ConnectionSortMode: String, CaseIterable, Identifiable, Sendable {
    case date
    case traffic
    case trafficTotal

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .date: return L("按时间", "Time")
        case .traffic: return L("按速率", "Speed")
        case .trafficTotal: return L("按总流量", "Traffic")
        }
    }
}

public enum DelayTone: Equatable, Sendable {
    case neutral
    case good
    case medium
    case bad

    public static func from(delayMs: Int32) -> DelayTone {
        if delayMs <= 0 { return .neutral }
        if delayMs < 800 { return .good }
        if delayMs < 1500 { return .medium }
        return .bad
    }
}

// MARK: - Tailscale Models

public struct TailscalePeer: Identifiable, Equatable, Sendable {
    public var id: String { stableID.isEmpty ? (dnsName.isEmpty ? hostName : dnsName) : stableID }
    public var hostName: String
    public var dnsName: String
    public var os: String
    public var tailscaleIPs: [String]
    public var online: Bool
    public var exitNode: Bool
    public var exitNodeOption: Bool
    public var active: Bool
    public var rxBytes: Int64
    public var txBytes: Int64
    public var keyExpiry: Int64
    public var stableID: String
    public var expired: Bool
    public var sshHostKeys: [String]
    public var shareeNode: Bool
    public var lastSeen: Int64
    public var canReceiveFiles: Bool

    public init(
        hostName: String = "",
        dnsName: String = "",
        os: String = "",
        tailscaleIPs: [String] = [],
        online: Bool = false,
        exitNode: Bool = false,
        exitNodeOption: Bool = false,
        active: Bool = false,
        rxBytes: Int64 = 0,
        txBytes: Int64 = 0,
        keyExpiry: Int64 = 0,
        stableID: String = "",
        expired: Bool = false,
        sshHostKeys: [String] = [],
        shareeNode: Bool = false,
        lastSeen: Int64 = 0,
        canReceiveFiles: Bool = false
    ) {
        self.hostName = hostName
        self.dnsName = dnsName
        self.os = os
        self.tailscaleIPs = tailscaleIPs
        self.online = online
        self.exitNode = exitNode
        self.exitNodeOption = exitNodeOption
        self.active = active
        self.rxBytes = rxBytes
        self.txBytes = txBytes
        self.keyExpiry = keyExpiry
        self.stableID = stableID
        self.expired = expired
        self.sshHostKeys = sshHostKeys
        self.shareeNode = shareeNode
        self.lastSeen = lastSeen
        self.canReceiveFiles = canReceiveFiles
    }

    public var displayName: String {
        if !dnsName.isEmpty {
            return String(dnsName.split(separator: ".").first ?? Substring(dnsName))
        }
        return hostName
    }

    public var magicDNSName: String {
        dnsName.hasSuffix(".") ? String(dnsName.dropLast()) : dnsName
    }

    public var ipv4: String? {
        tailscaleIPs.first { !$0.contains(":") }
    }

    public var ipv6: String? {
        tailscaleIPs.first { $0.contains(":") }
    }
}

public struct TailscaleUserGroup: Identifiable, Equatable, Sendable {
    public var id: Int64 { userID }
    public var userID: Int64
    public var loginName: String
    public var displayName: String
    public var profilePicURL: String
    public var peers: [TailscalePeer]

    public init(
        userID: Int64 = 0,
        loginName: String = "",
        displayName: String = "",
        profilePicURL: String = "",
        peers: [TailscalePeer] = []
    ) {
        self.userID = userID
        self.loginName = loginName
        self.displayName = displayName
        self.profilePicURL = profilePicURL
        self.peers = peers
    }

    public var headerTitle: String {
        displayName.isEmpty ? loginName : displayName
    }
}

public struct TailscaleEndpointStatus: Identifiable, Equatable, Sendable {
    public var id: String { endpointTag }
    public var endpointTag: String
    public var backendState: String
    public var stateText: String
    public var authURL: String
    public var networkName: String
    public var magicDNSSuffix: String
    public var selfPeer: TailscalePeer?
    public var userGroups: [TailscaleUserGroup]
    public var exitNode: TailscalePeer?
    public var keyAuth: Bool
    public var canShareFiles: Bool
    public var waitingFileCount: Int32
    public var receivingFileCount: Int32
    public var unreadFileCount: Int32

    public init(
        endpointTag: String = "",
        backendState: String = "",
        stateText: String = "",
        authURL: String = "",
        networkName: String = "",
        magicDNSSuffix: String = "",
        selfPeer: TailscalePeer? = nil,
        userGroups: [TailscaleUserGroup] = [],
        exitNode: TailscalePeer? = nil,
        keyAuth: Bool = false,
        canShareFiles: Bool = false,
        waitingFileCount: Int32 = 0,
        receivingFileCount: Int32 = 0,
        unreadFileCount: Int32 = 0
    ) {
        self.endpointTag = endpointTag
        self.backendState = backendState
        self.stateText = stateText
        self.authURL = authURL
        self.networkName = networkName
        self.magicDNSSuffix = magicDNSSuffix
        self.selfPeer = selfPeer
        self.userGroups = userGroups
        self.exitNode = exitNode
        self.keyAuth = keyAuth
        self.canShareFiles = canShareFiles
        self.waitingFileCount = waitingFileCount
        self.receivingFileCount = receivingFileCount
        self.unreadFileCount = unreadFileCount
    }

    public var isRunning: Bool {
        backendState == "Running"
    }

    public var allPeers: [TailscalePeer] {
        userGroups.flatMap(\.peers)
    }

    public var exitNodeCandidates: [TailscalePeer] {
        allPeers.filter(\.exitNodeOption)
    }
}

public struct TailscalePingResponse: Equatable, Sendable {
    public var latencyMs: Double
    public var isDirect: Bool
    public var endpoint: String
    public var derpRegionID: Int32
    public var derpRegionCode: String
    public var error: String
    public var peerRelay: String

    public init(
        latencyMs: Double = 0,
        isDirect: Bool = false,
        endpoint: String = "",
        derpRegionID: Int32 = 0,
        derpRegionCode: String = "",
        error: String = "",
        peerRelay: String = ""
    ) {
        self.latencyMs = latencyMs
        self.isDirect = isDirect
        self.endpoint = endpoint
        self.derpRegionID = derpRegionID
        self.derpRegionCode = derpRegionCode
        self.error = error
        self.peerRelay = peerRelay
    }
}

// MARK: - Logs Models

public enum DaemonLogLevel: Int32, CaseIterable, Identifiable, Comparable, Sendable {
    case panic = 0
    case fatal = 1
    case error = 2
    case warn = 3
    case info = 4
    case debug = 5
    case trace = 6

    public var id: Int32 { rawValue }

    public static func < (lhs: DaemonLogLevel, rhs: DaemonLogLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var title: String {
        switch self {
        case .panic: return "Panic"
        case .fatal: return "Fatal"
        case .error: return "Error"
        case .warn: return "Warn"
        case .info: return "Info"
        case .debug: return "Debug"
        case .trace: return "Trace"
        }
    }

    public static let filterOptions: [DaemonLogLevel] = [.error, .warn, .info, .debug, .trace]
}

public enum LogLevelFilterPreference: String, CaseIterable, Identifiable, Sendable {
    case `default`
    case error
    case warn
    case info
    case debug
    case trace

    public var id: String { rawValue }

    public var logLevel: DaemonLogLevel? {
        switch self {
        case .default: return nil
        case .error: return .error
        case .warn: return .warn
        case .info: return .info
        case .debug: return .debug
        case .trace: return .trace
        }
    }

    public func displayTitle(defaultLevel: DaemonLogLevel?) -> String {
        switch self {
        case .default:
            if let defaultLevel {
                return L("默认 (\(defaultLevel.title))", "Default (\(defaultLevel.title))")
            }
            return L("默认", "Default")
        case .error: return "Error"
        case .warn: return "Warn"
        case .info: return "Info"
        case .debug: return "Debug"
        case .trace: return "Trace"
        }
    }
}

public struct DaemonLogMessage: Equatable, Sendable {
    public var level: DaemonLogLevel
    public var message: String

    public init(level: DaemonLogLevel = .info, message: String = "") {
        self.level = level
        self.message = message
    }
}

public struct DaemonLogBatch: Equatable, Sendable {
    public var messages: [DaemonLogMessage]
    public var reset: Bool

    public init(messages: [DaemonLogMessage] = [], reset: Bool = false) {
        self.messages = messages
        self.reset = reset
    }
}

public struct DaemonLogEntry: Identifiable, Equatable, Sendable {
    public let id: UInt64
    public let level: DaemonLogLevel
    public let message: String
    public let plainText: String

    public init(id: UInt64, level: DaemonLogLevel, message: String) {
        self.id = id
        self.level = level
        self.message = message
        self.plainText = ANSIParser.strip(message)
    }
}

// MARK: - Deprecated Warnings Models

public struct DaemonDeprecatedWarning: Identifiable, Equatable, Sendable {
    public var id: String { "\(deprecatedVersion)|\(scheduledVersion)|\(message)" }
    public var message: String
    public var impending: Bool
    public var migrationLink: String
    public var description: String
    public var deprecatedVersion: String
    public var scheduledVersion: String

    public init(
        message: String = "",
        impending: Bool = false,
        migrationLink: String = "",
        description: String = "",
        deprecatedVersion: String = "",
        scheduledVersion: String = ""
    ) {
        self.message = message
        self.impending = impending
        self.migrationLink = migrationLink
        self.description = description
        self.deprecatedVersion = deprecatedVersion
        self.scheduledVersion = scheduledVersion
    }

    public var validMigrationURL: URL? {
        guard !migrationLink.isEmpty,
              let url = URL(string: migrationLink),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }
}

// MARK: - Network Diagnostics Tools Models

public enum NetworkToolMode: String, CaseIterable, Identifiable, Sendable {
    case networkQuality
    case stun

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .networkQuality: return L("网络质量", "Network Quality")
        case .stun: return "STUN / NAT"
        }
    }

    public var systemImage: String {
        switch self {
        case .networkQuality: return "speedometer"
        case .stun: return "arrow.triangle.2.circlepath"
        }
    }
}

public struct NetworkQualityTestRequest: Equatable, Sendable {
    public static let defaultConfigURL = "https://mensura.cdn-apple.com/api/v1/gm/config"

    public var configURL: String
    public var outboundTag: String
    public var serial: Bool
    public var maxRuntimeSeconds: Int32
    public var http3: Bool

    public init(
        configURL: String = Self.defaultConfigURL,
        outboundTag: String = "",
        serial: Bool = false,
        maxRuntimeSeconds: Int32 = 20,
        http3: Bool = false
    ) {
        self.configURL = configURL
        self.outboundTag = outboundTag
        self.serial = serial
        self.maxRuntimeSeconds = maxRuntimeSeconds
        self.http3 = http3
    }
}

public struct NetworkQualityTestProgress: Equatable, Sendable {
    public var phase: Int32
    public var downloadCapacity: Int64
    public var uploadCapacity: Int64
    public var downloadRPM: Int32
    public var uploadRPM: Int32
    public var idleLatencyMs: Int32
    public var elapsedMs: Int64
    public var isFinal: Bool
    public var error: String
    public var downloadCapacityAccuracy: Int32
    public var uploadCapacityAccuracy: Int32
    public var downloadRPMAccuracy: Int32
    public var uploadRPMAccuracy: Int32

    public init(
        phase: Int32 = 0,
        downloadCapacity: Int64 = 0,
        uploadCapacity: Int64 = 0,
        downloadRPM: Int32 = 0,
        uploadRPM: Int32 = 0,
        idleLatencyMs: Int32 = 0,
        elapsedMs: Int64 = 0,
        isFinal: Bool = false,
        error: String = "",
        downloadCapacityAccuracy: Int32 = 0,
        uploadCapacityAccuracy: Int32 = 0,
        downloadRPMAccuracy: Int32 = 0,
        uploadRPMAccuracy: Int32 = 0
    ) {
        self.phase = phase
        self.downloadCapacity = downloadCapacity
        self.uploadCapacity = uploadCapacity
        self.downloadRPM = downloadRPM
        self.uploadRPM = uploadRPM
        self.idleLatencyMs = idleLatencyMs
        self.elapsedMs = elapsedMs
        self.isFinal = isFinal
        self.error = error
        self.downloadCapacityAccuracy = downloadCapacityAccuracy
        self.uploadCapacityAccuracy = uploadCapacityAccuracy
        self.downloadRPMAccuracy = downloadRPMAccuracy
        self.uploadRPMAccuracy = uploadRPMAccuracy
    }
}

public struct STUNTestRequest: Equatable, Sendable {
    public static let defaultServer = "stun.voipgate.com:3478"

    public var server: String
    public var outboundTag: String

    public init(server: String = Self.defaultServer, outboundTag: String = "") {
        self.server = server
        self.outboundTag = outboundTag
    }
}

public struct STUNTestProgress: Equatable, Sendable {
    public var phase: Int32
    public var externalAddr: String
    public var latencyMs: Int32
    public var natMapping: Int32
    public var natFiltering: Int32
    public var isFinal: Bool
    public var error: String
    public var natTypeSupported: Bool

    public init(
        phase: Int32 = 0,
        externalAddr: String = "",
        latencyMs: Int32 = 0,
        natMapping: Int32 = 0,
        natFiltering: Int32 = 0,
        isFinal: Bool = false,
        error: String = "",
        natTypeSupported: Bool = false
    ) {
        self.phase = phase
        self.externalAddr = externalAddr
        self.latencyMs = latencyMs
        self.natMapping = natMapping
        self.natFiltering = natFiltering
        self.isFinal = isFinal
        self.error = error
        self.natTypeSupported = natTypeSupported
    }
}
