import Foundation

public enum StartedServiceCodec {
    // MARK: - Requests (Encode)

    public static func encodeEmpty() -> Data {
        Data()
    }

    public static func encodeSubscribeStatusRequest(intervalNanoseconds: Int64) -> Data {
        var encoder = ProtobufEncoder(capacity: 16)
        encoder.writeInt64(fieldNumber: 1, value: intervalNanoseconds)
        return encoder.data
    }

    public static func encodeSubscribeConnectionsRequest(intervalNanoseconds: Int64) -> Data {
        var encoder = ProtobufEncoder(capacity: 16)
        encoder.writeInt64(fieldNumber: 1, value: intervalNanoseconds)
        return encoder.data
    }

    public static func encodeClashMode(mode: String) -> Data {
        var encoder = ProtobufEncoder(capacity: 4 + mode.utf8.count)
        // proto: message ClashMode { string mode = 3; }
        encoder.writeString(fieldNumber: 3, value: mode)
        return encoder.data
    }

    public static func encodeURLTestRequest(outboundTag: String) -> Data {
        var encoder = ProtobufEncoder(capacity: 4 + outboundTag.utf8.count)
        encoder.writeString(fieldNumber: 1, value: outboundTag)
        return encoder.data
    }

    public static func encodeSelectOutboundRequest(groupTag: String, outboundTag: String) -> Data {
        var encoder = ProtobufEncoder(capacity: 8 + groupTag.utf8.count + outboundTag.utf8.count)
        encoder.writeString(fieldNumber: 1, value: groupTag)
        encoder.writeString(fieldNumber: 2, value: outboundTag)
        return encoder.data
    }

    public static func encodeSetGroupExpandRequest(groupTag: String, isExpand: Bool) -> Data {
        var encoder = ProtobufEncoder(capacity: 8 + groupTag.utf8.count)
        encoder.writeString(fieldNumber: 1, value: groupTag)
        encoder.writeBool(fieldNumber: 2, value: isExpand)
        return encoder.data
    }

    public static func encodeCloseConnectionRequest(id: String) -> Data {
        var encoder = ProtobufEncoder(capacity: 4 + id.utf8.count)
        encoder.writeString(fieldNumber: 1, value: id)
        return encoder.data
    }

    public static func encodeTailscalePingRequest(endpointTag: String, peerIP: String) -> Data {
        var encoder = ProtobufEncoder(capacity: 8 + endpointTag.utf8.count + peerIP.utf8.count)
        encoder.writeString(fieldNumber: 1, value: endpointTag)
        encoder.writeString(fieldNumber: 2, value: peerIP)
        return encoder.data
    }

    public static func encodeSetTailscaleExitNodeRequest(endpointTag: String, stableID: String) -> Data {
        var encoder = ProtobufEncoder(capacity: 8 + endpointTag.utf8.count + stableID.utf8.count)
        encoder.writeString(fieldNumber: 1, value: endpointTag)
        encoder.writeString(fieldNumber: 2, value: stableID)
        return encoder.data
    }

    public static func encodeTailscaleLogoutRequest(endpointTag: String) -> Data {
        var encoder = ProtobufEncoder(capacity: 4 + endpointTag.utf8.count)
        encoder.writeString(fieldNumber: 1, value: endpointTag)
        return encoder.data
    }

    public static func encodeNetworkQualityTestRequest(_ request: NetworkQualityTestRequest) -> Data {
        var encoder = ProtobufEncoder(capacity: 24 + request.configURL.utf8.count + request.outboundTag.utf8.count)
        encoder.writeString(fieldNumber: 1, value: request.configURL)
        encoder.writeString(fieldNumber: 2, value: request.outboundTag)
        encoder.writeBool(fieldNumber: 3, value: request.serial)
        encoder.writeInt32(fieldNumber: 4, value: request.maxRuntimeSeconds)
        encoder.writeBool(fieldNumber: 5, value: request.http3)
        return encoder.data
    }

    public static func encodeSTUNTestRequest(_ request: STUNTestRequest) -> Data {
        var encoder = ProtobufEncoder(capacity: 8 + request.server.utf8.count + request.outboundTag.utf8.count)
        encoder.writeString(fieldNumber: 1, value: request.server)
        encoder.writeString(fieldNumber: 2, value: request.outboundTag)
        return encoder.data
    }

    // MARK: - Responses (Zero-Copy Single-Pass Decode)

