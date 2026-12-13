import Foundation

public final class DaemonClient: Sendable {
    public static let serviceName = "daemon.StartedService"
    public static let subscriptionIntervalNanoseconds: Int64 = 1_000_000_000

    public let server: ServerConfig
    private let transport: GRPCWebClient

    public init(server: ServerConfig, language: String = "zh-CN") {
        self.server = server
        self.transport = GRPCWebClient(server: server, language: language)
    }

    public func invalidate() {
        transport.invalidate()
    }

    // MARK: - Unary RPCs

    public func getVersion(timeout: TimeInterval = 8) async throws -> DaemonVersion {
        let data = try await transport.unary(
            service: Self.serviceName,
            method: "GetVersion",
            requestPayload: StartedServiceCodec.encodeEmpty(),
            timeout: timeout
        )
        return try StartedServiceCodec.decodeVersion(data)
    }

    public func getClashModeStatus(timeout: TimeInterval = 10) async throws -> ClashModeStatusMessage {
        let data = try await transport.unary(
            service: Self.serviceName,
            method: "GetClashModeStatus",
            requestPayload: StartedServiceCodec.encodeEmpty(),
            timeout: timeout
        )
        return try StartedServiceCodec.decodeClashModeStatus(data)
    }

    public func setClashMode(_ mode: String) async throws {
        _ = try await transport.unary(
            service: Self.serviceName,
            method: "SetClashMode",
            requestPayload: StartedServiceCodec.encodeClashMode(mode: mode),
            timeout: 10
        )
    }

    public func urlTest(outboundTag: String) async throws {
        _ = try await transport.unary(
            service: Self.serviceName,
            method: "URLTest",
            requestPayload: StartedServiceCodec.encodeURLTestRequest(outboundTag: outboundTag),
            timeout: 30
        )
    }

    public func selectOutbound(groupTag: String, outboundTag: String) async throws {
        _ = try await transport.unary(
            service: Self.serviceName,
            method: "SelectOutbound",
            requestPayload: StartedServiceCodec.encodeSelectOutboundRequest(
                groupTag: groupTag,
                outboundTag: outboundTag
            ),
            timeout: 10
        )
    }

    public func setGroupExpand(groupTag: String, isExpand: Bool) async throws {
        _ = try await transport.unary(
            service: Self.serviceName,
            method: "SetGroupExpand",
            requestPayload: StartedServiceCodec.encodeSetGroupExpandRequest(
                groupTag: groupTag,
                isExpand: isExpand
            ),
            timeout: 10
        )
    }

    public func closeConnection(id: String) async throws {
        _ = try await transport.unary(
            service: Self.serviceName,
            method: "CloseConnection",
            requestPayload: StartedServiceCodec.encodeCloseConnectionRequest(id: id),
            timeout: 10
        )
    }

    public func closeAllConnections() async throws {
        _ = try await transport.unary(
            service: Self.serviceName,
            method: "CloseAllConnections",
            requestPayload: StartedServiceCodec.encodeEmpty(),
            timeout: 10
        )
    }

    public func getStartedAt() async throws -> Int64 {
        let data = try await transport.unary(
            service: Self.serviceName,
            method: "GetStartedAt",
            requestPayload: StartedServiceCodec.encodeEmpty(),
            timeout: 10
        )
        return try StartedServiceCodec.decodeStartedAt(data)
    }

    public func setTailscaleExitNode(endpointTag: String, stableID: String) async throws {
        _ = try await transport.unary(
            service: Self.serviceName,
            method: "SetTailscaleExitNode",
            requestPayload: StartedServiceCodec.encodeSetTailscaleExitNodeRequest(
                endpointTag: endpointTag,
                stableID: stableID
            ),
            timeout: 15
        )
    }

    public func tailscaleLogout(endpointTag: String) async throws {
        _ = try await transport.unary(
            service: Self.serviceName,
            method: "TailscaleLogout",
            requestPayload: StartedServiceCodec.encodeTailscaleLogoutRequest(endpointTag: endpointTag),
            timeout: 15
        )
    }

    public func getDefaultLogLevel(timeout: TimeInterval = 10) async throws -> DaemonLogLevel {
        let data = try await transport.unary(
            service: Self.serviceName,
            method: "GetDefaultLogLevel",
            requestPayload: StartedServiceCodec.encodeEmpty(),
            timeout: timeout
        )
        return try StartedServiceCodec.decodeDefaultLogLevel(data)
    }

    public func clearLogs(timeout: TimeInterval = 10) async throws {
        _ = try await transport.unary(
            service: Self.serviceName,
            method: "ClearLogs",
            requestPayload: StartedServiceCodec.encodeEmpty(),
            timeout: timeout
        )
    }

    public func getDeprecatedWarnings(timeout: TimeInterval = 10) async throws -> [DaemonDeprecatedWarning] {
        let data = try await transport.unary(
            service: Self.serviceName,
            method: "GetDeprecatedWarnings",
            requestPayload: StartedServiceCodec.encodeEmpty(),
            timeout: timeout
        )
        return try StartedServiceCodec.decodeDeprecatedWarnings(data)
    }

    // MARK: - Server Streaming RPCs

    public func subscribeServiceStatus() -> AsyncThrowingStream<ServiceStatusMessage, Error> {
        mapStream(
            transport.serverStream(
                service: Self.serviceName,
                method: "SubscribeServiceStatus",
                requestPayload: StartedServiceCodec.encodeEmpty()
            ),
            decode: StartedServiceCodec.decodeServiceStatus
        )
    }

