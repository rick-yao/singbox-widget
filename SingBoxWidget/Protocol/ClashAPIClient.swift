import Foundation
import os

public final class ClashAPIClient: BackendTransport, @unchecked Sendable {
    public static let defaultDelayTestURL = "https://www.gstatic.com/generate_204"
    public static let defaultDelayTimeoutMs = 5000

    public let server: ServerConfig
    public var resolvedMode: ResolvedAPIMode { .clash }

    private let baseURL: URL?
    private let authHeader: String?
    private let session: URLSession
    private let delegate: ClashSessionDelegate

    private let activeWebSockets = OSAllocatedUnfairLock<[UUID: URLSessionWebSocketTask]>(initialState: [:])
    private let modeContinuations = OSAllocatedUnfairLock<[UUID: AsyncThrowingStream<String, Error>.Continuation]>(initialState: [:])
    private let groupsRefreshContinuations = OSAllocatedUnfairLock<[UUID: AsyncStream<Void>.Continuation]>(initialState: [:])
    private let lastKnownGroups = OSAllocatedUnfairLock<[String: [String]]>(initialState: [:])
    private let statusAccumulator = OSAllocatedUnfairLock<ClashStatusAccumulator>(initialState: ClashStatusAccumulator())

    private static let pathSegmentAllowed: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.remove(charactersIn: "/?#%")
        return set
    }()

    public init(server: ServerConfig) {
        self.server = server
        self.baseURL = server.connectURL
        self.authHeader = server.secret.isEmpty ? nil : "Bearer \(server.secret)"
        self.delegate = ClashSessionDelegate(allowInsecureTLS: server.allowInsecureTLS)

        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.timeoutIntervalForRequest = 60 * 60 * 24
        config.timeoutIntervalForResource = 60 * 60 * 24 * 7
        self.session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    public func invalidate() {
        let tasks = activeWebSockets.withLock { map -> [URLSessionWebSocketTask] in
            let all = Array(map.values)
            map.removeAll()
            return all
        }
        for task in tasks {
            task.cancel(with: .goingAway, reason: nil)
        }
        let modeConts = modeContinuations.withLock { map -> [AsyncThrowingStream<String, Error>.Continuation] in
            let all = Array(map.values)
            map.removeAll()
            return all
        }
        for cont in modeConts {
            cont.finish()
        }
        let groupConts = groupsRefreshContinuations.withLock { map -> [AsyncStream<Void>.Continuation] in
            let all = Array(map.values)
            map.removeAll()
            return all
        }
        for cont in groupConts {
            cont.finish()
        }
        session.invalidateAndCancel()
    }

    // MARK: - Static Probe for Auto-Detection & Test Connection

    public static func probeVersion(server: ServerConfig, timeoutSeconds: Double = 8) async throws -> DaemonVersion {
        let client = ClashAPIClient(server: server)
        defer { client.invalidate() }
        return try await client.getVersion(timeout: timeoutSeconds)
    }

    // MARK: - Unary Requests

    public func getVersion(timeout: TimeInterval = 8) async throws -> DaemonVersion {
        let (data, response) = try await performHTTP(
            method: "GET",
            pathSegments: ["version"],
            timeout: timeout,
            acceptJSON: true
        )

        // Guard against SPA HTML fallback (e.g., sing-box-dashboard serving index.html with 200 OK on unknown GET routes).
        if let contentType = response.value(forHTTPHeaderField: "Content-Type")?.lowercased(),
           contentType.contains("text/html") {
            throw GRPCWebError.decodeFailed(L("目标服务返回了 HTML 页面，不是 Clash API", "Server returned HTML instead of Clash API JSON"))
        }
        if let firstNonWS = data.first(where: { $0 != 0x20 && $0 != 0x09 && $0 != 0x0A && $0 != 0x0D }),
           firstNonWS == UInt8(ascii: "<") {
            throw GRPCWebError.decodeFailed(L("目标服务返回了 HTML 页面，不是 Clash API", "Server returned HTML instead of Clash API JSON"))
        }

        let dto: ClashVersionDTO
        do {
            dto = try JSONDecoder().decode(ClashVersionDTO.self, from: data)
        } catch {
            throw GRPCWebError.decodeFailed(L("响应不是有效的 Clash API JSON", "Response is not valid Clash API JSON"))
        }

        let rawVersion = dto.version.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawVersion.isEmpty else {
            throw GRPCWebError.decodeFailed(L("响应缺少版本信息", "Version field missing in Clash API response"))
        }

        let normalized = Self.normalizeVersionString(rawVersion)
        return DaemonVersion(version: normalized, apiVersion: 0)
    }

    public func getClashModeStatus(timeout: TimeInterval = 10) async throws -> ClashModeStatusMessage {
        let (data, _) = try await performHTTP(method: "GET", pathSegments: ["configs"], timeout: timeout)
        let dto = try JSONDecoder().decode(ClashConfigsDTO.self, from: data)
        return Self.mapClashModeStatus(dto)
    }

    public func setClashMode(_ mode: String) async throws {
        let body = try JSONEncoder().encode(["mode": mode])
        _ = try await performHTTP(
            method: "PATCH",
            pathSegments: ["configs"],
            body: body,
            timeout: 10
        )
        broadcastMode(mode)
    }

    public func selectOutbound(groupTag: String, outboundTag: String) async throws {
        let body = try JSONEncoder().encode(["name": outboundTag])
        _ = try await performHTTP(
            method: "PUT",
            pathSegments: ["proxies", groupTag],
            body: body,
            timeout: 10
        )
        triggerGroupsRefresh()
    }

    public func urlTest(outboundTag: String) async throws {
        let queryItems = [
            URLQueryItem(name: "url", value: Self.defaultDelayTestURL),
            URLQueryItem(name: "timeout", value: String(Self.defaultDelayTimeoutMs)),
        ]

        // Determine whether target is a known group or an individual outbound.
        var knownMembers = lastKnownGroups.withLock { $0[outboundTag] }
        if knownMembers == nil && !outboundTag.isEmpty {
            if let snapshot = try? await fetchGroupsSnapshot() {
                knownMembers = snapshot.groupMembers[outboundTag]
            }
        }

        if let members = knownMembers, !members.isEmpty {
            // Try Clash Meta / sing-box bulk group delay endpoint first.
            do {
                _ = try await performHTTP(
                    method: "GET",
                    pathSegments: ["group", outboundTag, "delay"],
                    queryItems: queryItems,
                    timeout: 30,
                    acceptTimeoutStatus: true
                )
            } catch let err as GRPCWebError where Self.isFallbackableDelayStatus(err) {
                // Fallback for cores without /group/{name}/delay: test members with bounded concurrency.
                await testMembersConcurrently(members: members, queryItems: queryItems, maxConcurrency: 8)
            }
        } else if !outboundTag.isEmpty {
            _ = try await performHTTP(
                method: "GET",
                pathSegments: ["proxies", outboundTag, "delay"],
                queryItems: queryItems,
                timeout: 15,
                acceptTimeoutStatus: true
            )
        }

        triggerGroupsRefresh()
    }

    public func closeConnection(id: String) async throws {
        _ = try await performHTTP(
            method: "DELETE",
            pathSegments: ["connections", id],
            timeout: 10
        )
    }

    public func closeAllConnections() async throws {
        _ = try await performHTTP(
            method: "DELETE",
            pathSegments: ["connections"],
            timeout: 10
        )
    }

    public func getRules(timeout: TimeInterval = 10) async throws -> [DaemonRoutingRule] {
        let (data, _) = try await performHTTP(
            method: "GET",
            pathSegments: ["rules"],
            timeout: timeout
        )
        let dto = try JSONDecoder().decode(ClashRulesResponseDTO.self, from: data)
        let rawRules = dto.rules ?? []
        return rawRules.enumerated().map { idx, item in
            DaemonRoutingRule(
                id: "rule-\(idx)",
                type: item.type ?? "",
                payload: item.payload ?? "",
                proxy: item.proxy ?? "",
                orderIndex: idx
            )
        }
    }

    public func getDefaultLogLevel(timeout: TimeInterval = 10) async throws -> DaemonLogLevel {
        let (data, _) = try await performHTTP(method: "GET", pathSegments: ["configs"], timeout: timeout)
        let dto = try JSONDecoder().decode(ClashConfigsDTO.self, from: data)
        return Self.parseClashLogLevel(dto.logLevel ?? "info")
    }

    public func clearLogs(timeout: TimeInterval = 10) async throws {
        // Clash API does not expose server-side log clearing; AppState clears local logEntries.
    }

    public func getDeprecatedWarnings(timeout: TimeInterval = 10) async throws -> [DaemonDeprecatedWarning] {
        []
    }

    public func setTailscaleExitNode(endpointTag: String, stableID: String) async throws {}

    public func tailscaleLogout(endpointTag: String) async throws {}

    // MARK: - Streams

    public func subscribeServiceStatus() -> AsyncThrowingStream<ServiceStatusMessage, Error> {
        AsyncThrowingStream { continuation in
            let task = Task { [weak self] in
                guard let self else {
                    continuation.finish()
                    return
                }
                do {
                    _ = try await self.getVersion(timeout: 8)
                    continuation.yield(ServiceStatusMessage(status: .started))

                    while !Task.isCancelled {
                        try await Task.sleep(nanoseconds: 15_000_000_000)
                        guard !Task.isCancelled else { break }
                        _ = try await self.getVersion(timeout: 8)
                        continuation.yield(ServiceStatusMessage(status: .started))
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    public func subscribeStatus(
        intervalNanoseconds: Int64 = DaemonClient.subscriptionIntervalNanoseconds,
        includeOverviewMetrics: Bool = true
    ) -> AsyncThrowingStream<DaemonStatus, Error> {
        _ = intervalNanoseconds
        return AsyncThrowingStream { continuation in
            let task = Task { [weak self] in
                guard let self else {
                    continuation.finish()
                    return
                }

                let memoryTask: Task<Void, Never>?
                let summaryTask: Task<Void, Never>?
                if includeOverviewMetrics {
                    memoryTask = Task { [weak self] in
                        guard let self else { return }
                        await self.runMemoryLoop()
                    }
                    summaryTask = Task { [weak self] in
                        guard let self else { return }
                        await self.runConnectionsSummaryLoop()
                    }
                } else {
                    memoryTask = nil
                    summaryTask = nil
                }

                defer {
                    memoryTask?.cancel()
                    summaryTask?.cancel()
                }

                let trafficDecoder = JSONDecoder()
                do {
                    try await self.streamWebSocketJSON(
                        pathSegments: ["traffic"],
                        queryItems: []
                    ) { data in
                        if let traffic = try? trafficDecoder.decode(ClashTrafficDTO.self, from: data) {
                            let snap = self.statusAccumulator.withLock { $0 }
                            let status = DaemonStatus(
                                memory: snap.memory,
                                goroutines: 0,
                                connectionsIn: snap.activeConnections,
                                connectionsOut: 0,
                                trafficAvailable: true,
                                uplink: traffic.up,
                                downlink: traffic.down,
                                uplinkTotal: snap.uploadTotal,
                                downlinkTotal: snap.downloadTotal
                            )
                            continuation.yield(status)
                        }
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    public func subscribeClashMode() -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let token = UUID()
            modeContinuations.withLock { $0[token] = continuation }

            let task = Task { [weak self] in
                guard let self else {
                    continuation.finish()
                    return
                }
                var lastMode: String?
                do {
                    while !Task.isCancelled {
                        try await Task.sleep(nanoseconds: 5_000_000_000)
                        guard !Task.isCancelled else { break }
                        let status = try await self.getClashModeStatus(timeout: 8)
                        if !status.currentMode.isEmpty && status.currentMode != lastMode {
                            lastMode = status.currentMode
                            continuation.yield(status.currentMode)
                        }
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { [weak self] _ in
                task.cancel()
                _ = self?.modeContinuations.withLock { $0.removeValue(forKey: token) }
            }
        }
    }

    public func subscribeGroups() -> AsyncThrowingStream<[OutboundGroup], Error> {
        AsyncThrowingStream { continuation in
            let token = UUID()
            let (refreshStream, refreshCont) = AsyncStream.makeStream(of: Void.self)
            groupsRefreshContinuations.withLock { $0[token] = refreshCont }

            let task = Task { [weak self] in
                guard let self else {
                    continuation.finish()
                    return
                }
                let decoder = JSONDecoder()
                do {
                    let initial = try await self.fetchGroupsSnapshot(decoder: decoder)
                    continuation.yield(initial.groups)

                    // Periodic ticker task feeds the same refresh signal every 3s.
                    let ticker = Task {
                        while !Task.isCancelled {
                            try? await Task.sleep(nanoseconds: 3_000_000_000)
                            guard !Task.isCancelled else { break }
                            refreshCont.yield(())
                        }
                    }
                    defer { ticker.cancel() }

                    for await _ in refreshStream {
                        guard !Task.isCancelled else { break }
                        let updated = try await self.fetchGroupsSnapshot(decoder: decoder)
                        continuation.yield(updated.groups)
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { [weak self] _ in
                task.cancel()
                let removed = self?.groupsRefreshContinuations.withLock { $0.removeValue(forKey: token) }
                removed?.finish()
            }
        }
    }

    public func subscribeConnections(
        intervalNanoseconds: Int64 = DaemonClient.subscriptionIntervalNanoseconds
    ) -> AsyncThrowingStream<ConnectionEventsMessage, Error> {
        let intervalMs = max(250, Int(intervalNanoseconds / 1_000_000))

        return AsyncThrowingStream { continuation in
            let task = Task { [weak self] in
                guard let self else {
                    continuation.finish()
                    return
                }
                var diffState = ClashConnectionDiffState()
                let decoder = JSONDecoder()

                do {
                    try await self.streamWebSocketJSON(
                        pathSegments: ["connections"],
                        queryItems: [URLQueryItem(name: "interval", value: String(intervalMs))]
                    ) { data in
                        if let result = try? diffState.decodeAndApply(jsonData: data, decoder: decoder) {
                            let nowNs = DispatchTime.now().uptimeNanoseconds
                            self.statusAccumulator.withLock { acc in
                                if let up = result.uploadTotal { acc.uploadTotal = up }
                                if let down = result.downloadTotal { acc.downloadTotal = down }
                                acc.activeConnections = Int32(result.activeCount)
                                acc.lastWSConnectionsTickNs = nowNs
                            }
                            if result.batch.reset || !result.batch.events.isEmpty {
                                continuation.yield(result.batch)
                            }
                        }
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch let err as GRPCWebError where err.isTerminal {
                    continuation.finish(throwing: err)
                } catch {
                    // Fallback to HTTP polling if WebSocket upgrade on /connections is blocked by a proxy.
                    do {
                        while !Task.isCancelled {
                            let (data, _) = try await self.performHTTP(
                                method: "GET",
                                pathSegments: ["connections"],
                                timeout: 10
                            )
                            let result = try diffState.decodeAndApply(jsonData: data, decoder: decoder)
                            let nowNs = DispatchTime.now().uptimeNanoseconds
                            self.statusAccumulator.withLock { acc in
                                if let up = result.uploadTotal { acc.uploadTotal = up }
                                if let down = result.downloadTotal { acc.downloadTotal = down }
                                acc.activeConnections = Int32(result.activeCount)
                                acc.lastWSConnectionsTickNs = nowNs
                            }
                            if result.batch.reset || !result.batch.events.isEmpty {
                                continuation.yield(result.batch)
                            }
                            try await Task.sleep(nanoseconds: UInt64(intervalMs) * 1_000_000)
                        }
                        continuation.finish()
                    } catch is CancellationError {
                        continuation.finish()
                    } catch {
                        continuation.finish(throwing: error)
                    }
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    public func subscribeLog(level: DaemonLogLevel?) -> AsyncThrowingStream<DaemonLogBatch, Error> {
        let queryLevel = Self.clashLogQueryValue(for: level)
        return AsyncThrowingStream { continuation in
            let task = Task { [weak self] in
                guard let self else {
                    continuation.finish()
                    return
                }
                let logDecoder = JSONDecoder()
                do {
                    try await self.streamWebSocketJSON(
                        pathSegments: ["logs"],
                        queryItems: [URLQueryItem(name: "level", value: queryLevel)]
                    ) { data in
                        if let dto = try? logDecoder.decode(ClashLogDTO.self, from: data) {
                            let msg = Self.mapClashLog(dto)
                            continuation.yield(DaemonLogBatch(messages: [msg], reset: false))
                        }
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    public func subscribeOutbounds() -> AsyncThrowingStream<[OutboundGroupItem], Error> {
        AsyncThrowingStream { $0.finish() }
    }

    public func subscribeTailscaleStatus() -> AsyncThrowingStream<[TailscaleEndpointStatus], Error> {
        AsyncThrowingStream { $0.finish() }
    }

    public func startTailscalePing(endpointTag: String, peerIP: String) -> AsyncThrowingStream<TailscalePingResponse, Error> {
        AsyncThrowingStream { $0.finish() }
    }

    public func startNetworkQualityTest(_ request: NetworkQualityTestRequest) -> AsyncThrowingStream<NetworkQualityTestProgress, Error> {
        AsyncThrowingStream { $0.finish() }
    }

    public func startSTUNTest(_ request: STUNTestRequest) -> AsyncThrowingStream<STUNTestProgress, Error> {
        AsyncThrowingStream { $0.finish() }
    }

    // MARK: - Internal Stream Helpers

    private func runMemoryLoop() async {
        let memoryDecoder = JSONDecoder()
        do {
            try await streamWebSocketJSON(pathSegments: ["memory"], queryItems: []) { data in
                if let dto = try? memoryDecoder.decode(ClashMemoryDTO.self, from: data) {
                    self.statusAccumulator.withLock { $0.memory = dto.inuse }
                }
            }
        } catch {
            // /memory is optional on some Clash implementations; ignore silently.
        }
    }

    private func runConnectionsSummaryLoop() async {
        let summaryDecoder = JSONDecoder()
        while !Task.isCancelled {
            let nowNs = DispatchTime.now().uptimeNanoseconds
            let lastWSTick = statusAccumulator.withLock { $0.lastWSConnectionsTickNs }
            let wsRecentlyActive = lastWSTick > 0 && nowNs >= lastWSTick && (nowNs - lastWSTick) < 2_500_000_000
            if !wsRecentlyActive {
                if let (data, _) = try? await performHTTP(method: "GET", pathSegments: ["connections"], timeout: 8),
                   let summary = try? summaryDecoder.decode(ClashConnectionsSummaryDTO.self, from: data) {
                    statusAccumulator.withLock { acc in
                        acc.uploadTotal = summary.uploadTotal ?? acc.uploadTotal
                        acc.downloadTotal = summary.downloadTotal ?? acc.downloadTotal
                        acc.activeConnections = Int32(summary.connections?.count ?? 0)
                    }
                }
            }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
    }

    private func fetchGroupsSnapshot(decoder: JSONDecoder = JSONDecoder()) async throws -> (groups: [OutboundGroup], groupMembers: [String: [String]]) {
        let (data, _) = try await performHTTP(method: "GET", pathSegments: ["proxies"], timeout: 10)
        let dto = try decoder.decode(ClashProxiesResponseDTO.self, from: data)
        let mapped = Self.mapProxiesToGroups(dto.proxies)
        lastKnownGroups.withLock { $0 = mapped.groupMembers }
        return mapped
    }

    private func testMembersConcurrently(
        members: [String],
        queryItems: [URLQueryItem],
        maxConcurrency: Int
    ) async {
        var iterator = members.makeIterator()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<min(maxConcurrency, members.count) {
                if let next = iterator.next() {
                    group.addTask { [weak self] in
                        _ = try? await self?.performHTTP(
                            method: "GET",
                            pathSegments: ["proxies", next, "delay"],
                            queryItems: queryItems,
                            timeout: 10,
                            acceptTimeoutStatus: true
                        )
                    }
                }
            }
            while await group.next() != nil {
                if let next = iterator.next() {
                    group.addTask { [weak self] in
                        _ = try? await self?.performHTTP(
                            method: "GET",
                            pathSegments: ["proxies", next, "delay"],
                            queryItems: queryItems,
                            timeout: 10,
                            acceptTimeoutStatus: true
                        )
                    }
                }
            }
        }
    }

    private func broadcastMode(_ mode: String) {
        let conts = modeContinuations.withLock { Array($0.values) }
        for cont in conts {
            cont.yield(mode)
        }
    }

    private func triggerGroupsRefresh() {
        let conts = groupsRefreshContinuations.withLock { Array($0.values) }
        for cont in conts {
            cont.yield(())
        }
    }

    // MARK: - HTTP & WebSocket Transport

    private func buildURL(
        pathSegments: [String],
        queryItems: [URLQueryItem] = [],
        forWebSocket: Bool = false
    ) throws -> URL {
        guard let baseURL, var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw GRPCWebError.invalidURL(server.url)
        }

        if forWebSocket {
            switch components.scheme?.lowercased() {
            case "http":
                components.scheme = "ws"
            case "https":
                components.scheme = "wss"
            case "ws", "wss":
                break
            default:
                throw GRPCWebError.invalidURL(server.url)
            }
        }

        let basePath = components.percentEncodedPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let encodedSegments = pathSegments.map { segment in
            segment.addingPercentEncoding(withAllowedCharacters: Self.pathSegmentAllowed) ?? segment
        }
        let allSegments = (basePath.isEmpty ? [] : [basePath]) + encodedSegments
        components.percentEncodedPath = "/" + allSegments.joined(separator: "/")

        var finalQuery = queryItems
        if forWebSocket && !server.secret.isEmpty {
            finalQuery.append(URLQueryItem(name: "token", value: server.secret))
        }
        components.queryItems = finalQuery.isEmpty ? nil : finalQuery

        guard let finalURL = components.url else {
            throw GRPCWebError.invalidURL(server.url)
        }
        if forWebSocket {
            let scheme = finalURL.scheme?.lowercased()
            guard scheme == "ws" || scheme == "wss" else {
                throw GRPCWebError.invalidURL(server.url)
            }
        }
        return finalURL
    }

    private func performHTTP(
        method: String,
        pathSegments: [String],
        queryItems: [URLQueryItem] = [],
        body: Data? = nil,
        timeout: TimeInterval = 10,
        acceptJSON: Bool = false,
        acceptTimeoutStatus: Bool = false
    ) async throws -> (Data, HTTPURLResponse) {
        let url = try buildURL(pathSegments: pathSegments, queryItems: queryItems, forWebSocket: false)
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        if acceptJSON {
            request.setValue("application/json", forHTTPHeaderField: "Accept")
        }
        if let authHeader {
            request.setValue(authHeader, forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let nsError as NSError {
            throw GRPCWebError.network(Self.friendlyNetworkError(nsError))
        }

        guard let http = response as? HTTPURLResponse else {
            throw GRPCWebError.unexpectedEndOfStream
        }

        if (200..<300).contains(http.statusCode) {
            return (data, http)
        }

        // Clash API returns HTTP 503/504 when a single proxy node times out during /delay tests.
        if acceptTimeoutStatus && (http.statusCode == 503 || http.statusCode == 504) {
            return (data, http)
        }

        let detail = Self.extractClashErrorMessage(from: data)
        throw GRPCWebError.httpStatus(http.statusCode, detail)
    }

    private func streamWebSocketJSON(
        pathSegments: [String],
        queryItems: [URLQueryItem],
        onMessage: @escaping (Data) -> Void
    ) async throws {
        let url = try buildURL(pathSegments: pathSegments, queryItems: queryItems, forWebSocket: true)
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 30)
        if let authHeader {
            request.setValue(authHeader, forHTTPHeaderField: "Authorization")
        }

        let wsTask = session.webSocketTask(with: request)
        let id = UUID()
        activeWebSockets.withLock { $0[id] = wsTask }
        defer {
            _ = activeWebSockets.withLock { $0.removeValue(forKey: id) }
            wsTask.cancel(with: .goingAway, reason: nil)
        }

        wsTask.resume()

        try await withTaskCancellationHandler {
            while !Task.isCancelled {
                let message: URLSessionWebSocketTask.Message
                do {
                    message = try await wsTask.receive()
                } catch is CancellationError {
                    throw CancellationError()
                } catch let nsError as NSError {
                    if let http = wsTask.response as? HTTPURLResponse,
                       http.statusCode == 401 || http.statusCode == 403 || http.statusCode == 404 {
                        throw GRPCWebError.httpStatus(http.statusCode, "")
                    }
                    throw GRPCWebError.network(Self.friendlyNetworkError(nsError))
                }

                switch message {
                case .string(let text):
                    if let data = text.data(using: .utf8), !data.isEmpty {
                        onMessage(data)
                    }
                case .data(let data):
                    if !data.isEmpty {
                        onMessage(data)
                    }
                @unknown default:
                    break
                }
            }
        } onCancel: {
            wsTask.cancel(with: .goingAway, reason: nil)
        }
    }

    // MARK: - Data Mapping & Formatting Helpers

    static func normalizeVersionString(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.lowercased().hasPrefix("sing-box ") {
            let dropped = String(value.dropFirst("sing-box ".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !dropped.isEmpty {
                value = dropped
            }
        }
        if (value.hasPrefix("v") || value.hasPrefix("V")),
           let second = value.dropFirst().first,
           second.isNumber {
            value = String(value.dropFirst())
        }
        return value
    }

    private static func mapClashModeStatus(_ dto: ClashConfigsDTO) -> ClashModeStatusMessage {
        let rawMode = (dto.mode ?? "rule").trimmingCharacters(in: .whitespacesAndNewlines)
        var modes = (dto.modeList ?? dto.modes ?? []).filter { !$0.isEmpty }
        if modes.isEmpty {
            let capitalized = rawMode.first?.isUppercase == true
            modes = capitalized ? ["Rule", "Global", "Direct"] : ["rule", "global", "direct"]
        }
        let matchedMode = modes.first(where: { $0.caseInsensitiveCompare(rawMode) == .orderedSame }) ?? rawMode
        if !matchedMode.isEmpty && !modes.contains(matchedMode) {
            modes.insert(matchedMode, at: 0)
        }
        return ClashModeStatusMessage(modeList: modes, currentMode: matchedMode)
    }

    static func mapProxiesToGroups(
        _ proxies: [String: ClashProxyDTO]
    ) -> (groups: [OutboundGroup], groupMembers: [String: [String]]) {
        var groupEntries: [String: ClashProxyDTO] = [:]
        for (key, value) in proxies {
            if let all = value.all, !all.isEmpty {
                let tag = value.name.isEmpty ? key : value.name
                groupEntries[tag] = value
            }
        }

        // Order groups deterministically: follow GLOBAL.all ordering hint first, then alphabetical, placing GLOBAL last.
        var orderedTags: [String] = []
        var seen: Set<String> = []
        if let globalOrder = groupEntries["GLOBAL"]?.all {
            for candidate in globalOrder {
                if candidate != "GLOBAL", groupEntries[candidate] != nil, seen.insert(candidate).inserted {
                    orderedTags.append(candidate)
                }
            }
        }
        for tag in groupEntries.keys.sorted() where tag != "GLOBAL" {
            if seen.insert(tag).inserted {
                orderedTags.append(tag)
            }
        }
        if groupEntries["GLOBAL"] != nil && seen.insert("GLOBAL").inserted {
            orderedTags.append("GLOBAL")
        }

        var groups: [OutboundGroup] = []
        groups.reserveCapacity(orderedTags.count)
        var memberMap: [String: [String]] = [:]
        memberMap.reserveCapacity(orderedTags.count)

        for tag in orderedTags {
            guard let entry = groupEntries[tag], let all = entry.all else { continue }
            memberMap[tag] = all
            let selectable = entry.type.caseInsensitiveCompare("selector") == .orderedSame
                || entry.type.caseInsensitiveCompare("select") == .orderedSame

            var items: [OutboundGroupItem] = []
            items.reserveCapacity(all.count)
            for memberTag in all {
                let member = proxies[memberTag]
                let lastHistory = member?.lastHistory
                let delay = Int32(clamping: max(0, lastHistory?.delay ?? 0))
                let testTime = lastHistory.flatMap { parseISO8601Seconds($0.time) } ?? 0
                items.append(
                    OutboundGroupItem(
                        tag: memberTag,
                        type: member?.type ?? "",
                        urlTestTime: testTime,
                        urlTestDelay: delay
                    )
                )
            }

            groups.append(
                OutboundGroup(
                    tag: tag,
                    type: entry.type,
                    selectable: selectable,
                    selected: entry.now ?? "",
                    isExpand: false,
                    items: items
                )
            )
        }

        return (groups, memberMap)
    }

    private static func parseClashLogLevel(_ raw: String) -> DaemonLogLevel {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "panic": return .panic
        case "fatal": return .fatal
        case "error": return .error
        case "warning", "warn": return .warn
        case "info": return .info
        case "debug": return .debug
        case "trace": return .trace
        default: return .info
        }
    }

    private static func clashLogQueryValue(for level: DaemonLogLevel?) -> String {
        guard let level else { return "info" }
        switch level {
        case .panic, .fatal, .error: return "error"
        case .warn: return "warning"
        case .info: return "info"
        case .debug, .trace: return "debug"
        }
    }

    private static func mapClashLog(_ dto: ClashLogDTO) -> DaemonLogMessage {
        let level = parseClashLogLevel(dto.type)
        let payload = dto.payload
        if payload.contains("\u{1B}[") {
            return DaemonLogMessage(level: level, message: payload)
        }
        let ansiColor: String
        switch level {
        case .panic, .fatal, .error: ansiColor = "\u{1B}[31m"
        case .warn: ansiColor = "\u{1B}[33m"
        case .info: ansiColor = "\u{1B}[32m"
        case .debug, .trace: ansiColor = "\u{1B}[36m"
        }
        let formatted = "\(ansiColor)\(level.title.uppercased())\u{1B}[0m \(payload)"
        return DaemonLogMessage(level: level, message: formatted)
    }

    private static func isFallbackableDelayStatus(_ error: GRPCWebError) -> Bool {
        if case .httpStatus(let code, _) = error {
            return code == 400 || code == 404 || code == 405 || code == 501
        }
        return false
    }

    private static func extractClashErrorMessage(from data: Data) -> String {
        if let obj = try? JSONDecoder().decode([String: String].self, from: data),
           let message = obj["message"], !message.isEmpty {
            return message
        }
        let raw = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return String(raw.prefix(160))
    }

    private static func friendlyNetworkError(_ error: NSError) -> String {
        guard error.domain == NSURLErrorDomain else {
            return error.localizedDescription
        }
        switch error.code {
        case NSURLErrorTimedOut:
            return L("连接超时", "Connection timed out")
        case NSURLErrorCannotConnectToHost:
            return L("无法连接到服务器", "Cannot connect to server")
        case NSURLErrorCannotFindHost:
            return L("无法解析服务器域名", "Cannot resolve server hostname")
        case NSURLErrorNetworkConnectionLost:
            return L("网络连接已断开", "Network connection lost")
        case NSURLErrorNotConnectedToInternet:
            return L("当前无网络连接", "No internet connection")
        case NSURLErrorServerCertificateUntrusted,
             NSURLErrorServerCertificateHasBadDate,
             NSURLErrorServerCertificateHasUnknownRoot,
             NSURLErrorServerCertificateNotYetValid,
             NSURLErrorSecureConnectionFailed:
            return L(
                "TLS 证书验证失败（如使用自签证书，请在实例配置中开启“允许自签 TLS 证书”）",
                "TLS certificate verification failed (enable \"Allow self-signed TLS certificates\" in server settings if needed)"
            )
        default:
            return error.localizedDescription
        }
    }

    // MARK: - ISO8601 Timestamp Parsing (Zero-Alloc Pure-Integer Fast Path + Foundation Fallback)

    private enum FastISOParseResult {
        case epochMs(Int64)
        case preEpoch
        case invalid
    }

    private static let isoLock = OSAllocatedUnfairLock<Void>(initialState: ())
    nonisolated(unsafe) private static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    nonisolated(unsafe) private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func parseISO8601Milliseconds(_ raw: String?) -> Int64 {
        guard let raw, !raw.isEmpty else { return 0 }
        switch parseISO8601Fast(raw) {
        case .epochMs(let ms):
            return ms
        case .preEpoch:
            return 0
        case .invalid:
            guard let seconds = parseISO8601FoundationFallback(raw), seconds >= 0 else { return 0 }
            return Int64((seconds * 1000.0).rounded())
        }
    }

    static func parseISO8601Seconds(_ raw: String?) -> Int64? {
        guard let raw, !raw.isEmpty else { return nil }
        switch parseISO8601Fast(raw) {
        case .epochMs(let ms):
            return (ms + 500) / 1000
        case .preEpoch:
            return nil
        case .invalid:
            guard let seconds = parseISO8601FoundationFallback(raw), seconds >= 0 else { return nil }
            return Int64(seconds.rounded())
        }
    }

    private static func parseISO8601Fast(_ raw: String) -> FastISOParseResult {
        let utf8 = raw.utf8
        var idx = utf8.startIndex
        let end = utf8.endIndex

        @inline(__always)
        func nextByte() -> UInt8? {
            guard idx < end else { return nil }
            let b = utf8[idx]
            idx = utf8.index(after: idx)
            return b
        }

        @inline(__always)
        func readDigits(_ count: Int) -> Int? {
            var value = 0
            for _ in 0..<count {
                guard let b = nextByte(), b >= 0x30, b <= 0x39 else { return nil }
                value = value * 10 + Int(b - 0x30)
            }
            return value
        }

        guard let year = readDigits(4),
              nextByte() == 0x2D, // '-'
              let month = readDigits(2), month >= 1, month <= 12,
              nextByte() == 0x2D, // '-'
              let day = readDigits(2), day >= 1, day <= daysInMonth(year: year, month: month),
              let sep = nextByte(), sep == 0x54 || sep == 0x74 || sep == 0x20, // 'T', 't', ' '
              let hour = readDigits(2), hour <= 23,
              nextByte() == 0x3A, // ':'
              let minute = readDigits(2), minute <= 59,
              nextByte() == 0x3A, // ':'
              let second = readDigits(2), second <= 60 else {
            return .invalid
        }

        // Optional fractional seconds (.1 to .123456789): keep up to 3 ms digits, skip any remaining digits.
        var millis = 0
        if idx < end && utf8[idx] == 0x2E { // '.'
            idx = utf8.index(after: idx)
            var fracCount = 0
            while idx < end {
                let b = utf8[idx]
                guard b >= 0x30, b <= 0x39 else { break }
                let digit = Int(b - 0x30)
                if fracCount == 0 {
                    millis += digit * 100
                } else if fracCount == 1 {
                    millis += digit * 10
                } else if fracCount == 2 {
                    millis += digit
                }
                fracCount += 1
                idx = utf8.index(after: idx)
            }
            guard fracCount > 0 else { return .invalid }
        }

        // Timezone: 'Z'/'z' or ±HH:MM (or ±HHMM)
        guard let tzByte = nextByte() else { return .invalid }
        let tzOffsetSeconds: Int
        if tzByte == 0x5A || tzByte == 0x7A { // 'Z' or 'z'
            guard idx == end else { return .invalid }
            tzOffsetSeconds = 0
        } else if tzByte == 0x2B || tzByte == 0x2D { // '+' or '-'
            let sign = (tzByte == 0x2B) ? 1 : -1
            guard let tzHour = readDigits(2), tzHour <= 23 else { return .invalid }
            if idx < end && utf8[idx] == 0x3A { // optional ':'
                idx = utf8.index(after: idx)
            }
            guard let tzMin = readDigits(2), tzMin <= 59, idx == end else { return .invalid }
            tzOffsetSeconds = sign * (tzHour * 3600 + tzMin * 60)
        } else {
            return .invalid
        }

        // Go zero time ("0001-01-01T00:00:00Z") or pre-epoch dates clamp cleanly to 0 / nil.
        if year < 1970 {
            return .preEpoch
        }

        let days = daysFromCivil(year: year, month: month, day: day)
        let epochSeconds = days * 86_400 + Int64(hour * 3600 + minute * 60 + second - tzOffsetSeconds)
        let epochMs = epochSeconds * 1000 + Int64(millis)
        if epochMs < 0 {
            return .preEpoch
        }
        return .epochMs(epochMs)
    }

    @inline(__always)
    private static func daysFromCivil(year yIn: Int, month m: Int, day d: Int) -> Int64 {
        let y = Int64(m <= 2 ? yIn - 1 : yIn)
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = Int64(m) + (m > 2 ? -3 : 9)
        let doy = (153 * mp + 2) / 5 + Int64(d) - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    @inline(__always)
    private static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 1, 3, 5, 7, 8, 10, 12: return 31
        case 4, 6, 9, 11: return 30
        case 2:
            let isLeap = (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
            return isLeap ? 29 : 28
        default: return 31
        }
    }

    private static func parseISO8601FoundationFallback(_ raw: String) -> TimeInterval? {
        let normalized = normalizeFractionalSeconds(raw)
        return isoLock.withLock { _ in
            if let date = isoFractional.date(from: normalized) {
                return date.timeIntervalSince1970
            }
            if let date = isoPlain.date(from: normalized) {
                return date.timeIntervalSince1970
            }
            return nil
        }
    }

    private static func normalizeFractionalSeconds(_ raw: String) -> String {
        guard let dotIdx = raw.firstIndex(of: ".") else { return raw }
        var endFrac = raw.index(after: dotIdx)
        while endFrac < raw.endIndex && raw[endFrac].isNumber {
            endFrac = raw.index(after: endFrac)
        }
        let fracCount = raw.distance(from: raw.index(after: dotIdx), to: endFrac)
        guard fracCount > 3 else { return raw }
        let keepEnd = raw.index(dotIdx, offsetBy: 4)
        return String(raw[..<keepEnd]) + String(raw[endFrac...])
    }
}

// MARK: - TLS Trust Delegate

private final class ClashSessionDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    private let allowInsecureTLS: Bool

    init(allowInsecureTLS: Bool) {
        self.allowInsecureTLS = allowInsecureTLS
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if allowInsecureTLS,
           challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }
}

// MARK: - Snapshot Diff Engine for Clash /connections

private struct ClashStatusAccumulator: Sendable {
    var memory: UInt64 = 0
    var uploadTotal: Int64 = 0
    var downloadTotal: Int64 = 0
    var activeConnections: Int32 = 0
    var lastWSConnectionsTickNs: UInt64 = 0
}

final class KnownConnectionIDsBox: @unchecked Sendable {
    var ids: Set<String>
    init(ids: Set<String>) {
        self.ids = ids
    }
}

struct ClashConnectionDiffState: Sendable {
    private struct TrackedTotal: Sendable {
        var up: Int64
        var down: Int64
        var wasMoving: Bool
    }

    private var hasInitialized = false
    private var previousTotals: [String: TrackedTotal] = [:]
    private(set) var knownIDs: Set<String> = []

    /// Decodes a Clash `/connections` JSON payload using the known-ID fast path (skipping static metadata
    /// for already-tracked connections) and applies snapshot diffing with idle-update suppression.
    mutating func decodeAndApply(
        jsonData: Data,
        decoder: JSONDecoder,
        nowMs: Int64? = nil
    ) throws -> (batch: ConnectionEventsMessage, uploadTotal: Int64?, downloadTotal: Int64?, activeCount: Int) {
        if !knownIDs.isEmpty {
            let box = KnownConnectionIDsBox(ids: knownIDs)
            decoder.userInfo[ClashConnectionDTO.knownIdsUserInfoKey] = box
            let payload: ClashConnectionsPayloadDTO
            do {
                payload = try decoder.decode(ClashConnectionsPayloadDTO.self, from: jsonData)
            } catch {
                box.ids = []
                decoder.userInfo.removeValue(forKey: ClashConnectionDTO.knownIdsUserInfoKey)
                throw error
            }
            // Release CoW reference before mutating `knownIDs` in `apply(snapshot:)`.
            box.ids = []
            decoder.userInfo.removeValue(forKey: ClashConnectionDTO.knownIdsUserInfoKey)
            let batch = apply(snapshot: payload, nowMs: nowMs)
            return (batch, payload.uploadTotal, payload.downloadTotal, payload.connections?.count ?? 0)
        } else {
            let payload = try decoder.decode(ClashConnectionsPayloadDTO.self, from: jsonData)
            let batch = apply(snapshot: payload, nowMs: nowMs)
            return (batch, payload.uploadTotal, payload.downloadTotal, payload.connections?.count ?? 0)
        }
    }

    mutating func apply(snapshot: ClashConnectionsPayloadDTO, nowMs: Int64? = nil) -> ConnectionEventsMessage {
        let items = snapshot.connections ?? []
        let currentNowMs = nowMs ?? Int64(Date().timeIntervalSince1970 * 1000)

        if !hasInitialized {
            hasInitialized = true
            previousTotals.removeAll(keepingCapacity: true)
            knownIDs.removeAll(keepingCapacity: true)
            previousTotals.reserveCapacity(items.count)
            knownIDs.reserveCapacity(items.count)

            var events: [DaemonConnectionEvent] = []
            events.reserveCapacity(items.count)
            for item in items {
                previousTotals[item.id] = TrackedTotal(up: item.upload, down: item.download, wasMoving: false)
                knownIDs.insert(item.id)
                events.append(
                    DaemonConnectionEvent(
                        type: .new,
                        id: item.id,
                        connection: item.toDaemonConnection()
                    )
                )
            }
            return ConnectionEventsMessage(events: events, reset: true)
        }

        var events: [DaemonConnectionEvent] = []
        var seenIds: Set<String> = []
        seenIds.reserveCapacity(items.count)

        for item in items {
            seenIds.insert(item.id)
            if let prev = previousTotals[item.id] {
                let upDelta = max(0, item.upload - prev.up)
                let downDelta = max(0, item.download - prev.down)
                let isMoving = (upDelta > 0 || downDelta > 0)
                if isMoving || prev.wasMoving {
                    previousTotals[item.id] = TrackedTotal(up: item.upload, down: item.download, wasMoving: isMoving)
                    events.append(
                        DaemonConnectionEvent(
                            type: .update,
                            id: item.id,
                            uplinkDelta: upDelta,
                            downlinkDelta: downDelta
                        )
                    )
                } else if item.upload != prev.up || item.download != prev.down {
                    previousTotals[item.id] = TrackedTotal(up: item.upload, down: item.download, wasMoving: false)
                }
            } else {
                previousTotals[item.id] = TrackedTotal(up: item.upload, down: item.download, wasMoving: false)
                knownIDs.insert(item.id)
                events.append(
                    DaemonConnectionEvent(
                        type: .new,
                        id: item.id,
                        connection: item.toDaemonConnection()
                    )
                )
            }
        }

        // Since every seenId is in previousTotals, previousTotals.count > seenIds.count iff at least one connection closed.
        if previousTotals.count > seenIds.count {
            var closedIds: [String] = []
            closedIds.reserveCapacity(previousTotals.count - seenIds.count)
            for key in previousTotals.keys where !seenIds.contains(key) {
                closedIds.append(key)
            }
            for closedId in closedIds {
                previousTotals.removeValue(forKey: closedId)
                knownIDs.remove(closedId)
                events.append(
                    DaemonConnectionEvent(
                        type: .closed,
                        id: closedId,
                        closedAt: currentNowMs
                    )
                )
            }
        }

        return ConnectionEventsMessage(events: events, reset: false)
    }
}

// MARK: - Clash JSON DTOs

private struct ClashVersionDTO: Decodable {
    let version: String
}

private struct ClashTrafficDTO: Decodable {
    let up: Int64
    let down: Int64
}

private struct ClashMemoryDTO: Decodable {
    let inuse: UInt64
}

private struct ClashConfigsDTO: Decodable {
    let mode: String?
    let modeList: [String]?
    let modes: [String]?
    let logLevel: String?

    enum CodingKeys: String, CodingKey {
        case mode
        case modeList = "mode-list"
        case modes
        case logLevel = "log-level"
    }
}

struct ClashProxiesResponseDTO: Decodable {
    let proxies: [String: ClashProxyDTO]
}

struct ClashDelayHistoryDTO: Decodable {
    let time: String?
    let delay: Int
}

struct ClashProxyDTO: Decodable {
    let name: String
    let type: String
    let now: String?
    let all: [String]?
    let lastHistory: ClashDelayHistoryDTO?

    enum CodingKeys: String, CodingKey {
        case name, type, now, all, history
    }

    private struct EmptyHistoryEntry: Decodable {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.type = try c.decodeIfPresent(String.self, forKey: .type) ?? ""
        self.now = try c.decodeIfPresent(String.self, forKey: .now)
        self.all = try c.decodeIfPresent([String].self, forKey: .all)
        if c.contains(.history), !(try c.decodeNil(forKey: .history)) {
            var histContainer = try c.nestedUnkeyedContainer(forKey: .history)
            if let count = histContainer.count {
                if count == 0 {
                    self.lastHistory = nil
                } else {
                    if count > 1 {
                        for _ in 0..<(count - 1) {
                            _ = try histContainer.decode(EmptyHistoryEntry.self)
                        }
                    }
                    self.lastHistory = try histContainer.decode(ClashDelayHistoryDTO.self)
                }
            } else {
                var last: ClashDelayHistoryDTO?
                while !histContainer.isAtEnd {
                    last = try histContainer.decode(ClashDelayHistoryDTO.self)
                }
                self.lastHistory = last
            }
        } else {
            self.lastHistory = nil
        }
    }
}

private struct ClashConnectionsSummaryDTO: Decodable {
    let uploadTotal: Int64?
    let downloadTotal: Int64?
    let connections: [EmptyObject]?

    struct EmptyObject: Decodable {}
}

struct ClashConnectionsPayloadDTO: Decodable {
    let uploadTotal: Int64?
    let downloadTotal: Int64?
    let connections: [ClashConnectionDTO]?
}

struct ClashConnectionDTO: Decodable {
    static let knownIdsUserInfoKey = CodingUserInfoKey(rawValue: "com.rick.singbox-widget.knownConnectionIds")!

    let id: String
    let metadata: ClashConnectionMetadataDTO?
    let upload: Int64
    let download: Int64
    let start: String?
    let chains: [String]
    let rule: String
    let rulePayload: String

    enum CodingKeys: String, CodingKey {
        case id, metadata, upload, download, start, chains, rule, rulePayload
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        self.id = id
        self.upload = try c.decodeIfPresent(Int64.self, forKey: .upload) ?? 0
        self.download = try c.decodeIfPresent(Int64.self, forKey: .download) ?? 0

        // Fast path: already-tracked connections only need (id, upload, download) for delta diffing.
        if let box = decoder.userInfo[Self.knownIdsUserInfoKey] as? KnownConnectionIDsBox,
           box.ids.contains(id) {
            self.metadata = nil
            self.start = nil
            self.chains = []
            self.rule = ""
            self.rulePayload = ""
            return
        }

        self.metadata = try c.decodeIfPresent(ClashConnectionMetadataDTO.self, forKey: .metadata)
        self.start = try c.decodeIfPresent(String.self, forKey: .start)
        self.chains = try c.decodeIfPresent([String].self, forKey: .chains) ?? []
        self.rule = try c.decodeIfPresent(String.self, forKey: .rule) ?? ""
        self.rulePayload = try c.decodeIfPresent(String.self, forKey: .rulePayload) ?? ""
    }

    func toDaemonConnection() -> DaemonConnection {
        let metadata = self.metadata ?? ClashConnectionMetadataDTO()
        let sourceAddr = Self.formatHostPort(metadata.sourceIP, metadata.sourcePort)
        let destAddr = Self.formatHostPort(metadata.destinationIP, metadata.destinationPort)
        let ipVer: Int32
        if metadata.destinationIP.contains(":") || metadata.sourceIP.contains(":") {
            ipVer = 6
        } else if !metadata.destinationIP.isEmpty || !metadata.sourceIP.isEmpty {
            ipVer = 4
        } else {
            ipVer = 0
        }

        let formattedRule: String
        if rulePayload.isEmpty {
            formattedRule = rule
        } else if rule.isEmpty {
            formattedRule = rulePayload
        } else {
            formattedRule = "\(rule)=\(rulePayload)"
        }

        let processPath = metadata.processPath.isEmpty ? metadata.process : metadata.processPath
        let processInfo: ConnectionProcessInfo?
        if !processPath.isEmpty || metadata.uid > 0 {
            processInfo = ConnectionProcessInfo(
                processId: 0,
                userId: metadata.uid,
                userName: "",
                processPath: processPath,
                packageNames: []
            )
        } else {
            processInfo = nil
        }

        let inboundTag = metadata.inboundName.isEmpty ? metadata.type : metadata.inboundName
        return DaemonConnection(
            id: id,
            inbound: inboundTag,
            inboundType: metadata.type,
            ipVersion: ipVer,
            network: metadata.network,
            source: sourceAddr,
            destination: destAddr,
            domain: metadata.host,
            protocolName: "",
            user: metadata.inboundUser,
            fromOutbound: "",
            createdAt: ClashAPIClient.parseISO8601Milliseconds(start),
            closedAt: 0,
            uplink: 0,
            downlink: 0,
            uplinkTotal: upload,
            downlinkTotal: download,
            rule: formattedRule,
            outbound: chains.first ?? "",
            outboundType: "",
            chainList: chains,
            processInfo: processInfo
        )
    }

    private static func formatHostPort(_ ip: String, _ port: String) -> String {
        guard !ip.isEmpty else { return port }
        guard !port.isEmpty else { return ip }
        if ip.contains(":") && !ip.hasPrefix("[") {
            return "[\(ip)]:\(port)"
        }
        return "\(ip):\(port)"
    }
}

struct ClashConnectionMetadataDTO: Decodable {
    let network: String
    let type: String
    let sourceIP: String
    let destinationIP: String
    let sourcePort: String
    let destinationPort: String
    let host: String
    let process: String
    let processPath: String
    let inboundName: String
    let inboundUser: String
    let uid: Int32

    enum CodingKeys: String, CodingKey {
        case network, type, sourceIP, destinationIP, sourcePort, destinationPort
        case host, process, processPath, inboundName, inboundUser, uid
    }

    init() {
        self.network = ""
        self.type = ""
        self.sourceIP = ""
        self.destinationIP = ""
        self.sourcePort = ""
        self.destinationPort = ""
        self.host = ""
        self.process = ""
        self.processPath = ""
        self.inboundName = ""
        self.inboundUser = ""
        self.uid = 0
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.network = try c.decodeIfPresent(String.self, forKey: .network) ?? ""
        self.type = try c.decodeIfPresent(String.self, forKey: .type) ?? ""
        self.sourceIP = try c.decodeIfPresent(String.self, forKey: .sourceIP) ?? ""
        self.destinationIP = try c.decodeIfPresent(String.self, forKey: .destinationIP) ?? ""
        self.sourcePort = Self.decodeFlexibleString(c, forKey: .sourcePort)
        self.destinationPort = Self.decodeFlexibleString(c, forKey: .destinationPort)
        self.host = try c.decodeIfPresent(String.self, forKey: .host) ?? ""
        self.process = try c.decodeIfPresent(String.self, forKey: .process) ?? ""
        self.processPath = try c.decodeIfPresent(String.self, forKey: .processPath) ?? ""
        self.inboundName = try c.decodeIfPresent(String.self, forKey: .inboundName) ?? ""
        self.inboundUser = try c.decodeIfPresent(String.self, forKey: .inboundUser) ?? ""
        self.uid = try c.decodeIfPresent(Int32.self, forKey: .uid) ?? 0
    }

    private static func decodeFlexibleString(
        _ container: KeyedDecodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) -> String {
        if let str = try? container.decodeIfPresent(String.self, forKey: key) {
            return str
        }
        if let num = try? container.decodeIfPresent(Int.self, forKey: key) {
            return String(num)
        }
        return ""
    }
}

private struct ClashLogDTO: Decodable {
    let type: String
    let payload: String
}

private struct ClashRulesResponseDTO: Decodable {
    let rules: [ClashRuleDTO]?
}

private struct ClashRuleDTO: Decodable {
    let type: String?
    let payload: String?
    let proxy: String?
}