    public static func decodeVersion(_ data: Data) throws -> DaemonVersion {
        try ProtobufReader.decode(data) { reader in
            var result = DaemonVersion()
            while let (field, wire) = try reader.nextField() {
                switch (field, wire) {
                case (1, .lengthDelimited):
                    result.version = try reader.readString()
                case (2, .varint):
                    result.apiVersion = try reader.readInt32()
                default:
                    try reader.skipField(wireType: wire)
                }
            }
            return result
        }
    }

    public static func decodeServiceStatus(_ data: Data) throws -> ServiceStatusMessage {
        try ProtobufReader.decode(data) { reader in
            var result = ServiceStatusMessage()
            while let (field, wire) = try reader.nextField() {
                switch (field, wire) {
                case (1, .varint):
                    let raw = try reader.readInt32()
                    result.status = ServiceStatusType(rawValue: raw) ?? .idle
                case (2, .lengthDelimited):
                    result.errorMessage = try reader.readString()
                default:
                    try reader.skipField(wireType: wire)
                }
            }
            return result
        }
    }

    public static func decodeStatus(_ data: Data) throws -> DaemonStatus {
        try ProtobufReader.decode(data) { reader in
            var result = DaemonStatus()
            while let (field, wire) = try reader.nextField() {
                switch (field, wire) {
                case (1, .varint): result.memory = try reader.readUInt64()
                case (2, .varint): result.goroutines = try reader.readInt32()
                case (3, .varint): result.connectionsIn = try reader.readInt32()
                case (4, .varint): result.connectionsOut = try reader.readInt32()
                case (5, .varint): result.trafficAvailable = try reader.readBool()
                case (6, .varint): result.uplink = try reader.readInt64()
                case (7, .varint): result.downlink = try reader.readInt64()
                case (8, .varint): result.uplinkTotal = try reader.readInt64()
                case (9, .varint): result.downlinkTotal = try reader.readInt64()
                default:
                    try reader.skipField(wireType: wire)
                }
            }
            return result
        }
    }

    public static func decodeGroups(_ data: Data) throws -> [OutboundGroup] {
        try ProtobufReader.decode(data) { reader in
            var groups: [OutboundGroup] = []
            while let (field, wire) = try reader.nextField() {
                switch (field, wire) {
                case (1, .lengthDelimited):
                    var sub = try reader.readSubReader()
                    groups.append(try decodeGroup(&sub))
                default:
                    try reader.skipField(wireType: wire)
                }
            }
            return groups
        }
    }

    public static func decodeGroup(_ data: Data) throws -> OutboundGroup {
        try ProtobufReader.decode(data) { try decodeGroup(&$0) }
    }

    @inline(__always)
    private static func decodeGroup(_ reader: inout ProtobufReader) throws -> OutboundGroup {
        var group = OutboundGroup()
        while let (field, wire) = try reader.nextField() {
            switch (field, wire) {
            case (1, .lengthDelimited): group.tag = try reader.readString()
            case (2, .lengthDelimited): group.type = try reader.readString()
            case (3, .varint): group.selectable = try reader.readBool()
            case (4, .lengthDelimited): group.selected = try reader.readString()
            case (5, .varint): group.isExpand = try reader.readBool()
            case (6, .lengthDelimited):
                var sub = try reader.readSubReader()
                group.items.append(try decodeGroupItem(&sub))
            default:
                try reader.skipField(wireType: wire)
            }
        }
        return group
    }

    public static func decodeGroupItem(_ data: Data) throws -> OutboundGroupItem {
        try ProtobufReader.decode(data) { try decodeGroupItem(&$0) }
    }

    @inline(__always)
    private static func decodeGroupItem(_ reader: inout ProtobufReader) throws -> OutboundGroupItem {
        var item = OutboundGroupItem()
        while let (field, wire) = try reader.nextField() {
            switch (field, wire) {
            case (1, .lengthDelimited): item.tag = try reader.readString()
            case (2, .lengthDelimited): item.type = try reader.readString()
            case (3, .varint): item.urlTestTime = try reader.readInt64()
            case (4, .varint): item.urlTestDelay = try reader.readInt32()
            default:
                try reader.skipField(wireType: wire)
            }
        }
        return item
    }

    public static func decodeClashModeStatus(_ data: Data) throws -> ClashModeStatusMessage {
        try ProtobufReader.decode(data) { reader in
            var result = ClashModeStatusMessage()
            while let (field, wire) = try reader.nextField() {
                switch (field, wire) {
                case (1, .lengthDelimited): result.modeList.append(try reader.readString())
                case (2, .lengthDelimited): result.currentMode = try reader.readString()
                default:
                    try reader.skipField(wireType: wire)
                }
            }
            return result
        }
    }

