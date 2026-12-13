import Foundation

public enum StartedServiceCodec {
    // MARK: - Requests (Encode)

    public static func encodeEmpty() -> Data {
        Data()
    }

    public static func encodeSubscribeStatusRequest(intervalNanoseconds: Int64) -> Data {
        var encoder = ProtobufEncoder()
        encoder.writeInt64(fieldNumber: 1, value: intervalNanoseconds)
        return encoder.data
    }

    public static func encodeSubscribeConnectionsRequest(intervalNanoseconds: Int64) -> Data {
        var encoder = ProtobufEncoder()
        encoder.writeInt64(fieldNumber: 1, value: intervalNanoseconds)
        return encoder.data
    }

    public static func encodeClashMode(mode: String) -> Data {
        var encoder = ProtobufEncoder()
        // proto: message ClashMode { string mode = 3; }
        encoder.writeString(fieldNumber: 3, value: mode)
        return encoder.data
    }

    public static func encodeURLTestRequest(outboundTag: String) -> Data {
        var encoder = ProtobufEncoder()
        encoder.writeString(fieldNumber: 1, value: outboundTag)
        return encoder.data
    }

    public static func encodeSelectOutboundRequest(groupTag: String, outboundTag: String) -> Data {
        var encoder = ProtobufEncoder()
        encoder.writeString(fieldNumber: 1, value: groupTag)
        encoder.writeString(fieldNumber: 2, value: outboundTag)
        return encoder.data
    }

    public static func encodeSetGroupExpandRequest(groupTag: String, isExpand: Bool) -> Data {
        var encoder = ProtobufEncoder()
        encoder.writeString(fieldNumber: 1, value: groupTag)
        encoder.writeBool(fieldNumber: 2, value: isExpand)
        return encoder.data
    }

    public static func encodeCloseConnectionRequest(id: String) -> Data {
        var encoder = ProtobufEncoder()
        encoder.writeString(fieldNumber: 1, value: id)
        return encoder.data
    }

    public static func encodeTailscalePingRequest(endpointTag: String, peerIP: String) -> Data {
        var encoder = ProtobufEncoder()
        encoder.writeString(fieldNumber: 1, value: endpointTag)
        encoder.writeString(fieldNumber: 2, value: peerIP)
        return encoder.data
    }

    public static func encodeSetTailscaleExitNodeRequest(endpointTag: String, stableID: String) -> Data {
        var encoder = ProtobufEncoder()
        encoder.writeString(fieldNumber: 1, value: endpointTag)
        encoder.writeString(fieldNumber: 2, value: stableID)
        return encoder.data
    }

    public static func encodeTailscaleLogoutRequest(endpointTag: String) -> Data {
        var encoder = ProtobufEncoder()
        encoder.writeString(fieldNumber: 1, value: endpointTag)
        return encoder.data
    }

    public static func encodeNetworkQualityTestRequest(_ request: NetworkQualityTestRequest) -> Data {
        var encoder = ProtobufEncoder()
        encoder.writeString(fieldNumber: 1, value: request.configURL)
        encoder.writeString(fieldNumber: 2, value: request.outboundTag)
        encoder.writeBool(fieldNumber: 3, value: request.serial)
        encoder.writeInt32(fieldNumber: 4, value: request.maxRuntimeSeconds)
        encoder.writeBool(fieldNumber: 5, value: request.http3)
        return encoder.data
    }

    public static func encodeSTUNTestRequest(_ request: STUNTestRequest) -> Data {
        var encoder = ProtobufEncoder()
        encoder.writeString(fieldNumber: 1, value: request.server)
        encoder.writeString(fieldNumber: 2, value: request.outboundTag)
        return encoder.data
    }

    // MARK: - Responses (Decode)

