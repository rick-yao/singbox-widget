import Foundation

public protocol BackendTransport: Sendable {
    var server: ServerConfig { get }
    var resolvedMode: ResolvedAPIMode { get }

    func invalidate()

    // MARK: - Unary Requests
    func getVersion(timeout: TimeInterval) async throws -> DaemonVersion
    func getClashModeStatus(timeout: TimeInterval) async throws -> ClashModeStatusMessage
    func setClashMode(_ mode: String) async throws
    func urlTest(outboundTag: String) async throws
    func selectOutbound(groupTag: String, outboundTag: String) async throws
    func closeConnection(id: String) async throws
    func closeAllConnections() async throws
    func getRules(timeout: TimeInterval) async throws -> [DaemonRoutingRule]
    func getDefaultLogLevel(timeout: TimeInterval) async throws -> DaemonLogLevel
    func clearLogs(timeout: TimeInterval) async throws
    func getDeprecatedWarnings(timeout: TimeInterval) async throws -> [DaemonDeprecatedWarning]
    func setTailscaleExitNode(endpointTag: String, stableID: String) async throws
    func tailscaleLogout(endpointTag: String) async throws

    // MARK: - Streams
    func subscribeServiceStatus() -> AsyncThrowingStream<ServiceStatusMessage, Error>
    func subscribeStatus(intervalNanoseconds: Int64, includeOverviewMetrics: Bool) -> AsyncThrowingStream<DaemonStatus, Error>
    func subscribeGroups() -> AsyncThrowingStream<[OutboundGroup], Error>
    func subscribeClashMode() -> AsyncThrowingStream<String, Error>
    func subscribeConnections(intervalNanoseconds: Int64) -> AsyncThrowingStream<ConnectionEventsMessage, Error>
    func subscribeLog(level: DaemonLogLevel?) -> AsyncThrowingStream<DaemonLogBatch, Error>
    func subscribeOutbounds() -> AsyncThrowingStream<[OutboundGroupItem], Error>
    func subscribeTailscaleStatus() -> AsyncThrowingStream<[TailscaleEndpointStatus], Error>
    func startTailscalePing(endpointTag: String, peerIP: String) -> AsyncThrowingStream<TailscalePingResponse, Error>
    func startNetworkQualityTest(_ request: NetworkQualityTestRequest) -> AsyncThrowingStream<NetworkQualityTestProgress, Error>
    func startSTUNTest(_ request: STUNTestRequest) -> AsyncThrowingStream<STUNTestProgress, Error>
}

public extension BackendTransport {
    func getVersion() async throws -> DaemonVersion {
        try await getVersion(timeout: 8)
    }

    func getClashModeStatus() async throws -> ClashModeStatusMessage {
        try await getClashModeStatus(timeout: 10)
    }

    func getDefaultLogLevel() async throws -> DaemonLogLevel {
        try await getDefaultLogLevel(timeout: 10)
    }

    func getRules() async throws -> [DaemonRoutingRule] {
        try await getRules(timeout: 10)
    }

    func clearLogs() async throws {
        try await clearLogs(timeout: 10)
    }

    func getDeprecatedWarnings() async throws -> [DaemonDeprecatedWarning] {
        try await getDeprecatedWarnings(timeout: 10)
    }

    func subscribeStatus() -> AsyncThrowingStream<DaemonStatus, Error> {
        subscribeStatus(
            intervalNanoseconds: DaemonClient.subscriptionIntervalNanoseconds,
            includeOverviewMetrics: true
        )
    }

    func subscribeStatus(intervalNanoseconds: Int64) -> AsyncThrowingStream<DaemonStatus, Error> {
        subscribeStatus(intervalNanoseconds: intervalNanoseconds, includeOverviewMetrics: true)
    }

    func subscribeStatus(includeOverviewMetrics: Bool) -> AsyncThrowingStream<DaemonStatus, Error> {
        subscribeStatus(
            intervalNanoseconds: DaemonClient.subscriptionIntervalNanoseconds,
            includeOverviewMetrics: includeOverviewMetrics
        )
    }

    func subscribeConnections() -> AsyncThrowingStream<ConnectionEventsMessage, Error> {
        subscribeConnections(intervalNanoseconds: DaemonClient.subscriptionIntervalNanoseconds)
    }
}

public struct ResolvedBackendConnection: Sendable {
    public let client: any BackendTransport
    public let version: DaemonVersion
    public let initialStatus: ServiceStatusMessage

    public init(
        client: any BackendTransport,
        version: DaemonVersion,
        initialStatus: ServiceStatusMessage
    ) {
        self.client = client
        self.version = version
        self.initialStatus = initialStatus
    }
}