    public static func decodeClashMode(_ data: Data) throws -> String {
        try ProtobufReader.decode(data) { reader in
            var mode = ""
            while let (field, wire) = try reader.nextField() {
                switch (field, wire) {
                case (3, .lengthDelimited): mode = try reader.readString()
                default:
                    try reader.skipField(wireType: wire)
                }
            }
            return mode
        }
    }

    public static func decodeConnectionEvents(_ data: Data) throws -> ConnectionEventsMessage {
        try ProtobufReader.decode(data) { reader in
            var result = ConnectionEventsMessage()
            if data.count > 256 {
                result.events.reserveCapacity(min(data.count / 160, 1024))
            }
            while let (field, wire) = try reader.nextField() {
                switch (field, wire) {
                case (1, .lengthDelimited):
                    var sub = try reader.readSubReader()
                    result.events.append(try decodeConnectionEvent(&sub))
                case (2, .varint):
                    result.reset = try reader.readBool()
                default:
                    try reader.skipField(wireType: wire)
                }
            }
            return result
        }
    }

    public static func decodeConnectionEvent(_ data: Data) throws -> DaemonConnectionEvent {
        try ProtobufReader.decode(data) { try decodeConnectionEvent(&$0) }
    }

    @inline(__always)
    private static func decodeConnectionEvent(_ reader: inout ProtobufReader) throws -> DaemonConnectionEvent {
        var event = DaemonConnectionEvent()
        while let (field, wire) = try reader.nextField() {
            switch (field, wire) {
            case (1, .varint):
                let raw = try reader.readInt32()
                event.type = ConnectionEventType(rawValue: raw) ?? .new
            case (2, .lengthDelimited):
                event.id = try reader.readString()
            case (3, .lengthDelimited):
                var sub = try reader.readSubReader()
                event.connection = try decodeConnection(&sub)
            case (4, .varint):
                event.uplinkDelta = try reader.readInt64()
            case (5, .varint):
                event.downlinkDelta = try reader.readInt64()
            case (6, .varint):
                event.closedAt = try reader.readInt64()
            default:
                try reader.skipField(wireType: wire)
            }
        }
        return event
    }

    public static func decodeConnection(_ data: Data) throws -> DaemonConnection {
        try ProtobufReader.decode(data) { try decodeConnection(&$0) }
    }

    @inline(__always)
    private static func decodeConnection(_ reader: inout ProtobufReader) throws -> DaemonConnection {
        var conn = DaemonConnection()
        while let (field, wire) = try reader.nextField() {
            switch (field, wire) {
            case (1, .lengthDelimited): conn.id = try reader.readString()
            case (2, .lengthDelimited): conn.inbound = try reader.readString()
            case (3, .lengthDelimited): conn.inboundType = try reader.readString()
            case (4, .varint): conn.ipVersion = try reader.readInt32()
            case (5, .lengthDelimited): conn.network = try reader.readString()
            case (6, .lengthDelimited): conn.source = try reader.readString()
            case (7, .lengthDelimited): conn.destination = try reader.readString()
            case (8, .lengthDelimited): conn.domain = try reader.readString()
            case (9, .lengthDelimited): conn.protocolName = try reader.readString()
            case (10, .lengthDelimited): conn.user = try reader.readString()
            case (11, .lengthDelimited): conn.fromOutbound = try reader.readString()
            case (12, .varint): conn.createdAt = try reader.readInt64()
            case (13, .varint): conn.closedAt = try reader.readInt64()
            case (14, .varint): conn.uplink = try reader.readInt64()
            case (15, .varint): conn.downlink = try reader.readInt64()
            case (16, .varint): conn.uplinkTotal = try reader.readInt64()
            case (17, .varint): conn.downlinkTotal = try reader.readInt64()
            case (18, .lengthDelimited): conn.rule = try reader.readString()
            case (19, .lengthDelimited): conn.outbound = try reader.readString()
            case (20, .lengthDelimited): conn.outboundType = try reader.readString()
            case (21, .lengthDelimited): conn.chainList.append(try reader.readString())
            case (22, .lengthDelimited):
                var sub = try reader.readSubReader()
                conn.processInfo = try decodeProcessInfo(&sub)
            default:
                try reader.skipField(wireType: wire)
            }
        }
        return conn
    }