    public func subscribeStatus(
        intervalNanoseconds: Int64 = subscriptionIntervalNanoseconds
    ) -> AsyncThrowingStream<DaemonStatus, Error> {
        mapStream(
            transport.serverStream(
                service: Self.serviceName,
                method: "SubscribeStatus",
                requestPayload: StartedServiceCodec.encodeSubscribeStatusRequest(
                    intervalNanoseconds: intervalNanoseconds
                )
            ),
            decode: StartedServiceCodec.decodeStatus
        )
    }

    public func subscribeGroups() -> AsyncThrowingStream<[OutboundGroup], Error> {
        mapStream(
            transport.serverStream(
                service: Self.serviceName,
                method: "SubscribeGroups",
                requestPayload: StartedServiceCodec.encodeEmpty()
            ),
            decode: StartedServiceCodec.decodeGroups
        )
    }

    public func subscribeClashMode() -> AsyncThrowingStream<String, Error> {
        mapStream(
            transport.serverStream(
                service: Self.serviceName,
                method: "SubscribeClashMode",
                requestPayload: StartedServiceCodec.encodeEmpty()
            ),
            decode: StartedServiceCodec.decodeClashMode
        )
    }

    public func subscribeConnections(
        intervalNanoseconds: Int64 = subscriptionIntervalNanoseconds
    ) -> AsyncThrowingStream<ConnectionEventsMessage, Error> {
        mapStream(
            transport.serverStream(
                service: Self.serviceName,
                method: "SubscribeConnections",
                requestPayload: StartedServiceCodec.encodeSubscribeConnectionsRequest(
                    intervalNanoseconds: intervalNanoseconds
                )
            ),
            decode: StartedServiceCodec.decodeConnectionEvents
        )
    }

    public func subscribeTailscaleStatus() -> AsyncThrowingStream<[TailscaleEndpointStatus], Error> {
        mapStream(
            transport.serverStream(
                service: Self.serviceName,
                method: "SubscribeTailscaleStatus",
                requestPayload: StartedServiceCodec.encodeEmpty()
            ),
            decode: StartedServiceCodec.decodeTailscaleStatusUpdate
        )
    }

    public func startTailscalePing(
        endpointTag: String,
        peerIP: String
    ) -> AsyncThrowingStream<TailscalePingResponse, Error> {
        mapStream(
            transport.serverStream(
                service: Self.serviceName,
                method: "StartTailscalePing",
                requestPayload: StartedServiceCodec.encodeTailscalePingRequest(
                    endpointTag: endpointTag,
                    peerIP: peerIP
                )
            ),
            decode: StartedServiceCodec.decodeTailscalePingResponse
        )
    }

    public func subscribeLog() -> AsyncThrowingStream<DaemonLogBatch, Error> {
        mapStream(
            transport.serverStream(
                service: Self.serviceName,
                method: "SubscribeLog",
                requestPayload: StartedServiceCodec.encodeEmpty()
            ),
            decode: StartedServiceCodec.decodeLogBatch
        )
    }

    public func subscribeOutbounds() -> AsyncThrowingStream<[OutboundGroupItem], Error> {
        mapStream(
            transport.serverStream(
                service: Self.serviceName,
                method: "SubscribeOutbounds",
                requestPayload: StartedServiceCodec.encodeEmpty()
            ),
            decode: StartedServiceCodec.decodeOutboundList
        )
    }

    public func startNetworkQualityTest(
        _ request: NetworkQualityTestRequest
    ) -> AsyncThrowingStream<NetworkQualityTestProgress, Error> {
        mapStream(
            transport.serverStream(
                service: Self.serviceName,
                method: "StartNetworkQualityTest",
                requestPayload: StartedServiceCodec.encodeNetworkQualityTestRequest(request)
            ),
            decode: StartedServiceCodec.decodeNetworkQualityTestProgress
        )
    }

    public func startSTUNTest(
        _ request: STUNTestRequest
    ) -> AsyncThrowingStream<STUNTestProgress, Error> {
        mapStream(
            transport.serverStream(
                service: Self.serviceName,
                method: "StartSTUNTest",
                requestPayload: StartedServiceCodec.encodeSTUNTestRequest(request)
            ),
            decode: StartedServiceCodec.decodeSTUNTestProgress
        )
    }

    // MARK: - Reachability Probe

    public static func testConnection(
        server: ServerConfig,
        timeoutSeconds: Double = 8
    ) async throws -> (version: DaemonVersion, status: ServiceStatusMessage) {
        let client = DaemonClient(server: server)
        defer { client.invalidate() }

        return try await withThrowingTaskGroup(of: (DaemonVersion, ServiceStatusMessage).self) { group in
            group.addTask {
                async let versionTask = client.getVersion(timeout: timeoutSeconds)
                var firstStatus: ServiceStatusMessage?
                for try await status in client.subscribeServiceStatus() {
                    firstStatus = status
                    break
                }
                guard let status = firstStatus else {
                    throw GRPCWebError.unexpectedEndOfStream
                }
                let version = try await versionTask
                return (version, status)
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                throw GRPCWebError.grpc(code: .deadlineExceeded, message: "连接超时（\(Int(timeoutSeconds)) 秒）")
            }

            guard let result = try await group.next() else {
                throw GRPCWebError.unexpectedEndOfStream
            }
            group.cancelAll()
            return result
        }
    }

    private func mapStream<T: Sendable>(
        _ rawStream: AsyncThrowingStream<Data, Error>,
        decode: @escaping @Sendable (Data) throws -> T
    ) -> AsyncThrowingStream<T, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await data in rawStream {
                        let decoded = try decode(data)
                        continuation.yield(decoded)
                    }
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
}