public enum BackendDetector {
    /// Resolves and returns an active transport client for `server`.
    /// For `.auto`, uses `preferredMode` as a fast path when available, falling back to racing
    /// Clash API (`GET /version`) and sing-box gRPC-Web (`GetVersion` + `SubscribeServiceStatus`) concurrently.
    public static func resolveClient(
        for server: ServerConfig,
        language: String = "zh-CN",
        timeoutSeconds: Double = 8,
        preferredMode: ResolvedAPIMode? = nil
    ) async throws -> ResolvedBackendConnection {
        switch server.apiMode {
        case .singbox:
            let (version, status) = try await DaemonClient.testConnection(server: server, timeoutSeconds: timeoutSeconds)
            let client = DaemonClient(server: server, language: language)
            return ResolvedBackendConnection(client: client, version: version, initialStatus: status)

        case .clash:
            let version = try await ClashAPIClient.probeVersion(server: server, timeoutSeconds: timeoutSeconds)
            let client = ClashAPIClient(server: server)
            return ResolvedBackendConnection(
                client: client,
                version: version,
                initialStatus: ServiceStatusMessage(status: .started)
            )

        case .auto:
            if let preferredMode {
                do {
                    return try await probeSingleMode(
                        preferredMode,
                        server: server,
                        language: language,
                        timeoutSeconds: timeoutSeconds
                    )
                } catch {
                    if isAuthError(error) || isNetworkOrTimeoutError(error) {
                        throw error
                    }
                    // Backend may have switched protocol on the same URL; fall back to full race.
                }
            }
            return try await autoDetect(server: server, language: language, timeoutSeconds: timeoutSeconds)
        }
    }

    private static func probeSingleMode(
        _ mode: ResolvedAPIMode,
        server: ServerConfig,
        language: String,
        timeoutSeconds: Double
    ) async throws -> ResolvedBackendConnection {
        switch mode {
        case .singbox:
            let (version, status) = try await DaemonClient.testConnection(server: server, timeoutSeconds: timeoutSeconds)
            let client = DaemonClient(server: server, language: language)
            return ResolvedBackendConnection(client: client, version: version, initialStatus: status)
        case .clash:
            let version = try await ClashAPIClient.probeVersion(server: server, timeoutSeconds: timeoutSeconds)
            let client = ClashAPIClient(server: server)
            return ResolvedBackendConnection(
                client: client,
                version: version,
                initialStatus: ServiceStatusMessage(status: .started)
            )
        }
    }

    /// Probes connectivity and returns the resolved protocol mode, server version, and service status.
    public static func testConnection(
        server: ServerConfig,
        timeoutSeconds: Double = 8
    ) async throws -> (resolvedMode: ResolvedAPIMode, version: DaemonVersion, status: ServiceStatusMessage) {
        let resolved = try await resolveClient(for: server, timeoutSeconds: timeoutSeconds)
        resolved.client.invalidate()
        return (resolved.client.resolvedMode, resolved.version, resolved.initialStatus)
    }

    private enum ProbeOutcome: Sendable {
        case success(ResolvedAPIMode, DaemonVersion, ServiceStatusMessage)
        case failure(ResolvedAPIMode, Error)
    }

    private static func autoDetect(
        server: ServerConfig,
        language: String,
        timeoutSeconds: Double
    ) async throws -> ResolvedBackendConnection {
        let outcome = await withTaskGroup(of: ProbeOutcome.self, returning: ProbeOutcome.self) { group in
            group.addTask {
                do {
                    let (version, status) = try await DaemonClient.testConnection(
                        server: server,
                        timeoutSeconds: timeoutSeconds
                    )
                    return .success(.singbox, version, status)
                } catch {
                    return .failure(.singbox, error)
                }
            }

            group.addTask {
                do {
                    let version = try await ClashAPIClient.probeVersion(
                        server: server,
                        timeoutSeconds: timeoutSeconds
                    )
                    return .success(.clash, version, ServiceStatusMessage(status: .started))
                } catch {
                    return .failure(.clash, error)
                }
            }

            var failures: [(ResolvedAPIMode, Error)] = []
            while let result = await group.next() {
                switch result {
                case .success:
                    group.cancelAll()
                    return result
                case .failure(let mode, let error):
                    failures.append((mode, error))
                }
            }

            // Both probes failed: prioritize an explicit auth error (401/403/unauthenticated),
            // then TLS/network errors over 404/decode non-matches.
            if let authFailure = failures.first(where: { isAuthError($0.1) }) {
                return .failure(authFailure.0, authFailure.1)
            }
            if let networkFailure = failures.first(where: { isNetworkOrTimeoutError($0.1) }) {
                return .failure(networkFailure.0, networkFailure.1)
            }
            if let first = failures.first {
                return .failure(first.0, first.1)
            }
            return .failure(.singbox, GRPCWebError.unexpectedEndOfStream)
        }

        switch outcome {
        case .success(let mode, let version, let status):
            let client: any BackendTransport = (mode == .clash)
                ? ClashAPIClient(server: server)
                : DaemonClient(server: server, language: language)
            return ResolvedBackendConnection(client: client, version: version, initialStatus: status)
        case .failure(_, let error):
            throw error
        }
    }

    private static func isAuthError(_ error: Error) -> Bool {
        guard let grpc = error as? GRPCWebError else { return false }
        switch grpc {
        case .httpStatus(401, _), .httpStatus(403, _):
            return true
        case .grpc(let code, _):
            return code == .unauthenticated || code == .permissionDenied
        default:
            return false
        }
    }

    private static func isNetworkOrTimeoutError(_ error: Error) -> Bool {
        guard let grpc = error as? GRPCWebError else { return true }
        switch grpc {
        case .network, .invalidURL:
            return true
        case .grpc(let code, _):
            return code == .deadlineExceeded || code == .unavailable
        default:
            return false
        }
    }
}
