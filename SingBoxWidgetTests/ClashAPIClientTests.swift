import CryptoKit
import Foundation
import Network
import XCTest
@testable import SingBoxWidget

final class ClashAPIClientTests: XCTestCase {
    func testServerConfigAPIModeBackwardCompatibility() throws {
        // Legacy JSON without apiMode defaults to .auto
        let legacyJSON = Data("""
        { "id": "legacy-1", "name": "Legacy", "url": "192.168.1.2:9090", "secret": "k1" }
        """.utf8)
        let decodedLegacy = try JSONDecoder().decode(ServerConfig.self, from: legacyJSON)
        XCTAssertEqual(decodedLegacy.apiMode, .auto)

        // Alias decoding (e.g. clash_api / grpc)
        let aliasClashJSON = Data("""
        { "id": "c1", "url": "192.168.1.3:9090", "apiMode": "clash_api" }
        """.utf8)
        XCTAssertEqual(try JSONDecoder().decode(ServerConfig.self, from: aliasClashJSON).apiMode, .clash)

        let aliasNativeJSON = Data("""
        { "id": "n1", "url": "192.168.1.4:9090", "apiMode": "grpc" }
        """.utf8)
        XCTAssertEqual(try JSONDecoder().decode(ServerConfig.self, from: aliasNativeJSON).apiMode, .singbox)

        // Round-trip all explicit modes
        for mode in ServerAPIMode.allCases {
            let original = ServerConfig(id: "id-\(mode.rawValue)", name: "Test", url: "127.0.0.1:9090", secret: "s", allowInsecureTLS: true, apiMode: mode)
            let data = try JSONEncoder().encode(original)
            let roundTripped = try JSONDecoder().decode(ServerConfig.self, from: data)
            XCTAssertEqual(roundTripped, original)
        }
    }

