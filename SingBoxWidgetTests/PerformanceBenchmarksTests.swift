import Foundation
import XCTest
@testable import SingBoxWidget

final class PerformanceBenchmarksTests: XCTestCase {
    private func makeConnectionEventsPayload(count: Int) -> Data {
        var batch = ProtobufEncoder()
        batch.writeBool(fieldNumber: 2, value: true)
        for i in 0..<count {
            var proc = ProtobufEncoder()
            proc.writeUInt32(fieldNumber: 1, value: UInt32(1000 + i))
            proc.writeInt32(fieldNumber: 2, value: 501)
            proc.writeString(fieldNumber: 3, value: "rick")
            proc.writeString(fieldNumber: 4, value: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")

            var conn = ProtobufEncoder()
            conn.writeString(fieldNumber: 1, value: "conn-\(i)")
            conn.writeString(fieldNumber: 2, value: "mixed-in")
            conn.writeString(fieldNumber: 3, value: "mixed")
            conn.writeInt32(fieldNumber: 4, value: 4)
            conn.writeString(fieldNumber: 5, value: i % 5 == 0 ? "udp" : "tcp")
            conn.writeString(fieldNumber: 6, value: "127.0.0.1:\(40000 + i)")
            conn.writeString(fieldNumber: 7, value: "140.82.114.\(i % 250):443")
            conn.writeString(fieldNumber: 8, value: i % 3 == 0 ? "api.github.com" : "cdn-\(i).example.com")
            conn.writeString(fieldNumber: 9, value: "tls")
            conn.writeInt64(fieldNumber: 12, value: 1_734_000_000_000 + Int64(i * 100))
            conn.writeInt64(fieldNumber: 16, value: Int64(i * 4096))
            conn.writeInt64(fieldNumber: 17, value: Int64(i * 16384))
            conn.writeString(fieldNumber: 18, value: "rule_set=geosite-geolocation-!cn")
            conn.writeString(fieldNumber: 19, value: i % 2 == 0 ? "HK-IEPL-01" : "JP-BGP-02")
            conn.writeString(fieldNumber: 20, value: "vless")
            conn.writeString(fieldNumber: 21, value: "Proxy")
            conn.writeString(fieldNumber: 21, value: "HK-Auto")
            conn.writeString(fieldNumber: 21, value: i % 2 == 0 ? "HK-IEPL-01" : "JP-BGP-02")
            conn.writeMessage(fieldNumber: 22, encodedMessage: proc.data)

            var ev = ProtobufEncoder()
            ev.writeInt32(fieldNumber: 1, value: 0)
            ev.writeString(fieldNumber: 2, value: "conn-\(i)")
            ev.writeMessage(fieldNumber: 3, encodedMessage: conn.data)
            ev.writeInt64(fieldNumber: 4, value: 1024)
            ev.writeInt64(fieldNumber: 5, value: 8192)
            batch.writeMessage(fieldNumber: 1, encodedMessage: ev.data)
        }
        return batch.data
    }

    private func makeColoredLogLines(count: Int) -> [String] {
        (0..<count).map { i in
            "\u{1B}[36m+0800 2026-12-13 09:40:\(String(format: "%02d", i % 60))\u{1B}[0m "
                + "\u{1B}[1;32mINFO\u{1B}[0m "
                + "\u{1B}[35m[\(10000 + i) 12ms]\u{1B}[0m "
                + "inbound/mixed[mixed-in]: outbound/vless[\u{1B}[34mHK-IEPL-01\u{1B}[0m] "
                + "connection to \u{1B}[33mapi.github.com:443\u{1B}[0m"
        }
    }

    private func makeClashConnectionsJSON(count: Int, movingCount: Int, tick: Int) -> Data {
        var json = String()
        json.reserveCapacity(count * 380)
        json.append("{\"uploadTotal\":\(Int64(tick + 1) * 1_000_000),\"downloadTotal\":\(Int64(tick + 1) * 8_000_000),\"connections\":[")
        for i in 0..<count {
            if i > 0 { json.append(",") }
            let isMoving = i < movingCount
            let up = Int64(i * 4096) + (isMoving ? Int64(tick * 2048) : 0)
            let down = Int64(i * 16384) + (isMoving ? Int64(tick * 16384) : 0)
            let net = (i % 5 == 0) ? "udp" : "tcp"
            let host = (i % 3 == 0) ? "api.github.com" : "cdn-\(i).example.com"
            let node = (i % 2 == 0) ? "HK-IEPL-01" : "JP-BGP-02"
            json.append(
                """
                {"id":"conn-\(i)","metadata":{"network":"\(net)","type":"Mixed","sourceIP":"127.0.0.1","destinationIP":"140.82.114.\(i % 250)","sourcePort":"\(40000 + i)","destinationPort":"443","host":"\(host)","process":"Google Chrome","processPath":"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome","inboundName":"mixed-in","inboundUser":"","uid":501},"upload":\(up),"download":\(down),"start":"2026-12-14T10:00:\(String(format: "%02d", i % 60)).123456789+08:00","chains":["\(node)","Proxy"],"rule":"RuleSet","rulePayload":"geosite-geolocation-!cn"}
                """
            )
        }
        json.append("]}")
        return Data(json.utf8)
    }

    private func makeClashProxiesJSON(groupCount: Int, nodeCount: Int) -> Data {
        var json = String()
        json.reserveCapacity(nodeCount * 260 + groupCount * 300)
        json.append("{\"proxies\":{")

        let groupNames = (0..<(groupCount - 1)).map { "Group-\($0)" }
        let nodeNames = (0..<nodeCount).map { "Node-\(String(format: "%03d", $0))" }
        let allGroupsJSON = (groupNames + ["DIRECT"]).map { "\"\($0)\"" }.joined(separator: ",")
        json.append("\"GLOBAL\":{\"name\":\"GLOBAL\",\"type\":\"Selector\",\"now\":\"Group-0\",\"all\":[\(allGroupsJSON)]}")

        let nodesPerGroup = max(1, nodeCount / max(1, groupNames.count))
        for (idx, groupName) in groupNames.enumerated() {
            let start = (idx * nodesPerGroup) % nodeCount
            var slice: [String] = []
            slice.reserveCapacity(min(30, nodeCount))
            for offset in 0..<min(30, nodeCount) {
                slice.append("\"\(nodeNames[(start + offset) % nodeCount])\"")
            }
            let type = (idx % 2 == 0) ? "Selector" : "URLTest"
            json.append(",\"\(groupName)\":{\"name\":\"\(groupName)\",\"type\":\"\(type)\",\"now\":\"\(nodeNames[start])\",\"all\":[\(slice.joined(separator: ","))]}")
        }

        for (i, nodeName) in nodeNames.enumerated() {
            let delay = 20 + (i % 180)
            json.append(
                """
                ,"\(nodeName)":{"name":"\(nodeName)","type":"VLESS","history":[{"time":"2026-12-14T09:50:00.111222333Z","delay":\(delay + 10)},{"time":"2026-12-14T09:55:00.444555666Z","delay":\(delay + 5)},{"time":"2026-12-14T10:00:00.789123456+08:00","delay":\(delay)}]}
                """
            )
        }

        json.append(",\"DIRECT\":{\"name\":\"DIRECT\",\"type\":\"Direct\",\"history\":[]}}}")
        return Data(json.utf8)
    }

    private func measureMs(_ label: String, block: () throws -> Void) rethrows -> Double {
        let start = CFAbsoluteTimeGetCurrent()
        try block()
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
        print(String(format: "[BENCH] %-38s : %8.2f ms", (label as NSString).utf8String!, elapsedMs))
        return elapsedMs
    }

    func testRunPerformanceSuite() throws {
        // 1. Protobuf Decode (300 connections x 100 iterations)
        let connPayload = makeConnectionEventsPayload(count: 300)
        var decodedEventsCount = 0
        _ = try measureMs("1. Protobuf decode 300 conns x 100") {
            for _ in 0..<100 {
                let msg = try StartedServiceCodec.decodeConnectionEvents(connPayload)
                decodedEventsCount += msg.events.count
            }
        }
        XCTAssertEqual(decodedEventsCount, 30_000)

        // 2. gRPC-Web Stream Framing (400 frames burst x 200 iterations, binary + base64)
        let singlePayload = Data(repeating: 0xAB, count: 256)
        let singleFrame = GRPCWebFrameCodec.encodeFrame(singlePayload)
        var burstBinary = Data(capacity: singleFrame.count * 400)
        for _ in 0..<400 { burstBinary.append(singleFrame) }
        let burstBase64 = Data(burstBinary.base64EncodedString().utf8)

        var binaryFrameCount = 0
        _ = try measureMs("2a. gRPC-Web binary 400 frames x 200") {
            for _ in 0..<200 {
                var parser = GRPCWebStreamParser(isBase64Text: false)
                let frames = try parser.append(burstBinary)
                binaryFrameCount += frames.count
            }
        }
        XCTAssertEqual(binaryFrameCount, 80_000)

        var base64FrameCount = 0
        _ = try measureMs("2b. gRPC-Web base64 400 frames x 100") {
            for _ in 0..<100 {
                var parser = GRPCWebStreamParser(isBase64Text: true)
                let frames = try parser.append(burstBase64)
                base64FrameCount += frames.count
            }
        }
        XCTAssertEqual(base64FrameCount, 40_000)

        // 3. ANSI strip + parse + attributedString (1000 lines x 20 iterations)
        let rawLogs = makeColoredLogLines(count: 1000)
        var strippedChars = 0
        _ = measureMs("3a. ANSI strip 1000 lines x 50") {
            for _ in 0..<50 {
                for line in rawLogs {
                    strippedChars += ANSIParser.strip(line).count
                }
            }
        }
        XCTAssertGreaterThan(strippedChars, 0)

        var attrChars = 0
        _ = measureMs("3b. ANSI attributedString 1000 x 10") {
            for _ in 0..<10 {
                for line in rawLogs {
                    attrChars += ANSIParser.attributedString(for: line, highlight: "github", isDark: true).characters.count
                }
            }
        }
        XCTAssertGreaterThan(attrChars, 0)

        // 4. Connection search filter (1000 rows x 200 iterations)
        let rows: [ConnectionRow] = (0..<1000).map { i in
            let net = (i % 4 == 0) ? "udp" : "tcp"
            let dom = (i % 3 == 0) ? "api.github.com" : "cdn-\(i).example.com"
            let out = (i % 2 == 0) ? "HK-IEPL-01" : "JP-BGP-02"
            let conn = DaemonConnection(
                id: "c-\(i)",
                inbound: "mixed-in",
                inboundType: "mixed",
                network: net,
                source: "127.0.0.1:\(30000 + i)",
                destination: "140.82.114.\(i % 250):443",
                domain: dom,
                createdAt: 1_734_000_000_000 + Int64(i),
                rule: "rule_set=geosite-cn",
                outbound: out,
                chainList: ["Proxy", out]
            )
            return ConnectionRow(connection: conn)
        }
        var matchedTotal = 0
        _ = measureMs("4a. Connection search (API) 1k x 200") {
            for _ in 0..<200 {
                for row in rows {
                    if SingBoxFormatters.matchesConnectionSearch(row, query: "network:tcp outbound:hk github") {
                        matchedTotal += 1
                    }
                }
            }
        }
        XCTAssertGreaterThan(matchedTotal, 0)

        var matchedCompiled = 0
        _ = measureMs("4b. CompiledQuery (UI path) 1k x 200") {
            let compiled = CompiledConnectionQuery("network:tcp outbound:hk github")
            for _ in 0..<200 {
                for row in rows {
                    if compiled.matches(row) {
                        matchedCompiled += 1
                    }
                }
            }
        }
        XCTAssertEqual(matchedCompiled, matchedTotal)

        // 5. Formatters (50,000 calls + 5,000 relativeTime)
        var fmtLen = 0
        _ = measureMs("5a. Formatters bytes/speed/rate x 50k") {
            for i in 0..<50_000 {
                let v = Int64(i * 12_345)
                fmtLen += SingBoxFormatters.formatBytes(v).count
                fmtLen += SingBoxFormatters.formatCompactMenuBarSpeed(v).count
                fmtLen += SingBoxFormatters.formatBitrate(v * 8).count
            }
        }
        XCTAssertGreaterThan(fmtLen, 0)

        let now = Date()
        let past = Int64(now.timeIntervalSince1970) - 3600
        var relLen = 0
        _ = measureMs("5b. formatRelativeTime x 5000") {
            for _ in 0..<5000 {
                relLen += SingBoxFormatters.formatRelativeTime(seconds: past, relativeTo: now).count
            }
        }
        XCTAssertGreaterThan(relLen, 0)

        // 6. Clash API hot paths
        let clashInitPayload = makeClashConnectionsJSON(count: 300, movingCount: 15, tick: 0)
        var clashInitEvents = 0
        _ = try measureMs("6a. Clash /connections init 300 x 100") {
            let decoder = JSONDecoder()
            for _ in 0..<100 {
                var diff = ClashConnectionDiffState()
                let res = try diff.decodeAndApply(jsonData: clashInitPayload, decoder: decoder, nowMs: 1_797_242_400_000)
                clashInitEvents += res.batch.events.count
            }
        }
        XCTAssertEqual(clashInitEvents, 30_000)

        let clashDiffTicks: [Data] = (1...200).map { tick in
            makeClashConnectionsJSON(count: 300, movingCount: 15, tick: tick)
        }
        var warmDiff = ClashConnectionDiffState()
        let warmDecoder = JSONDecoder()
        _ = try warmDiff.decodeAndApply(jsonData: clashInitPayload, decoder: warmDecoder, nowMs: 1_797_242_400_000)
        var clashDiffEvents = 0
        _ = try measureMs("6b. Clash /connections diff 300 x 200") {
            for (idx, tickData) in clashDiffTicks.enumerated() {
                let res = try warmDiff.decodeAndApply(
                    jsonData: tickData,
                    decoder: warmDecoder,
                    nowMs: 1_797_242_400_000 + Int64(idx + 1) * 1000
                )
                clashDiffEvents += res.batch.events.count
            }
        }
        XCTAssertEqual(clashDiffEvents, 15 * 200)

        let isoSamples = [
            "2026-12-14T10:00:00.123456789Z",
            "2026-12-14T18:00:00.987654321+08:00",
            "2026-12-14T05:30:00.05-04:30",
            "0001-01-01T00:00:00Z",
        ]
        var isoSum: Int64 = 0
        _ = measureMs("6c. ISO8601 Go nanosec parse x 50k") {
            for i in 0..<50_000 {
                isoSum &+= ClashAPIClient.parseISO8601Milliseconds(isoSamples[i & 3])
            }
        }
        XCTAssertGreaterThan(isoSum, 0)

        let clashProxiesPayload = makeClashProxiesJSON(groupCount: 10, nodeCount: 200)
        var totalGroupsMapped = 0
        _ = try measureMs("6d. Clash /proxies 10g/200n x 200") {
            let decoder = JSONDecoder()
            for _ in 0..<200 {
                let dto = try decoder.decode(ClashProxiesResponseDTO.self, from: clashProxiesPayload)
                let mapped = ClashAPIClient.mapProxiesToGroups(dto.proxies)
                totalGroupsMapped += mapped.groups.count
            }
        }
        XCTAssertEqual(totalGroupsMapped, 2000)
    }
}