    public static func decodeVersion(_ data: Data) throws -> DaemonVersion {
        var decoder = ProtobufDecoder(data: data)
        var result = DaemonVersion()
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .lengthDelimited):
                result.version = try decoder.readString()
            case (2, .varint):
                result.apiVersion = try decoder.readInt32()
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return result
    }

    public static func decodeServiceStatus(_ data: Data) throws -> ServiceStatusMessage {
        var decoder = ProtobufDecoder(data: data)
        var result = ServiceStatusMessage()
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .varint):
                let raw = try decoder.readInt32()
                result.status = ServiceStatusType(rawValue: raw) ?? .idle
            case (2, .lengthDelimited):
                result.errorMessage = try decoder.readString()
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return result
    }

    public static func decodeStatus(_ data: Data) throws -> DaemonStatus {
        var decoder = ProtobufDecoder(data: data)
        var result = DaemonStatus()
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .varint): result.memory = try decoder.readUInt64()
            case (2, .varint): result.goroutines = try decoder.readInt32()
            case (3, .varint): result.connectionsIn = try decoder.readInt32()
            case (4, .varint): result.connectionsOut = try decoder.readInt32()
            case (5, .varint): result.trafficAvailable = try decoder.readBool()
            case (6, .varint): result.uplink = try decoder.readInt64()
            case (7, .varint): result.downlink = try decoder.readInt64()
            case (8, .varint): result.uplinkTotal = try decoder.readInt64()
            case (9, .varint): result.downlinkTotal = try decoder.readInt64()
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return result
    }

    public static func decodeGroups(_ data: Data) throws -> [OutboundGroup] {
        var decoder = ProtobufDecoder(data: data)
        var groups: [OutboundGroup] = []
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .lengthDelimited):
                let sub = try decoder.readLengthDelimited()
                groups.append(try decodeGroup(sub))
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return groups
    }

    public static func decodeGroup(_ data: Data) throws -> OutboundGroup {
        var decoder = ProtobufDecoder(data: data)
        var group = OutboundGroup()
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .lengthDelimited): group.tag = try decoder.readString()
            case (2, .lengthDelimited): group.type = try decoder.readString()
            case (3, .varint): group.selectable = try decoder.readBool()
            case (4, .lengthDelimited): group.selected = try decoder.readString()
            case (5, .varint): group.isExpand = try decoder.readBool()
            case (6, .lengthDelimited):
                let sub = try decoder.readLengthDelimited()
                group.items.append(try decodeGroupItem(sub))
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return group
    }

    public static func decodeGroupItem(_ data: Data) throws -> OutboundGroupItem {
        var decoder = ProtobufDecoder(data: data)
        var item = OutboundGroupItem()
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .lengthDelimited): item.tag = try decoder.readString()
            case (2, .lengthDelimited): item.type = try decoder.readString()
            case (3, .varint): item.urlTestTime = try decoder.readInt64()
            case (4, .varint): item.urlTestDelay = try decoder.readInt32()
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return item
    }

    public static func decodeClashModeStatus(_ data: Data) throws -> ClashModeStatusMessage {
        var decoder = ProtobufDecoder(data: data)
        var result = ClashModeStatusMessage()
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .lengthDelimited): result.modeList.append(try decoder.readString())
            case (2, .lengthDelimited): result.currentMode = try decoder.readString()
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return result
    }

    public static func decodeClashMode(_ data: Data) throws -> String {
        var decoder = ProtobufDecoder(data: data)
        var mode = ""
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (3, .lengthDelimited): mode = try decoder.readString()
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return mode
    }

    public static func decodeConnectionEvents(_ data: Data) throws -> ConnectionEventsMessage {
        var decoder = ProtobufDecoder(data: data)
        var result = ConnectionEventsMessage()
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .lengthDelimited):
                let sub = try decoder.readLengthDelimited()
                result.events.append(try decodeConnectionEvent(sub))
            case (2, .varint):
                result.reset = try decoder.readBool()
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return result
    }

    public static func decodeConnectionEvent(_ data: Data) throws -> DaemonConnectionEvent {
        var decoder = ProtobufDecoder(data: data)
        var event = DaemonConnectionEvent()
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .varint):
                let raw = try decoder.readInt32()
                event.type = ConnectionEventType(rawValue: raw) ?? .new
            case (2, .lengthDelimited):
                event.id = try decoder.readString()
            case (3, .lengthDelimited):
                let sub = try decoder.readLengthDelimited()
                event.connection = try decodeConnection(sub)
            case (4, .varint):
                event.uplinkDelta = try decoder.readInt64()
            case (5, .varint):
                event.downlinkDelta = try decoder.readInt64()
            case (6, .varint):
                event.closedAt = try decoder.readInt64()
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return event
    }

    public static func decodeConnection(_ data: Data) throws -> DaemonConnection {
        var decoder = ProtobufDecoder(data: data)
        var conn = DaemonConnection()
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .lengthDelimited): conn.id = try decoder.readString()
            case (2, .lengthDelimited): conn.inbound = try decoder.readString()
            case (3, .lengthDelimited): conn.inboundType = try decoder.readString()
            case (4, .varint): conn.ipVersion = try decoder.readInt32()
            case (5, .lengthDelimited): conn.network = try decoder.readString()
            case (6, .lengthDelimited): conn.source = try decoder.readString()
            case (7, .lengthDelimited): conn.destination = try decoder.readString()
            case (8, .lengthDelimited): conn.domain = try decoder.readString()
            case (9, .lengthDelimited): conn.protocolName = try decoder.readString()
            case (10, .lengthDelimited): conn.user = try decoder.readString()
            case (11, .lengthDelimited): conn.fromOutbound = try decoder.readString()
            case (12, .varint): conn.createdAt = try decoder.readInt64()
            case (13, .varint): conn.closedAt = try decoder.readInt64()
            case (14, .varint): conn.uplink = try decoder.readInt64()
            case (15, .varint): conn.downlink = try decoder.readInt64()
            case (16, .varint): conn.uplinkTotal = try decoder.readInt64()
            case (17, .varint): conn.downlinkTotal = try decoder.readInt64()
            case (18, .lengthDelimited): conn.rule = try decoder.readString()
            case (19, .lengthDelimited): conn.outbound = try decoder.readString()
            case (20, .lengthDelimited): conn.outboundType = try decoder.readString()
            case (21, .lengthDelimited): conn.chainList.append(try decoder.readString())
            case (22, .lengthDelimited):
                let sub = try decoder.readLengthDelimited()
                conn.processInfo = try decodeProcessInfo(sub)
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return conn
    }

    public static func decodeProcessInfo(_ data: Data) throws -> ConnectionProcessInfo {
        var decoder = ProtobufDecoder(data: data)
        var info = ConnectionProcessInfo()
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .varint): info.processId = try decoder.readUInt32()
            case (2, .varint): info.userId = try decoder.readInt32()
            case (3, .lengthDelimited): info.userName = try decoder.readString()
            case (4, .lengthDelimited): info.processPath = try decoder.readString()
            case (5, .lengthDelimited): info.packageNames.append(try decoder.readString())
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return info
    }

    public static func decodeStartedAt(_ data: Data) throws -> Int64 {
        var decoder = ProtobufDecoder(data: data)
        var value: Int64 = 0
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .varint): value = try decoder.readInt64()
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return value
    }

    // MARK: - Tailscale Decoders

    public static func decodeTailscaleStatusUpdate(_ data: Data) throws -> [TailscaleEndpointStatus] {
        var decoder = ProtobufDecoder(data: data)
        var endpoints: [TailscaleEndpointStatus] = []
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .lengthDelimited):
                let sub = try decoder.readLengthDelimited()
                endpoints.append(try decodeTailscaleEndpointStatus(sub))
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return endpoints
    }

    public static func decodeTailscaleEndpointStatus(_ data: Data) throws -> TailscaleEndpointStatus {
        var decoder = ProtobufDecoder(data: data)
        var status = TailscaleEndpointStatus()
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .lengthDelimited): status.endpointTag = try decoder.readString()
            case (2, .lengthDelimited): status.backendState = try decoder.readString()
            case (3, .lengthDelimited): status.stateText = try decoder.readString()
            case (4, .lengthDelimited): status.authURL = try decoder.readString()
            case (5, .lengthDelimited): status.networkName = try decoder.readString()
            case (6, .lengthDelimited): status.magicDNSSuffix = try decoder.readString()
            case (7, .lengthDelimited):
                status.selfPeer = try decodeTailscalePeer(try decoder.readLengthDelimited())
            case (8, .lengthDelimited):
                status.userGroups.append(try decodeTailscaleUserGroup(try decoder.readLengthDelimited()))
            case (9, .lengthDelimited):
                status.exitNode = try decodeTailscalePeer(try decoder.readLengthDelimited())
            case (10, .varint): status.keyAuth = try decoder.readBool()
            case (11, .varint): status.canShareFiles = try decoder.readBool()
            case (12, .varint): status.waitingFileCount = try decoder.readInt32()
            case (13, .varint): status.receivingFileCount = try decoder.readInt32()
            case (14, .varint): status.unreadFileCount = try decoder.readInt32()
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return status
    }

    public static func decodeTailscaleUserGroup(_ data: Data) throws -> TailscaleUserGroup {
        var decoder = ProtobufDecoder(data: data)
        var group = TailscaleUserGroup()
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .varint): group.userID = try decoder.readInt64()
            case (2, .lengthDelimited): group.loginName = try decoder.readString()
            case (3, .lengthDelimited): group.displayName = try decoder.readString()
            case (4, .lengthDelimited): group.profilePicURL = try decoder.readString()
            case (5, .lengthDelimited):
                group.peers.append(try decodeTailscalePeer(try decoder.readLengthDelimited()))
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return group
    }

    public static func decodeTailscalePeer(_ data: Data) throws -> TailscalePeer {
        var decoder = ProtobufDecoder(data: data)
        var peer = TailscalePeer()
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .lengthDelimited): peer.hostName = try decoder.readString()
            case (2, .lengthDelimited): peer.dnsName = try decoder.readString()
            case (3, .lengthDelimited): peer.os = try decoder.readString()
            case (4, .lengthDelimited): peer.tailscaleIPs.append(try decoder.readString())
            case (5, .varint): peer.online = try decoder.readBool()
            case (6, .varint): peer.exitNode = try decoder.readBool()
            case (7, .varint): peer.exitNodeOption = try decoder.readBool()
            case (8, .varint): peer.active = try decoder.readBool()
            case (9, .varint): peer.rxBytes = try decoder.readInt64()
            case (10, .varint): peer.txBytes = try decoder.readInt64()
            case (11, .varint): peer.keyExpiry = try decoder.readInt64()
            case (12, .lengthDelimited): peer.stableID = try decoder.readString()
            case (13, .varint): peer.expired = try decoder.readBool()
            case (14, .lengthDelimited): peer.sshHostKeys.append(try decoder.readString())
            case (15, .varint): peer.shareeNode = try decoder.readBool()
            case (16, .varint): peer.lastSeen = try decoder.readInt64()
            case (17, .varint): peer.canReceiveFiles = try decoder.readBool()
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return peer
    }

    public static func decodeTailscalePingResponse(_ data: Data) throws -> TailscalePingResponse {
        var decoder = ProtobufDecoder(data: data)
        var res = TailscalePingResponse()
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .fixed64): res.latencyMs = try decoder.readDouble()
            case (2, .varint): res.isDirect = try decoder.readBool()
            case (3, .lengthDelimited): res.endpoint = try decoder.readString()
            case (4, .varint): res.derpRegionID = try decoder.readInt32()
            case (5, .lengthDelimited): res.derpRegionCode = try decoder.readString()
            case (6, .lengthDelimited): res.error = try decoder.readString()
            case (7, .lengthDelimited): res.peerRelay = try decoder.readString()
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return res
    }

    // MARK: - Logs, Warnings & Tools Decoders

    public static func decodeLogBatch(_ data: Data) throws -> DaemonLogBatch {
        var decoder = ProtobufDecoder(data: data)
        var batch = DaemonLogBatch()
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .lengthDelimited):
                let sub = try decoder.readLengthDelimited()
                batch.messages.append(try decodeLogMessage(sub))
            case (2, .varint):
                batch.reset = try decoder.readBool()
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return batch
    }

    public static func decodeLogMessage(_ data: Data) throws -> DaemonLogMessage {
        var decoder = ProtobufDecoder(data: data)
        var msg = DaemonLogMessage()
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .varint):
                let raw = try decoder.readInt32()
                msg.level = DaemonLogLevel(rawValue: raw) ?? .info
            case (2, .lengthDelimited):
                msg.message = try decoder.readString()
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return msg
    }

    public static func decodeDefaultLogLevel(_ data: Data) throws -> DaemonLogLevel {
        var decoder = ProtobufDecoder(data: data)
        var level: DaemonLogLevel = .info
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .varint):
                let raw = try decoder.readInt32()
                level = DaemonLogLevel(rawValue: raw) ?? .info
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return level
    }

    public static func decodeDeprecatedWarnings(_ data: Data) throws -> [DaemonDeprecatedWarning] {
        var decoder = ProtobufDecoder(data: data)
        var warnings: [DaemonDeprecatedWarning] = []
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .lengthDelimited):
                let sub = try decoder.readLengthDelimited()
                warnings.append(try decodeDeprecatedWarning(sub))
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return warnings
    }

    public static func decodeDeprecatedWarning(_ data: Data) throws -> DaemonDeprecatedWarning {
        var decoder = ProtobufDecoder(data: data)
        var warning = DaemonDeprecatedWarning()
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .lengthDelimited): warning.message = try decoder.readString()
            case (2, .varint): warning.impending = try decoder.readBool()
            case (3, .lengthDelimited): warning.migrationLink = try decoder.readString()
            case (4, .lengthDelimited): warning.description = try decoder.readString()
            case (5, .lengthDelimited): warning.deprecatedVersion = try decoder.readString()
            case (6, .lengthDelimited): warning.scheduledVersion = try decoder.readString()
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return warning
    }

    public static func decodeOutboundList(_ data: Data) throws -> [OutboundGroupItem] {
        var decoder = ProtobufDecoder(data: data)
        var outbounds: [OutboundGroupItem] = []
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .lengthDelimited):
                let sub = try decoder.readLengthDelimited()
                outbounds.append(try decodeGroupItem(sub))
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return outbounds
    }

    public static func decodeNetworkQualityTestProgress(_ data: Data) throws -> NetworkQualityTestProgress {
        var decoder = ProtobufDecoder(data: data)
        var progress = NetworkQualityTestProgress()
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .varint): progress.phase = try decoder.readInt32()
            case (2, .varint): progress.downloadCapacity = try decoder.readInt64()
            case (3, .varint): progress.uploadCapacity = try decoder.readInt64()
            case (4, .varint): progress.downloadRPM = try decoder.readInt32()
            case (5, .varint): progress.uploadRPM = try decoder.readInt32()
            case (6, .varint): progress.idleLatencyMs = try decoder.readInt32()
            case (7, .varint): progress.elapsedMs = try decoder.readInt64()
            case (8, .varint): progress.isFinal = try decoder.readBool()
            case (9, .lengthDelimited): progress.error = try decoder.readString()
            case (10, .varint): progress.downloadCapacityAccuracy = try decoder.readInt32()
            case (11, .varint): progress.uploadCapacityAccuracy = try decoder.readInt32()
            case (12, .varint): progress.downloadRPMAccuracy = try decoder.readInt32()
            case (13, .varint): progress.uploadRPMAccuracy = try decoder.readInt32()
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return progress
    }

    public static func decodeSTUNTestProgress(_ data: Data) throws -> STUNTestProgress {
        var decoder = ProtobufDecoder(data: data)
        var progress = STUNTestProgress()
        while let (field, wire) = try decoder.nextField() {
            switch (field, wire) {
            case (1, .varint): progress.phase = try decoder.readInt32()
            case (2, .lengthDelimited): progress.externalAddr = try decoder.readString()
            case (3, .varint): progress.latencyMs = try decoder.readInt32()
            case (4, .varint): progress.natMapping = try decoder.readInt32()
            case (5, .varint): progress.natFiltering = try decoder.readInt32()
            case (6, .varint): progress.isFinal = try decoder.readBool()
            case (7, .lengthDelimited): progress.error = try decoder.readString()
            case (8, .varint): progress.natTypeSupported = try decoder.readBool()
            default:
                try decoder.skipField(wireType: wire)
            }
        }
        return progress
    }
}