    func testClashAPIClientRESTAndWebSocketStreams() async throws {
        let mock = try MockClashAPIServer(expectedSecret: "clash-secret")
        defer { mock.stop() }

        let server = ServerConfig(
            name: "LocalClash",
            url: "127.0.0.1:\(mock.port)",
            secret: "clash-secret",
            apiMode: .clash
        )
        let client = ClashAPIClient(server: server)
        defer { client.invalidate() }

        // 1. Version normalization ("sing-box 1.11.4" -> "1.11.4", "sing-box v1.14.9" -> "1.14.9")
        let version = try await client.getVersion(timeout: 5)
        XCTAssertEqual(version.version, "1.11.4")
        XCTAssertEqual(ClashAPIClient.normalizeVersionString("sing-box v1.14.9"), "1.14.9")
        XCTAssertEqual(ClashAPIClient.normalizeVersionString("v1.18.10"), "1.18.10")

        // 2. Clash mode GET + PATCH
        let modeStatus = try await client.getClashModeStatus(timeout: 5)
        XCTAssertEqual(modeStatus.currentMode, "rule")
        XCTAssertEqual(modeStatus.modeList, ["rule", "global", "direct"])

        try await client.setClashMode("global")
        let updatedMode = try await client.getClashModeStatus(timeout: 5)
        XCTAssertEqual(updatedMode.currentMode, "global")

        // 3. Groups subscribe + selectOutbound + urlTest
        var fetchedGroups: [OutboundGroup] = []
        for try await groups in client.subscribeGroups() {
            fetchedGroups = groups
            break
        }
        XCTAssertEqual(fetchedGroups.map(\.tag), ["Proxy", "Auto", "GLOBAL"])
        let proxyGroup = try XCTUnwrap(fetchedGroups.first { $0.tag == "Proxy" })
        XCTAssertTrue(proxyGroup.selectable)
        XCTAssertEqual(proxyGroup.selected, "HK-01")
        XCTAssertEqual(proxyGroup.items.count, 2)
        XCTAssertEqual(proxyGroup.items[0].urlTestDelay, 42)

        try await client.selectOutbound(groupTag: "Proxy", outboundTag: "JP-01")
        try await client.urlTest(outboundTag: "Proxy")

        var refreshedGroups: [OutboundGroup] = []
        for try await groups in client.subscribeGroups() {
            refreshedGroups = groups
            break
        }
        XCTAssertEqual(refreshedGroups.first(where: { $0.tag == "Proxy" })?.selected, "JP-01")
        XCTAssertEqual(refreshedGroups.first(where: { $0.tag == "Proxy" })?.items.first(where: { $0.tag == "JP-01" })?.urlTestDelay, 88)

        // 4. WebSocket /traffic + /memory + /connections summary in subscribeStatus
        var receivedStatuses: [DaemonStatus] = []
        for try await st in client.subscribeStatus() {
            receivedStatuses.append(st)
            if receivedStatuses.count >= 2 {
                break
            }
        }
        XCTAssertEqual(receivedStatuses.count, 2)
        XCTAssertTrue(receivedStatuses[0].trafficAvailable)
        XCTAssertEqual(receivedStatuses[0].uplink, 2048)
        XCTAssertEqual(receivedStatuses[0].downlink, 16384)
        XCTAssertEqual(receivedStatuses[1].uplink, 4096)

        // 5. WebSocket /connections snapshot diffing (.new -> .update -> .closed)
        var batches: [ConnectionEventsMessage] = []
        for try await batch in client.subscribeConnections() {
            batches.append(batch)
            if batches.count >= 3 {
                break
            }
        }
        XCTAssertEqual(batches.count, 3)
        XCTAssertTrue(batches[0].reset)
        XCTAssertEqual(batches[0].events.count, 1)
        XCTAssertEqual(batches[0].events[0].type, .new)
        XCTAssertEqual(batches[0].events[0].connection?.domain, "github.com")
        XCTAssertEqual(batches[0].events[0].connection?.displayChain, ["Proxy", "HK-01"])
        XCTAssertEqual(batches[0].events[0].connection?.source, "192.168.1.10:52341")

        XCTAssertFalse(batches[1].reset)
        XCTAssertEqual(batches[1].events.count, 1)
        XCTAssertEqual(batches[1].events[0].type, .update)
        XCTAssertEqual(batches[1].events[0].uplinkDelta, 500)
        XCTAssertEqual(batches[1].events[0].downlinkDelta, 1500)

        XCTAssertEqual(batches[2].events.count, 1)
        XCTAssertEqual(batches[2].events[0].type, .closed)
        XCTAssertEqual(batches[2].events[0].id, "conn-1")

        // 6. Close single & all connections + GET /rules
        try await client.closeConnection(id: "conn-1")
        try await client.closeAllConnections()
        XCTAssertEqual(mock.closedConnectionIds, ["conn-1", "*"])

        let rules = try await client.getRules(timeout: 5)
        XCTAssertEqual(rules.count, 4)
        XCTAssertTrue(rules[0].isProtocolActionOnly)
        XCTAssertTrue(rules[1].isProtocolActionOnly)
        XCTAssertFalse(rules[2].isProtocolActionOnly)
        XCTAssertEqual(rules[2].proxy, "route(CN)")

        // 7. WebSocket /logs
        var logBatches: [DaemonLogBatch] = []
        for try await batch in client.subscribeLog(level: .debug) {
            logBatches.append(batch)
            if logBatches.count >= 2 {
                break
            }
        }
        XCTAssertEqual(logBatches.count, 2)
        XCTAssertEqual(logBatches[0].messages.first?.level, .info)
        XCTAssertTrue(logBatches[0].messages.first?.message.contains("clash log ready") == true)
        XCTAssertEqual(logBatches[1].messages.first?.level, .warn)

        // 8. Wrong secret -> HTTP 401 terminal auth error
        let badServer = ServerConfig(name: "Bad", url: "127.0.0.1:\(mock.port)", secret: "wrong", apiMode: .clash)
        do {
            _ = try await ClashAPIClient.probeVersion(server: badServer, timeoutSeconds: 5)
            XCTFail("Expected HTTP 401 error")
        } catch let err as GRPCWebError {
            XCTAssertEqual(err.grpcCode, .unauthenticated)
            XCTAssertTrue(err.isTerminal)
        }
    }

    func testBackendDetectorAutoModeSelectsClashAndSingBoxAndRejectsHTMLFallback() async throws {
        // A. Auto-detect Clash API server
        let clashMock = try MockClashAPIServer(expectedSecret: "secret-a")
        defer { clashMock.stop() }

        let autoClashServer = ServerConfig(
            name: "AutoClash",
            url: "127.0.0.1:\(clashMock.port)",
            secret: "secret-a",
            apiMode: .auto
        )
        let clashResult = try await BackendDetector.testConnection(server: autoClashServer, timeoutSeconds: 5)
        XCTAssertEqual(clashResult.resolvedMode, .clash)
        XCTAssertEqual(clashResult.version.version, "1.11.4")
        XCTAssertEqual(clashResult.status.status, .started)

        // B. Auto-detect sing-box native server EVEN WHEN GET /version returns 200 text/html SPA fallback!
        let nativeWithHTMLMock = try MockNativeWithHTMLFallbackServer(expectedSecret: "secret-b")
        defer { nativeWithHTMLMock.stop() }

        let autoNativeServer = ServerConfig(
            name: "AutoNative",
            url: "127.0.0.1:\(nativeWithHTMLMock.port)",
            secret: "secret-b",
            apiMode: .auto
        )
        let nativeResult = try await BackendDetector.testConnection(server: autoNativeServer, timeoutSeconds: 5)
        XCTAssertEqual(nativeResult.resolvedMode, .singbox)
        XCTAssertEqual(nativeResult.version.version, "1.12.0")
        XCTAssertEqual(nativeResult.status.status, .started)

        // C. Auto-detect with wrong secret on Clash surfaces terminal auth error
        let badAuthAuto = ServerConfig(
            name: "BadAuthAuto",
            url: "127.0.0.1:\(clashMock.port)",
            secret: "wrong-secret",
            apiMode: .auto
        )
        do {
            _ = try await BackendDetector.testConnection(server: badAuthAuto, timeoutSeconds: 5)
            XCTFail("Expected auth error")
        } catch let err as GRPCWebError {
            XCTAssertEqual(err.grpcCode, .unauthenticated)
            XCTAssertTrue(err.isTerminal)
        }
    }