    public static func decodeProcessInfo(_ data: Data) throws -> ConnectionProcessInfo {
        try ProtobufReader.decode(data) { try decodeProcessInfo(&$0) }
    }

    @inline(__always)
    private static func decodeProcessInfo(_ reader: inout ProtobufReader) throws -> ConnectionProcessInfo {
        var info = ConnectionProcessInfo()
        while let (field, wire) = try reader.nextField() {
            switch (field, wire) {
            case (1, .varint): info.processId = try reader.readUInt32()
            case (2, .varint): info.userId = try reader.readInt32()
            case (3, .lengthDelimited): info.userName = try reader.readString()
            case (4, .lengthDelimited): info.processPath = try reader.readString()
            case (5, .lengthDelimited): info.packageNames.append(try reader.readString())
            default:
                try reader.skipField(wireType: wire)
            }
        }
        return info
    }

    public static func decodeStartedAt(_ data: Data) throws -> Int64 {
        try ProtobufReader.decode(data) { reader in
            var value: Int64 = 0
            while let (field, wire) = try reader.nextField() {
                switch (field, wire) {
                case (1, .varint): value = try reader.readInt64()
                default:
                    try reader.skipField(wireType: wire)
                }
            }
            return value
        }
    }

    // MARK: - Tailscale Decoders

    public static func decodeTailscaleStatusUpdate(_ data: Data) throws -> [TailscaleEndpointStatus] {
        try ProtobufReader.decode(data) { reader in
            var endpoints: [TailscaleEndpointStatus] = []
            while let (field, wire) = try reader.nextField() {
                switch (field, wire) {
                case (1, .lengthDelimited):
                    var sub = try reader.readSubReader()
                    endpoints.append(try decodeTailscaleEndpointStatus(&sub))
                default:
                    try reader.skipField(wireType: wire)
                }
            }
            return endpoints
        }
    }

    public static func decodeTailscaleEndpointStatus(_ data: Data) throws -> TailscaleEndpointStatus {
        try ProtobufReader.decode(data) { try decodeTailscaleEndpointStatus(&$0) }
    }

    private static func decodeTailscaleEndpointStatus(_ reader: inout ProtobufReader) throws -> TailscaleEndpointStatus {
        var status = TailscaleEndpointStatus()
        while let (field, wire) = try reader.nextField() {
            switch (field, wire) {
            case (1, .lengthDelimited): status.endpointTag = try reader.readString()
            case (2, .lengthDelimited): status.backendState = try reader.readString()
            case (3, .lengthDelimited): status.stateText = try reader.readString()
            case (4, .lengthDelimited): status.authURL = try reader.readString()
            case (5, .lengthDelimited): status.networkName = try reader.readString()
            case (6, .lengthDelimited): status.magicDNSSuffix = try reader.readString()
            case (7, .lengthDelimited):
                var sub = try reader.readSubReader()
                status.selfPeer = try decodeTailscalePeer(&sub)
            case (8, .lengthDelimited):
                var sub = try reader.readSubReader()
                status.userGroups.append(try decodeTailscaleUserGroup(&sub))
            case (9, .lengthDelimited):
                var sub = try reader.readSubReader()
                status.exitNode = try decodeTailscalePeer(&sub)
            case (10, .varint): status.keyAuth = try reader.readBool()
            case (11, .varint): status.canShareFiles = try reader.readBool()
            case (12, .varint): status.waitingFileCount = try reader.readInt32()
            case (13, .varint): status.receivingFileCount = try reader.readInt32()
            case (14, .varint): status.unreadFileCount = try reader.readInt32()
            default:
                try reader.skipField(wireType: wire)
            }
        }
        return status
    }

    public static func decodeTailscaleUserGroup(_ data: Data) throws -> TailscaleUserGroup {
        try ProtobufReader.decode(data) { try decodeTailscaleUserGroup(&$0) }
    }

    private static func decodeTailscaleUserGroup(_ reader: inout ProtobufReader) throws -> TailscaleUserGroup {
        var group = TailscaleUserGroup()
        while let (field, wire) = try reader.nextField() {
            switch (field, wire) {
            case (1, .varint): group.userID = try reader.readInt64()
            case (2, .lengthDelimited): group.loginName = try reader.readString()
            case (3, .lengthDelimited): group.displayName = try reader.readString()
            case (4, .lengthDelimited): group.profilePicURL = try reader.readString()
            case (5, .lengthDelimited):
                var sub = try reader.readSubReader()
                group.peers.append(try decodeTailscalePeer(&sub))
            default:
                try reader.skipField(wireType: wire)
            }
        }
        return group
    }

