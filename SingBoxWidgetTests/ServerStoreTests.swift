import Foundation
import XCTest
@testable import SingBoxWidget

final class ServerStoreTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SingBoxWidgetTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testURLNormalizationAndDisplayName() {
        let s1 = ServerConfig(name: "", url: "http://192.168.1.2:9090///", secret: "abc")
        XCTAssertEqual(s1.url, "192.168.1.2:9090")
        XCTAssertEqual(s1.connectURLString, "http://192.168.1.2:9090")
        XCTAssertEqual(s1.displayName, "192.168.1.2:9090")

        let s2 = ServerConfig(name: "VPS", url: "https://box.example.com/", secret: "")
        XCTAssertEqual(s2.url, "https://box.example.com")
        XCTAssertEqual(s2.connectURLString, "https://box.example.com")
        XCTAssertEqual(s2.displayName, "VPS")
    }

    func testSaveEnforces0600PermissionsAndRoundTrips() throws {
        let fileURL = tempDir.appendingPathComponent("servers.json")
        let store = ServerStore(fileURL: fileURL)

        let s1 = ServerConfig(id: "s1", name: "软路由", url: "10.0.0.1:9090", secret: "top-secret", allowInsecureTLS: false)
        let s2 = ServerConfig(id: "s2", name: "公网节点", url: "https://sb.example.com", secret: "k2", allowInsecureTLS: true)
        let state = ServersFileState(servers: [s1, s2], activeId: "s2")

        try store.save(state)

        let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let posix = (attrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(posix, 0o600)

        let loaded = store.load()
        XCTAssertEqual(loaded, state)
    }

    func testImportSupportsWebDashboardFormatAndMerges() throws {
        let store = ServerStore(fileURL: tempDir.appendingPathComponent("servers.json"))

        // Format compatible with sing-box-dashboard (no allowInsecureTLS field)
        let webJSON = """
        {
          "servers": [
            { "id": "web-1", "name": "Home", "url": "192.168.50.1:9090", "secret": "s1" }
          ],
          "activeId": "web-1"
        }
        """
        let imported = try store.parseImportData(Data(webJSON.utf8))
        XCTAssertEqual(imported.count, 1)
        XCTAssertEqual(imported[0].allowInsecureTLS, false)
        XCTAssertEqual(imported[0].secret, "s1")

        let existing = ServersFileState(
            servers: [ServerConfig(id: "local-1", name: "Office", url: "10.1.1.1:9090", secret: "a")],
            activeId: "local-1"
        )
        let merged = ServerStore.mergeImported(existing: existing, imported: imported)
        XCTAssertEqual(merged.servers.count, 2)
        XCTAssertEqual(merged.activeId, "local-1")
    }

    @MainActor
    func testConnectionPreferencesPersistAcrossAppStateRestarts() throws {
        let suiteName = "com.rick.singbox-widget.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = ServerStore(fileURL: tempDir.appendingPathComponent("servers.json"))

        // Fresh launch defaults to .active and .date
        let firstLaunch = AppState(store: store, defaults: defaults)
        XCTAssertEqual(firstLaunch.connectionStateFilter, .active)
        XCTAssertEqual(firstLaunch.connectionSortMode, .date)

        firstLaunch.setConnectionStateFilter(.closed)
        firstLaunch.setConnectionSortMode(.trafficTotal)
        firstLaunch.shutdown()

        // Subsequent launch restores last selected options
        let secondLaunch = AppState(store: store, defaults: defaults)
        XCTAssertEqual(secondLaunch.connectionStateFilter, .closed)
        XCTAssertEqual(secondLaunch.connectionSortMode, .trafficTotal)

        secondLaunch.setConnectionStateFilter(.byRule)
        secondLaunch.setConnectionSortMode(.traffic)
        secondLaunch.shutdown()

        let thirdLaunch = AppState(store: store, defaults: defaults)
        XCTAssertEqual(thirdLaunch.connectionStateFilter, .byRule)
        XCTAssertEqual(thirdLaunch.connectionSortMode, .traffic)
        thirdLaunch.shutdown()

        // Corrupted stored values safely fall back to defaults
        defaults.set("invalid-filter", forKey: "connectionStateFilter")
        defaults.set("invalid-sort", forKey: "connectionSortMode")
        let fallbackLaunch = AppState(store: store, defaults: defaults)
        XCTAssertEqual(fallbackLaunch.connectionStateFilter, .active)
        XCTAssertEqual(fallbackLaunch.connectionSortMode, .date)
        fallbackLaunch.shutdown()
    }

    @MainActor
    func testLogsWarningsAndToolsPreferencesPersistAcrossAppStateRestarts() throws {
        let suiteName = "com.rick.singbox-widget.tests.logs.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = ServerStore(fileURL: tempDir.appendingPathComponent("servers.json"))

        let first = AppState(store: store, defaults: defaults)
        XCTAssertEqual(first.logLevelFilter, .default)
        XCTAssertTrue(first.logWrapLines)
        XCTAssertTrue(first.logAutoScroll)
        XCTAssertFalse(first.disableDeprecatedWarnings)
        XCTAssertEqual(first.selectedToolMode, .networkQuality)
        XCTAssertEqual(first.networkQualityMaxRuntime, 20)

        first.setLogLevelFilter(.debug)
        first.setLogWrapLines(false)
        first.setLogAutoScroll(false)
        first.setDisableDeprecatedWarnings(true)
        first.setSelectedToolMode(.stun)
        first.setNetworkQualityConfigURL("https://example.com/nq")
        first.setNetworkQualitySerial(true)
        first.setNetworkQualityHTTP3(true)
        first.setNetworkQualityMaxRuntime(60)
        first.setSTUNServer("stun.l.google.com:19302")
        first.shutdown()

        let second = AppState(store: store, defaults: defaults)
        XCTAssertEqual(second.logLevelFilter, .debug)
        XCTAssertFalse(second.logWrapLines)
        XCTAssertFalse(second.logAutoScroll)
        XCTAssertTrue(second.disableDeprecatedWarnings)
        XCTAssertEqual(second.selectedToolMode, .stun)
        XCTAssertEqual(second.networkQualityConfigURL, "https://example.com/nq")
        XCTAssertTrue(second.networkQualitySerial)
        XCTAssertTrue(second.networkQualityHTTP3)
        XCTAssertEqual(second.networkQualityMaxRuntime, 60)
        XCTAssertEqual(second.stunServer, "stun.l.google.com:19302")
        second.shutdown()

        // Invalid raw values safely fall back to defaults
        defaults.set("bad-level", forKey: "logLevelFilter")
        defaults.set("bad-tool", forKey: "selectedToolMode")
        defaults.set(999, forKey: "networkQualityMaxRuntime")
        let fallback = AppState(store: store, defaults: defaults)
        XCTAssertEqual(fallback.logLevelFilter, .default)
        XCTAssertEqual(fallback.selectedToolMode, .networkQuality)
        XCTAssertEqual(fallback.networkQualityMaxRuntime, 20)
        fallback.shutdown()
    }
}