    @MainActor
    func testAppStateHidesUnsupportedTabsInClashMode() {
        let suiteName = "com.rick.singbox-widget.tests.clash.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("servers-clash-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempFile) }

        let appState = AppState(store: ServerStore(fileURL: tempFile), defaults: defaults)
        defer { appState.shutdown() }

        let nativeServer = ServerConfig(id: "s-native", name: "Native", url: "127.0.0.1:1", apiMode: .singbox)
        let clashServer = ServerConfig(id: "s-clash", name: "Clash", url: "127.0.0.1:2", apiMode: .clash)

        appState.upsertServer(nativeServer, makeActiveIfFirst: true)
        XCTAssertEqual(appState.activeResolvedAPIMode, .singbox)
        XCTAssertEqual(appState.availableTabs, PopoverTab.allCases)

        appState.selectedTab = .tailscale
        XCTAssertEqual(appState.selectedTab, .tailscale)

        // Switching to Clash hides .tools and .tailscale and resets selectedTab to .overview
        appState.upsertServer(clashServer, makeActiveIfFirst: false)
        appState.selectServer(id: clashServer.id)
        XCTAssertEqual(appState.activeResolvedAPIMode, .clash)
        XCTAssertEqual(appState.availableTabs, [.overview, .groups, .connections, .logs])
        XCTAssertEqual(appState.selectedTab, .overview)

        // Switching back to native restores all 6 tabs
        appState.selectServer(id: nativeServer.id)
        XCTAssertEqual(appState.activeResolvedAPIMode, .singbox)
        XCTAssertEqual(appState.availableTabs, PopoverTab.allCases)
    }

    func testISO8601FastParserMatchesFoundationAcrossTimezonesAndZeroTime() throws {
        let fracFormatter = ISO8601DateFormatter()
        fracFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plainFormatter = ISO8601DateFormatter()
        plainFormatter.formatOptions = [.withInternetDateTime]

        let cases: [(raw: String, normalizedForFoundation: String)] = [
            ("2026-12-14T10:00:00Z", "2026-12-14T10:00:00Z"),
            ("2026-12-14t10:00:00z", "2026-12-14T10:00:00Z"),
            ("2026-12-14T10:00:00.5Z", "2026-12-14T10:00:00.500Z"),
            ("2026-12-14T10:00:00.05Z", "2026-12-14T10:00:00.050Z"),
            ("2026-12-14T10:00:00.123456789Z", "2026-12-14T10:00:00.123Z"),
            ("2026-12-14T18:00:00.987654321+08:00", "2026-12-14T18:00:00.987+08:00"),
            ("2026-12-14T05:30:00.004999-04:30", "2026-12-14T05:30:00.004-04:30"),
            ("2024-02-29T23:59:59.999999999Z", "2024-02-29T23:59:59.999Z"),
            ("1970-01-01T00:00:00Z", "1970-01-01T00:00:00Z"),
        ]

        for sample in cases {
            let expectedDate = fracFormatter.date(from: sample.normalizedForFoundation)
                ?? plainFormatter.date(from: sample.normalizedForFoundation)
            let date = try XCTUnwrap(expectedDate, "Foundation failed for \(sample.raw)")
            let expectedMs = Int64((date.timeIntervalSince1970 * 1000.0).rounded())
            let expectedSec = Int64(date.timeIntervalSince1970.rounded())

            XCTAssertEqual(
                ClashAPIClient.parseISO8601Milliseconds(sample.raw),
                expectedMs,
                "Milliseconds mismatch for \(sample.raw)"
            )
            XCTAssertEqual(
                ClashAPIClient.parseISO8601Seconds(sample.raw),
                expectedSec,
                "Seconds mismatch for \(sample.raw)"
            )
        }

        // Go zero time and pre-epoch timestamps clamp to 0 / nil cleanly.
        XCTAssertEqual(ClashAPIClient.parseISO8601Milliseconds("0001-01-01T00:00:00Z"), 0)
        XCTAssertNil(ClashAPIClient.parseISO8601Seconds("0001-01-01T00:00:00Z"))
        XCTAssertEqual(ClashAPIClient.parseISO8601Milliseconds("1969-12-31T23:59:59Z"), 0)
        XCTAssertNil(ClashAPIClient.parseISO8601Seconds("1969-12-31T23:59:59Z"))

        // Empty / invalid inputs return 0 / nil.
        XCTAssertEqual(ClashAPIClient.parseISO8601Milliseconds(nil), 0)
        XCTAssertEqual(ClashAPIClient.parseISO8601Milliseconds(""), 0)
        XCTAssertEqual(ClashAPIClient.parseISO8601Milliseconds("not-a-timestamp"), 0)
        XCTAssertNil(ClashAPIClient.parseISO8601Seconds("not-a-timestamp"))
    }

    func testConnectionDiffSuppressesRepeatedIdleUpdatesAfterZeroing() throws {
        var diff = ClashConnectionDiffState()
        let decoder = JSONDecoder()

        func payloadJSON(_ connections: [(id: String, up: Int64, down: Int64, host: String)]) -> Data {
            let items = connections.map { c in
                """
                {"id":"\(c.id)","metadata":{"network":"tcp","type":"Mixed","sourceIP":"127.0.0.1","destinationIP":"1.1.1.1","sourcePort":"50000","destinationPort":"443","host":"\(c.host)","inboundName":"mixed-in"},"upload":\(c.up),"download":\(c.down),"start":"2026-12-14T10:00:00.123456789Z","chains":["HK-01","Proxy"],"rule":"Domain","rulePayload":"\(c.host)"}
                """
            }.joined(separator: ",")
            return Data("{\"uploadTotal\":1000,\"downloadTotal\":2000,\"connections\":[\(items)]}".utf8)
        }

        // Tick 1: initial snapshot -> 2 .new events, reset = true
        let tick1 = try diff.decodeAndApply(
            jsonData: payloadJSON([("c1", 100, 200, "a.example"), ("c2", 50, 50, "b.example")]),
            decoder: decoder,
            nowMs: 1_797_242_400_000
        )
        XCTAssertTrue(tick1.batch.reset)
        XCTAssertEqual(tick1.batch.events.count, 2)
        XCTAssertEqual(tick1.activeCount, 2)

        // Tick 2: c1 moves, c2 stays idle -> only c1 emits .update
        let tick2 = try diff.decodeAndApply(
            jsonData: payloadJSON([("c1", 250, 500, "a.example"), ("c2", 50, 50, "b.example")]),
            decoder: decoder,
            nowMs: 1_797_242_401_000
        )
        XCTAssertFalse(tick2.batch.reset)
        XCTAssertEqual(tick2.batch.events.count, 1)
        XCTAssertEqual(tick2.batch.events[0].type, .update)
        XCTAssertEqual(tick2.batch.events[0].id, "c1")
        XCTAssertEqual(tick2.batch.events[0].uplinkDelta, 150)
        XCTAssertEqual(tick2.batch.events[0].downlinkDelta, 300)

        // Tick 3: c1 stops moving, c2 still idle -> single zeroing .update(0, 0) for c1
        let tick3 = try diff.decodeAndApply(
            jsonData: payloadJSON([("c1", 250, 500, "a.example"), ("c2", 50, 50, "b.example")]),
            decoder: decoder,
            nowMs: 1_797_242_402_000
        )
        XCTAssertEqual(tick3.batch.events.count, 1)
        XCTAssertEqual(tick3.batch.events[0].type, .update)
        XCTAssertEqual(tick3.batch.events[0].id, "c1")
        XCTAssertEqual(tick3.batch.events[0].uplinkDelta, 0)
        XCTAssertEqual(tick3.batch.events[0].downlinkDelta, 0)

        // Tick 4: both remain idle -> 0 events emitted (idle churn suppressed)
        let tick4 = try diff.decodeAndApply(
            jsonData: payloadJSON([("c1", 250, 500, "a.example"), ("c2", 50, 50, "b.example")]),
            decoder: decoder,
            nowMs: 1_797_242_403_000
        )
        XCTAssertTrue(tick4.batch.events.isEmpty)

        // Tick 5: c3 opens (metadata must be fully decoded!), c2 closes
        let tick5 = try diff.decodeAndApply(
            jsonData: payloadJSON([("c1", 250, 500, "a.example"), ("c3", 10, 20, "new.example")]),
            decoder: decoder,
            nowMs: 1_797_242_404_000
        )
        XCTAssertEqual(tick5.batch.events.count, 2)
        let newEv = try XCTUnwrap(tick5.batch.events.first { $0.type == .new })
        XCTAssertEqual(newEv.id, "c3")
        XCTAssertEqual(newEv.connection?.domain, "new.example")
        XCTAssertEqual(newEv.connection?.displayChain, ["Proxy", "HK-01"])
        let closedEv = try XCTUnwrap(tick5.batch.events.first { $0.type == .closed })
        XCTAssertEqual(closedEv.id, "c2")
        XCTAssertEqual(closedEv.closedAt, 1_797_242_404_000)
    }

    @MainActor
    func testLanguageAdaptivePanelWidthAndProportionalSizing() {
        XCTAssertEqual(PopoverRootView.panelWidth(for: .zhHans), 424)
        XCTAssertEqual(PopoverRootView.panelWidth(for: .english), 464)
        XCTAssertEqual(PopoverRootView.panelHeight, 564)
        XCTAssertEqual(PopoverRootView.panelSize(for: .zhHans), NSSize(width: 424, height: 564))
        XCTAssertEqual(PopoverRootView.panelSize(for: .english), NSSize(width: 464, height: 564))
    }

    func testConnectionRuleGroupingMatchesSingBoxAndClashRulesAndSearch() {
        let configured: [DaemonRoutingRule] = [
            DaemonRoutingRule(id: "r0", type: "default", payload: "", proxy: "sniff", orderIndex: 0),
            DaemonRoutingRule(id: "r1", type: "default", payload: "protocol=dns", proxy: "hijack-dns", orderIndex: 1),
            DaemonRoutingRule(id: "r2", type: "default", payload: "rule_set=[geosite-cn geoip-cn]", proxy: "route(CN)", orderIndex: 2),
            DaemonRoutingRule(id: "r3", type: "DomainSuffix", payload: "apple.com", proxy: "Apple", orderIndex: 3),
            DaemonRoutingRule(id: "r4", type: "default", payload: "rule_set=nikke", proxy: "route(NIKKE)", orderIndex: 4),
        ]

        let connCN = ConnectionRow(
            connection: DaemonConnection(
                id: "c-cn",
                network: "tcp",
                domain: "bilibili.com",
                createdAt: 1000,
                rule: "rule_set=[geosite-cn geoip-cn] => route(CN)",
                outbound: "direct"
            ),
            uplinkRate: 100,
            downlinkRate: 900
        )
        let connApple = ConnectionRow(
            connection: DaemonConnection(
                id: "c-apple",
                network: "tcp",
                domain: "itunes.apple.com",
                createdAt: 2000,
                rule: "DomainSuffix=apple.com",
                outbound: "Apple"
            ),
            uplinkRate: 50,
            downlinkRate: 150
        )
        let connFinal = ConnectionRow(
            connection: DaemonConnection(
                id: "c-final",
                network: "tcp",
                domain: "github.com",
                createdAt: 3000,
                rule: "final",
                outbound: "Final"
            ),
            uplinkRate: 200,
            downlinkRate: 2000
        )
        let connClosed = ConnectionRow(
            connection: DaemonConnection(
                id: "c-closed",
                network: "tcp",
                domain: "closed.example.com",
                createdAt: 500,
                rule: "rule_set=nikke => route(NIKKE)",
                outbound: "NIKKE"
            ),
            closedAt: 900
        )
        let map = ["c-cn": connCN, "c-apple": connApple, "c-final": connFinal, "c-closed": connClosed]

        // 1. Clash API mode: protocol-action rules filtered, active rules first (sorted by traffic), then 0-hit rules
        let groups = ConnectionRuleGroup.buildGroups(
            connections: map.values,
            configuredRules: configured,
            searchText: "",
            sortMode: .traffic
        )
        XCTAssertEqual(groups.count, 4) // r2, r3, r4, + dynamic final (r0/r1 filtered out)
        XCTAssertEqual(groups[0].targetLabel, "Final")
        XCTAssertEqual(groups[0].activeCount, 1)
        XCTAssertEqual(groups[1].conditionTitle, "rule_set=[geosite-cn geoip-cn]")
        XCTAssertEqual(groups[1].targetLabel, "CN")
        XCTAssertEqual(groups[1].activeCount, 1)
        XCTAssertEqual(groups[2].targetLabel, "Apple")
        XCTAssertEqual(groups[2].activeCount, 1)
        // 0-hit rule (closed connection excluded)
        XCTAssertEqual(groups[3].targetLabel, "NIKKE")
        XCTAssertEqual(groups[3].activeCount, 0)

        // 2. Search matches either rule name or connection domain
        let searchByRule = ConnectionRuleGroup.buildGroups(
            connections: map.values,
            configuredRules: configured,
            searchText: "nikke",
            sortMode: .date
        )
        XCTAssertEqual(searchByRule.map(\.targetLabel), ["NIKKE"])

        let searchByDomain = ConnectionRuleGroup.buildGroups(
            connections: map.values,
            configuredRules: configured,
            searchText: "github.com",
            sortMode: .date
        )
        XCTAssertEqual(searchByDomain.count, 1)
        XCTAssertEqual(searchByDomain[0].rows.map(\.id), ["c-final"])

        // 3. Native mode (no configuredRules): groups only active connections by matched rule
        let nativeGroups = ConnectionRuleGroup.buildGroups(
            connections: map.values,
            configuredRules: [],
            searchText: "",
            sortMode: .date
        )
        XCTAssertEqual(nativeGroups.count, 3)
        XCTAssertFalse(nativeGroups.contains { $0.rows.contains { $0.id == "c-closed" } })
    }
}