    public static func decodeTailscalePeer(_ data: Data) throws -> TailscalePeer {
        try ProtobufReader.decode(data) { try decodeTailscalePeer(&$0) }
    }

    private static func decodeTailscalePeer(_ reader: inout ProtobufReader) throws -> TailscalePeer {
        var peer = TailscalePeer()
        while let (field, wire) = try reader.nextField() {
            switch (field, wire) {
            case (1, .lengthDelimited): peer.hostName = try reader.readString()
            case (2, .lengthDelimited): peer.dnsName = try reader.readString()
            case (3, .lengthDelimited): peer.os = try reader.readString()
            case (4, .lengthDelimited): peer.tailscaleIPs.append(try reader.readString())
            case (5, .varint): peer.online = try reader.readBool()
            case (6, .varint): peer.exitNode = try reader.readBool()
            case (7, .varint): peer.exitNodeOption = try reader.readBool()
            case (8, .varint): peer.active = try reader.readBool()
            case (9, .varint): peer.rxBytes = try reader.readInt64()
            case (10, .varint): peer.txBytes = try reader.readInt64()
            case (11, .varint): peer.keyExpiry = try reader.readInt64()
            case (12, .lengthDelimited): peer.stableID = try reader.readString()
            case (13, .varint): peer.expired = try reader.readBool()
            case (14, .lengthDelimited): peer.sshHostKeys.append(try reader.readString())
            case (15, .varint): peer.shareeNode = try reader.readBool()
            case (16, .varint): peer.lastSeen = try reader.readInt64()
            case (17, .varint): peer.canReceiveFiles = try reader.readBool()
            default:
                try reader.skipField(wireType: wire)
            }
        }
        return peer
    }

    public static func decodeTailscalePingResponse(_ data: Data) throws -> TailscalePingResponse {
        try ProtobufReader.decode(data) { reader in
            var res = TailscalePingResponse()
            while let (field, wire) = try reader.nextField() {
                switch (field, wire) {
                case (1, .fixed64): res.latencyMs = try reader.readDouble()
                case (2, .varint): res.isDirect = try reader.readBool()
                case (3, .lengthDelimited): res.endpoint = try reader.readString()
                case (4, .varint): res.derpRegionID = try reader.readInt32()
                case (5, .lengthDelimited): res.derpRegionCode = try reader.readString()
                case (6, .lengthDelimited): res.error = try reader.readString()
                case (7, .lengthDelimited): res.peerRelay = try reader.readString()
                default:
                    try reader.skipField(wireType: wire)
                }
            }
            return res
        }
    }

    // MARK: - Logs, Warnings & Tools Decoders

    public static func decodeLogBatch(_ data: Data) throws -> DaemonLogBatch {
        try ProtobufReader.decode(data) { reader in
            var batch = DaemonLogBatch()
            while let (field, wire) = try reader.nextField() {
                switch (field, wire) {
                case (1, .lengthDelimited):
                    var sub = try reader.readSubReader()
                    batch.messages.append(try decodeLogMessage(&sub))
                case (2, .varint):
                    batch.reset = try reader.readBool()
                default:
                    try reader.skipField(wireType: wire)
                }
            }
            return batch
        }
    }

    public static func decodeLogMessage(_ data: Data) throws -> DaemonLogMessage {
        try ProtobufReader.decode(data) { try decodeLogMessage(&$0) }
    }

    @inline(__always)
    private static func decodeLogMessage(_ reader: inout ProtobufReader) throws -> DaemonLogMessage {
        var msg = DaemonLogMessage()
        while let (field, wire) = try reader.nextField() {
            switch (field, wire) {
            case (1, .varint):
                let raw = try reader.readInt32()
                msg.level = DaemonLogLevel(rawValue: raw) ?? .info
            case (2, .lengthDelimited):
                msg.message = try reader.readString()
            default:
                try reader.skipField(wireType: wire)
            }
        }
        return msg
    }

    public static func decodeDefaultLogLevel(_ data: Data) throws -> DaemonLogLevel {
        try ProtobufReader.decode(data) { reader in
            var level: DaemonLogLevel = .info
            while let (field, wire) = try reader.nextField() {
                switch (field, wire) {
                case (1, .varint):
                    let raw = try reader.readInt32()
                    level = DaemonLogLevel(rawValue: raw) ?? .info
                default:
                    try reader.skipField(wireType: wire)
                }
            }
            return level
        }
    }

