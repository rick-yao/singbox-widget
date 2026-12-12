import Foundation
import XCTest
@testable import SingBoxWidget

final class ProtobufCodecTests: XCTestCase {
    private func hexData(_ hex: String) -> Data {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(hex.count / 2)
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            let byte = UInt8(hex[index..<next], radix: 16)!
            bytes.append(byte)
            index = next
        }
        return Data(bytes)
    }

    // MARK: - Request Encoders Verified Against protoc --encode

    func testRequestEncodersMatchProtocGoldenVectors() {
        XCTAssertEqual(
            StartedServiceCodec.encodeSubscribeStatusRequest(intervalNanoseconds: 1_000_000_000),
            hexData("088094ebdc03")
        )
        XCTAssertEqual(
            StartedServiceCodec.encodeClashMode(mode: "global"),
            hexData("1a06676c6f62616c")
        )
        XCTAssertEqual(
            StartedServiceCodec.encodeURLTestRequest(outboundTag: "Proxy"),
            hexData("0a0550726f7879")
        )
        XCTAssertEqual(
            StartedServiceCodec.encodeSelectOutboundRequest(groupTag: "Proxy", outboundTag: "HK-01"),
            hexData("0a0550726f78791205484b2d3031")
        )
        XCTAssertEqual(
            StartedServiceCodec.encodeSetGroupExpandRequest(groupTag: "Proxy", isExpand: true),
            hexData("0a0550726f78791001")
        )
        XCTAssertEqual(
            StartedServiceCodec.encodeSetGroupExpandRequest(groupTag: "Proxy", isExpand: false),
            hexData("0a0550726f7879")
        )
        XCTAssertEqual(
            StartedServiceCodec.encodeCloseConnectionRequest(id: "conn-123"),
            hexData("0a08636f6e6e2d313233")
        )
    }

    // MARK: - Response Decoders Verified Against protoc --encode

    func testDecodeVersionMatchesProtoc() throws {
        let decoded = try StartedServiceCodec.decodeVersion(hexData("0a06312e31322e301004"))
        XCTAssertEqual(decoded, DaemonVersion(version: "1.12.0", apiVersion: 4))
    }

    func testDecodeServiceStatusMatchesProtoc() throws {
        let decoded = try StartedServiceCodec.decodeServiceStatus(hexData("0802"))
        XCTAssertEqual(decoded, ServiceStatusMessage(status: .started, errorMessage: ""))
    }

    func testDecodeStatusMatchesProtoc() throws {
        let decoded = try StartedServiceCodec.decodeStatus(
            hexData("08808080101040180c200f280130c0c40738bfe8da044080c2d72f4880f28ba809")
        )
        XCTAssertEqual(
            decoded,
            DaemonStatus(
                memory: 33_554_432,
                goroutines: 64,
                connectionsIn: 12,
                connectionsOut: 15,
                trafficAvailable: true,
                uplink: 123_456,
                downlink: 9_876_543,
                uplinkTotal: 100_000_000,
                downlinkTotal: 2_500_000_000
            )
        )
    }

    func testDecodeGroupsMatchesProtoc() throws {
        let decoded = try StartedServiceCodec.decodeGroups(
            hexData(
                "0a510a0550726f7879120873656c6563746f7218012205484b2d3031280132160a05484b2d30311205766c6573731880e2cfaa062055321b0a054a502d303212096879737465726961321881e2cfaa0620d809"
            )
        )
        XCTAssertEqual(decoded.count, 1)
        let group = decoded[0]
        XCTAssertEqual(group.tag, "Proxy")
        XCTAssertEqual(group.type, "selector")
        XCTAssertTrue(group.selectable)
        XCTAssertEqual(group.selected, "HK-01")
        XCTAssertTrue(group.isExpand)
        XCTAssertEqual(group.items.count, 2)
        XCTAssertEqual(
            group.items[0],
            OutboundGroupItem(tag: "HK-01", type: "vless", urlTestTime: 1_700_000_000, urlTestDelay: 85)
        )
        XCTAssertEqual(
            group.items[1],
            OutboundGroupItem(tag: "JP-02", type: "hysteria2", urlTestTime: 1_700_000_001, urlTestDelay: 1240)
        )
    }

    func testDecodeClashModeStatusAndClashModeMatchesProtoc() throws {
        let status = try StartedServiceCodec.decodeClashModeStatus(
            hexData("0a0472756c650a06676c6f62616c0a06646972656374120472756c65")
        )
        XCTAssertEqual(status.modeList, ["rule", "global", "direct"])
        XCTAssertEqual(status.currentMode, "rule")

        let mode = try StartedServiceCodec.decodeClashMode(hexData("1a06676c6f62616c"))
        XCTAssertEqual(mode, "global")
    }

    func testDecodeConnectionEventsMatchesProtoc() throws {
        let hex = "0ab801120263311ab1010a02633112086d697865642d696e1a056d6978656420042a03746370320f3132372e302e302e313a35303030303a0b312e312e312e313a343433420b6578616d706c652e636f6d4a03746c736080cbeecebb32800180048801802092010a67656f736974653d636e9a0105484b2d3031a20105766c657373aa0105484b2d3031aa010550726f7879b2012608922110f5031a047269636b22182f4170706c69636174696f6e732f5361666172692e6170700a0c0801120263312080082880400a0d080212026331309099efcebb321001"
        let batch = try StartedServiceCodec.decodeConnectionEvents(hexData(hex))
        XCTAssertTrue(batch.reset)
        XCTAssertEqual(batch.events.count, 3)

        let evNew = batch.events[0]
        XCTAssertEqual(evNew.type, .new)
        XCTAssertEqual(evNew.id, "c1")
        let conn = try XCTUnwrap(evNew.connection)
        XCTAssertEqual(conn.inbound, "mixed-in")
        XCTAssertEqual(conn.inboundType, "mixed")
        XCTAssertEqual(conn.ipVersion, 4)
        XCTAssertEqual(conn.network, "tcp")
        XCTAssertEqual(conn.source, "127.0.0.1:50000")
        XCTAssertEqual(conn.destination, "1.1.1.1:443")
        XCTAssertEqual(conn.domain, "example.com")
        XCTAssertEqual(conn.protocolName, "tls")
        XCTAssertEqual(conn.createdAt, 1_733_990_000_000)
        XCTAssertEqual(conn.uplinkTotal, 512)
        XCTAssertEqual(conn.downlinkTotal, 4096)
        XCTAssertEqual(conn.rule, "geosite=cn")
        XCTAssertEqual(conn.outbound, "HK-01")
        XCTAssertEqual(conn.outboundType, "vless")
        XCTAssertEqual(conn.chainList, ["HK-01", "Proxy"])
        XCTAssertEqual(conn.displayChain, ["Proxy", "HK-01"])
        XCTAssertEqual(conn.processInfo?.processId, 4242)
        XCTAssertEqual(conn.processInfo?.userId, 501)
        XCTAssertEqual(conn.processInfo?.userName, "rick")
        XCTAssertEqual(conn.processInfo?.processPath, "/Applications/Safari.app")

        let evUpdate = batch.events[1]
        XCTAssertEqual(evUpdate.type, .update)
        XCTAssertEqual(evUpdate.uplinkDelta, 1024)
        XCTAssertEqual(evUpdate.downlinkDelta, 8192)

        let evClosed = batch.events[2]
        XCTAssertEqual(evClosed.type, .closed)
        XCTAssertEqual(evClosed.closedAt, 1_733_990_010_000)
    }

    func testDecodeStartedAtMatchesProtoc() throws {
        let value = try StartedServiceCodec.decodeStartedAt(hexData("08809e8ccabb32"))
        XCTAssertEqual(value, 1_733_980_000_000)
    }

    func testTailscaleRequestsAndResponsesMatchProtoc() throws {
        XCTAssertEqual(
            StartedServiceCodec.encodeTailscalePingRequest(endpointTag: "ts-ep", peerIP: "100.64.0.2"),
            hexData("0a0574732d6570120a3130302e36342e302e32")
        )
        XCTAssertEqual(
            StartedServiceCodec.encodeSetTailscaleExitNodeRequest(endpointTag: "ts-ep", stableID: "node-abc"),
            hexData("0a0574732d657012086e6f64652d616263")
        )
        XCTAssertEqual(
            StartedServiceCodec.encodeTailscaleLogoutRequest(endpointTag: "ts-ep"),
            hexData("0a0574732d6570")
        )

        let ping = try StartedServiceCodec.decodeTailscalePingResponse(
            hexData("09000000000000294010011a0d312e322e332e343a343136343120142a03686b67")
        )
        XCTAssertEqual(ping.latencyMs, 12.5, accuracy: 0.0001)
        XCTAssertTrue(ping.isDirect)
        XCTAssertEqual(ping.endpoint, "1.2.3.4:41641")
        XCTAssertEqual(ping.derpRegionID, 20)
        XCTAssertEqual(ping.derpRegionCode, "hkg")
        XCTAssertEqual(ping.peerRelay, "")

        let endpoints = try StartedServiceCodec.decodeTailscaleStatusUpdate(
            hexData(
                "0adc020a0574732d6570120752756e6e696e671a0752756e6e696e672a0e6578616d706c652e74732e6e6574320f7461696c313233342e74732e6e65743a520a06726f757465721217726f757465722e7461696c313233342e74732e6e65742e1a056c696e7578220a3130302e36342e302e312211666437613a313135633a613165303a3a312801620773656c662d6964428b0108e90712107269636b406578616d706c652e636f6d1a045269636b2a6e0a07686b2d657869741218686b2d657869742e7461696c313233342e74732e6e65742e1a056c696e7578220a3130302e36342e302e32280130013801400148808040508080205880a4a7da066207657869742d696472107373682d6564323535313920414141418001f0aceaba064a3e0a07686b2d657869741218686b2d657869742e7461696c313233342e74732e6e65742e220a3130302e36342e302e322801300138016207657869742d6964"
            )
        )
        XCTAssertEqual(endpoints.count, 1)
        let ep = endpoints[0]
        XCTAssertEqual(ep.endpointTag, "ts-ep")
        XCTAssertTrue(ep.isRunning)
        XCTAssertEqual(ep.networkName, "example.ts.net")
        XCTAssertEqual(ep.selfPeer?.displayName, "router")
        XCTAssertEqual(ep.selfPeer?.ipv4, "100.64.0.1")
        XCTAssertEqual(ep.selfPeer?.ipv6, "fd7a:115c:a1e0::1")
        XCTAssertEqual(ep.exitNode?.stableID, "exit-id")
        XCTAssertEqual(ep.userGroups.count, 1)
        XCTAssertEqual(ep.userGroups[0].headerTitle, "Rick")
        let peer = try XCTUnwrap(ep.userGroups[0].peers.first)
        XCTAssertEqual(peer.displayName, "hk-exit")
        XCTAssertTrue(peer.online)
        XCTAssertTrue(peer.exitNode)
        XCTAssertTrue(peer.exitNodeOption)
        XCTAssertEqual(peer.rxBytes, 1_048_576)
        XCTAssertEqual(peer.txBytes, 524_288)
        XCTAssertEqual(peer.keyExpiry, 1_800_000_000)
        XCTAssertEqual(peer.sshHostKeys, ["ssh-ed25519 AAAA"])
        XCTAssertEqual(peer.lastSeen, 1_733_990_000)
    }

    func testUnknownFieldsAreSkippedSafely() throws {
        // Build a Version message containing unknown fields (varint, fixed64, lengthDelimited, fixed32)
        var encoder = ProtobufEncoder()
        encoder.writeString(fieldNumber: 1, value: "2.0.0")
        encoder.writeInt32(fieldNumber: 99, value: 777) // unknown varint
        encoder.writeTag(fieldNumber: 100, wireType: .fixed64)
        // append 8 dummy bytes
        var raw = encoder.data
        raw.append(contentsOf: [1, 2, 3, 4, 5, 6, 7, 8])
        var enc2 = ProtobufEncoder()
        enc2.writeString(fieldNumber: 101, value: "future-field")
        enc2.writeTag(fieldNumber: 102, wireType: .fixed32)
        raw.append(enc2.data)
        raw.append(contentsOf: [9, 10, 11, 12])
        var enc3 = ProtobufEncoder()
        enc3.writeInt32(fieldNumber: 2, value: 9)
        raw.append(enc3.data)

        let version = try StartedServiceCodec.decodeVersion(raw)
        XCTAssertEqual(version, DaemonVersion(version: "2.0.0", apiVersion: 9))
    }
}