// MARK: - Localhost Mock Clash API Server (REST + RFC 6455 WebSocket)

private final class MockClashAPIServer: @unchecked Sendable {
    private(set) var port: UInt16 = 0
    private let listener: NWListener
    private let queue = DispatchQueue(label: "com.rick.singbox-widget.mock-clash")
    private let expectedSecret: String

    private var currentMode: String = "rule"
    private var selectedProxy: String = "HK-01"
    private var jpDelay: Int = 0
    private(set) var closedConnectionIds: [String] = []

    init(expectedSecret: String) throws {
        self.expectedSecret = expectedSecret
        let listener = try NWListener(using: .tcp, on: .any)
        self.listener = listener

        let readySem = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { state in
            if case .ready = state {
                readySem.signal()
            }
        }
        listener.newConnectionHandler = { [weak self] conn in
            self?.handleConnection(conn)
        }
        listener.start(queue: queue)
        readySem.wait()
        self.port = listener.port?.rawValue ?? 0
    }

    func stop() {
        listener.cancel()
    }

    private func handleConnection(_ conn: NWConnection) {
        conn.start(queue: queue)
        receiveFullRequest(conn, accumulated: Data())
    }

    private func receiveFullRequest(_ conn: NWConnection, accumulated: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 32768) { [weak self] data, _, isComplete, _ in
            guard let self else {
                conn.cancel()
                return
            }
            var buffer = accumulated
            if let data {
                buffer.append(data)
            }
            guard !buffer.isEmpty else {
                conn.cancel()
                return
            }

            let sepData = Data("\r\n\r\n".utf8)
            guard let sepRange = buffer.range(of: sepData) else {
                if isComplete {
                    conn.cancel()
                } else {
                    self.receiveFullRequest(conn, accumulated: buffer)
                }
                return
            }

            let headerData = buffer[..<sepRange.lowerBound]
            let bodyData = buffer[sepRange.upperBound...]
            guard let headerStr = String(data: headerData, encoding: .utf8) else {
                conn.cancel()
                return
            }
            let headerLines = headerStr.components(separatedBy: "\r\n")
            var headers: [String: String] = [:]
            for line in headerLines.dropFirst() {
                if let sep = line.firstIndex(of: ":") {
                    let key = line[..<sep].trimmingCharacters(in: .whitespaces).lowercased()
                    let val = line[line.index(after: sep)...].trimmingCharacters(in: .whitespaces)
                    headers[key] = val
                }
            }
            let expectedBodyLen = Int(headers["content-length"] ?? "0") ?? 0
            if bodyData.count < expectedBodyLen && !isComplete {
                self.receiveFullRequest(conn, accumulated: buffer)
                return
            }

            let bodyText = String(data: bodyData, encoding: .utf8) ?? ""
            let reqParts = (headerLines.first ?? "").split(separator: " ")
            let method = reqParts.count >= 1 ? String(reqParts[0]) : "GET"
            let rawPath = reqParts.count >= 2 ? String(reqParts[1]) : "/"

            let pathOnly: String
            var queryMap: [String: String] = [:]
            if let qIdx = rawPath.firstIndex(of: "?") {
                pathOnly = String(rawPath[..<qIdx])
                let qStr = String(rawPath[rawPath.index(after: qIdx)...])
                for pair in qStr.split(separator: "&") {
                    let kv = pair.split(separator: "=", maxSplits: 1)
                    if kv.count == 2 {
                        queryMap[String(kv[0])] = String(kv[1]).removingPercentEncoding ?? String(kv[1])
                    }
                }
            } else {
                pathOnly = rawPath
            }

            let authOK = headers["authorization"] == "Bearer \(expectedSecret)"
                || queryMap["token"] == expectedSecret
            guard authOK else {
                self.sendHTTP(conn, status: "401 Unauthorized", body: #"{"message":"Unauthorized"}"#)
                return
            }

            // WebSocket upgrade check
            if headers["upgrade"]?.lowercased() == "websocket", let wsKey = headers["sec-websocket-key"] {
                self.handleWebSocket(conn, path: pathOnly, wsKey: wsKey)
                return
            }

            switch (method, pathOnly) {
            case ("GET", "/version"):
                self.sendHTTP(conn, status: "200 OK", body: #"{"version":"sing-box 1.11.4","meta":true}"#)

            case ("GET", "/configs"):
                self.sendHTTP(
                    conn,
                    status: "200 OK",
                    body: #"{"mode":"\#(self.currentMode)","mode-list":["rule","global","direct"],"log-level":"info"}"#
                )

            case ("PATCH", "/configs"):
                if let bData = bodyText.data(using: .utf8),
                   let obj = try? JSONDecoder().decode([String: String].self, from: bData),
                   let newMode = obj["mode"] {
                    self.currentMode = newMode
                }
                self.sendHTTP(conn, status: "204 No Content", body: "")

            case ("GET", "/proxies"):
                let json = """
                {
                  "proxies": {
                    "GLOBAL": {"name":"GLOBAL","type":"Selector","now":"Proxy","all":["Proxy","Auto","DIRECT"]},
                    "Proxy": {"name":"Proxy","type":"Selector","now":"\(self.selectedProxy)","all":["HK-01","JP-01"]},
                    "Auto": {"name":"Auto","type":"URLTest","now":"HK-01","all":["HK-01","JP-01"]},
                    "HK-01": {"name":"HK-01","type":"VLESS","history":[{"time":"2026-12-14T10:00:00.123456789Z","delay":42}]},
                    "JP-01": {"name":"JP-01","type":"Trojan","history":[{"time":"2026-12-14T10:00:00.123456789Z","delay":\(self.jpDelay)}]},
                    "DIRECT": {"name":"DIRECT","type":"Direct","history":[]}
                  }
                }
                """
                self.sendHTTP(conn, status: "200 OK", body: json)

            case ("PUT", "/proxies/Proxy"):
                if let bData = bodyText.data(using: .utf8),
                   let obj = try? JSONDecoder().decode([String: String].self, from: bData),
                   let name = obj["name"] {
                    self.selectedProxy = name
                }
                self.sendHTTP(conn, status: "204 No Content", body: "")

            case ("GET", "/group/Proxy/delay"):
                self.jpDelay = 88
                self.sendHTTP(conn, status: "200 OK", body: #"{"HK-01":42,"JP-01":88}"#)

            case ("GET", "/connections"):
                self.sendHTTP(conn, status: "200 OK", body: #"{"uploadTotal":10000,"downloadTotal":50000,"connections":[{"id":"conn-1"}]}"#)

            case ("GET", "/rules"):
                self.sendHTTP(
                    conn,
                    status: "200 OK",
                    body: #"{"rules":[{"type":"default","payload":"","proxy":"sniff"},{"type":"default","payload":"protocol=dns","proxy":"hijack-dns"},{"type":"default","payload":"rule_set=[geosite-cn geoip-cn]","proxy":"route(CN)"},{"type":"default","payload":"rule_set=nikke","proxy":"route(NIKKE)"}]}"#
                )

            case ("DELETE", "/connections/conn-1"):
                self.closedConnectionIds.append("conn-1")
                self.sendHTTP(conn, status: "204 No Content", body: "")

            case ("DELETE", "/connections"):
                self.closedConnectionIds.append("*")
                self.sendHTTP(conn, status: "204 No Content", body: "")

            default:
                self.sendHTTP(conn, status: "404 Not Found", body: #"{"message":"not found"}"#)
            }
        }
    }

    private func sendHTTP(_ conn: NWConnection, status: String, body: String) {
        let bodyData = Data(body.utf8)
        let header = "HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n"
        var response = Data(header.utf8)
        response.append(bodyData)
        conn.send(content: response, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    private func handleWebSocket(_ conn: NWConnection, path: String, wsKey: String) {
        let magic = wsKey + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
        let digest = Insecure.SHA1.hash(data: Data(magic.utf8))
        let accept = Data(digest).base64EncodedString()

        let handshake = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: \(accept)\r\n\r\n"
        var out = Data(handshake.utf8)

        let frames: [String]
        switch path {
        case "/traffic":
            frames = [
                #"{"up":2048,"down":16384}"#,
                #"{"up":4096,"down":32768}"#,
            ]
        case "/memory":
            frames = [
                #"{"inuse":25165824,"oslimit":0}"#,
            ]
        case "/connections":
            frames = [
                #"{"uploadTotal":1000,"downloadTotal":2000,"connections":[{"id":"conn-1","metadata":{"network":"tcp","type":"Mixed","sourceIP":"192.168.1.10","destinationIP":"140.82.114.4","sourcePort":"52341","destinationPort":"443","host":"github.com","processPath":"/usr/bin/curl"},"upload":1000,"download":2000,"start":"2026-12-14T10:00:00.123456789Z","chains":["HK-01","Proxy"],"rule":"DomainSuffix","rulePayload":"github.com"}]}"#,
                #"{"uploadTotal":1500,"downloadTotal":3500,"connections":[{"id":"conn-1","metadata":{"network":"tcp","type":"Mixed","sourceIP":"192.168.1.10","destinationIP":"140.82.114.4","sourcePort":"52341","destinationPort":"443","host":"github.com","processPath":"/usr/bin/curl"},"upload":1500,"download":3500,"start":"2026-12-14T10:00:00.123456789Z","chains":["HK-01","Proxy"],"rule":"DomainSuffix","rulePayload":"github.com"}]}"#,
                #"{"uploadTotal":1500,"downloadTotal":3500,"connections":[]}"#,
            ]
        case "/logs":
            frames = [
                #"{"type":"info","payload":"clash log ready"}"#,
                #"{"type":"warning","payload":"slow upstream detected"}"#,
            ]
        default:
            frames = []
        }

        for text in frames {
            out.append(Self.encodeWebSocketTextFrame(text))
        }

        conn.send(content: out, completion: .contentProcessed { _ in
            // Keep connection alive briefly so URLSessionWebSocketTask consumes queued frames before EOF.
            self.queue.asyncAfter(deadline: .now() + 0.4) {
                conn.cancel()
            }
        })
    }

    private static func encodeWebSocketTextFrame(_ text: String) -> Data {
        let payload = Data(text.utf8)
        var frame = Data()
        frame.append(0x81) // FIN + text opcode
        if payload.count < 126 {
            frame.append(UInt8(payload.count))
        } else if payload.count < 65536 {
            frame.append(126)
            var len = UInt16(payload.count).bigEndian
            withUnsafeBytes(of: &len) { frame.append(contentsOf: $0) }
        } else {
            frame.append(127)
            var len = UInt64(payload.count).bigEndian
            withUnsafeBytes(of: &len) { frame.append(contentsOf: $0) }
        }
        frame.append(payload)
        return frame
    }
}

// MARK: - Mock Native sing-box Server that ALSO serves 200 text/html SPA fallback on GET /version

private final class MockNativeWithHTMLFallbackServer: @unchecked Sendable {
    private(set) var port: UInt16 = 0
    private let listener: NWListener
    private let queue = DispatchQueue(label: "com.rick.singbox-widget.mock-native-html")
    private let expectedSecret: String

    init(expectedSecret: String) throws {
        self.expectedSecret = expectedSecret
        let listener = try NWListener(using: .tcp, on: .any)
        self.listener = listener

        let readySem = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { state in
            if case .ready = state {
                readySem.signal()
            }
        }
        listener.newConnectionHandler = { [weak self] conn in
            self?.handleConnection(conn)
        }
        listener.start(queue: queue)
        readySem.wait()
        self.port = listener.port?.rawValue ?? 0
    }

    func stop() {
        listener.cancel()
    }

    private func handleConnection(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, _, _ in
            guard let self, let data, let requestText = String(data: data, encoding: .utf8) else {
                conn.cancel()
                return
            }
            let lines = requestText.components(separatedBy: "\r\n")
            let parts = (lines.first ?? "").split(separator: " ")
            let method = parts.count >= 1 ? String(parts[0]) : ""
            let path = parts.count >= 2 ? String(parts[1]) : ""

            var headers: [String: String] = [:]
            for line in lines.dropFirst() {
                if line.isEmpty { break }
                if let sep = line.firstIndex(of: ":") {
                    headers[line[..<sep].trimmingCharacters(in: .whitespaces).lowercased()] =
                        line[line.index(after: sep)...].trimmingCharacters(in: .whitespaces)
                }
            }

            // Simulate SPA web dashboard serving index.html with 200 OK on unknown GET /version!
            if method == "GET" && path == "/version" {
                let html = Data("<!DOCTYPE html><html><body>sing-box-dashboard</body></html>".utf8)
                let hdr = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.count)\r\nConnection: close\r\n\r\n"
                var resp = Data(hdr.utf8)
                resp.append(html)
                conn.send(content: resp, completion: .contentProcessed { _ in conn.cancel() })
                return
            }

            guard headers["authorization"] == "Bearer \(expectedSecret)" else {
                let hdr = "HTTP/1.1 200 OK\r\nContent-Type: application/grpc-web+proto\r\ngrpc-status: 16\r\ngrpc-message: invalid%20secret\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                conn.send(content: Data(hdr.utf8), completion: .contentProcessed { _ in conn.cancel() })
                return
            }

            var body = Data()
            switch path {
            case "/daemon.StartedService/GetVersion":
                var w = ProtobufEncoder()
                w.writeString(fieldNumber: 1, value: "1.12.0")
                w.writeInt32(fieldNumber: 2, value: 4)
                body.append(GRPCWebFrameCodec.encodeFrame(w.data))
                body.append(Self.okTrailerFrame())
            case "/daemon.StartedService/SubscribeServiceStatus":
                var w = ProtobufEncoder()
                w.writeInt32(fieldNumber: 1, value: 2)
                body.append(GRPCWebFrameCodec.encodeFrame(w.data))
                body.append(Self.okTrailerFrame())
            default:
                let hdr = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                conn.send(content: Data(hdr.utf8), completion: .contentProcessed { _ in conn.cancel() })
                return
            }

            let hdr = "HTTP/1.1 200 OK\r\nContent-Type: application/grpc-web+proto\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
            var resp = Data(hdr.utf8)
            resp.append(body)
            conn.send(content: resp, completion: .contentProcessed { _ in conn.cancel() })
        }
    }

    private static func okTrailerFrame() -> Data {
        let trailer = Data("grpc-status: 0\r\n".utf8)
        var frame = Data([0x80])
        var len = UInt32(trailer.count).bigEndian
        withUnsafeBytes(of: &len) { frame.append(contentsOf: $0) }
        frame.append(trailer)
        return frame
    }
}