    public static func decodeDeprecatedWarnings(_ data: Data) throws -> [DaemonDeprecatedWarning] {
        try ProtobufReader.decode(data) { reader in
            var warnings: [DaemonDeprecatedWarning] = []
            while let (field, wire) = try reader.nextField() {
                switch (field, wire) {
                case (1, .lengthDelimited):
                    var sub = try reader.readSubReader()
                    warnings.append(try decodeDeprecatedWarning(&sub))
                default:
                    try reader.skipField(wireType: wire)
                }
            }
            return warnings
        }
    }

    public static func decodeDeprecatedWarning(_ data: Data) throws -> DaemonDeprecatedWarning {
        try ProtobufReader.decode(data) { try decodeDeprecatedWarning(&$0) }
    }

    private static func decodeDeprecatedWarning(_ reader: inout ProtobufReader) throws -> DaemonDeprecatedWarning {
        var warning = DaemonDeprecatedWarning()
        while let (field, wire) = try reader.nextField() {
            switch (field, wire) {
            case (1, .lengthDelimited): warning.message = try reader.readString()
            case (2, .varint): warning.impending = try reader.readBool()
            case (3, .lengthDelimited): warning.migrationLink = try reader.readString()
            case (4, .lengthDelimited): warning.description = try reader.readString()
            case (5, .lengthDelimited): warning.deprecatedVersion = try reader.readString()
            case (6, .lengthDelimited): warning.scheduledVersion = try reader.readString()
            default:
                try reader.skipField(wireType: wire)
            }
        }
        return warning
    }

    public static func decodeOutboundList(_ data: Data) throws -> [OutboundGroupItem] {
        try ProtobufReader.decode(data) { reader in
            var outbounds: [OutboundGroupItem] = []
            while let (field, wire) = try reader.nextField() {
                switch (field, wire) {
                case (1, .lengthDelimited):
                    var sub = try reader.readSubReader()
                    outbounds.append(try decodeGroupItem(&sub))
                default:
                    try reader.skipField(wireType: wire)
                }
            }
            return outbounds
        }
    }

    public static func decodeNetworkQualityTestProgress(_ data: Data) throws -> NetworkQualityTestProgress {
        try ProtobufReader.decode(data) { reader in
            var progress = NetworkQualityTestProgress()
            while let (field, wire) = try reader.nextField() {
                switch (field, wire) {
                case (1, .varint): progress.phase = try reader.readInt32()
                case (2, .varint): progress.downloadCapacity = try reader.readInt64()
                case (3, .varint): progress.uploadCapacity = try reader.readInt64()
                case (4, .varint): progress.downloadRPM = try reader.readInt32()
                case (5, .varint): progress.uploadRPM = try reader.readInt32()
                case (6, .varint): progress.idleLatencyMs = try reader.readInt32()
                case (7, .varint): progress.elapsedMs = try reader.readInt64()
                case (8, .varint): progress.isFinal = try reader.readBool()
                case (9, .lengthDelimited): progress.error = try reader.readString()
                case (10, .varint): progress.downloadCapacityAccuracy = try reader.readInt32()
                case (11, .varint): progress.uploadCapacityAccuracy = try reader.readInt32()
                case (12, .varint): progress.downloadRPMAccuracy = try reader.readInt32()
                case (13, .varint): progress.uploadRPMAccuracy = try reader.readInt32()
                default:
                    try reader.skipField(wireType: wire)
                }
            }
            return progress
        }
    }

    public static func decodeSTUNTestProgress(_ data: Data) throws -> STUNTestProgress {
        try ProtobufReader.decode(data) { reader in
            var progress = STUNTestProgress()
            while let (field, wire) = try reader.nextField() {
                switch (field, wire) {
                case (1, .varint): progress.phase = try reader.readInt32()
                case (2, .lengthDelimited): progress.externalAddr = try reader.readString()
                case (3, .varint): progress.latencyMs = try reader.readInt32()
                case (4, .varint): progress.natMapping = try reader.readInt32()
                case (5, .varint): progress.natFiltering = try reader.readInt32()
                case (6, .varint): progress.isFinal = try reader.readBool()
                case (7, .lengthDelimited): progress.error = try reader.readString()
                case (8, .varint): progress.natTypeSupported = try reader.readBool()
                default:
                    try reader.skipField(wireType: wire)
                }
            }
            return progress
        }
    }
}
