import Foundation
import XCTest
@testable import SingBoxWidget

final class FormattersTests: XCTestCase {
    func testFormatBytesAndMemory() {
        XCTAssertEqual(SingBoxFormatters.formatBytes(Int64(0)), "0 B")
        XCTAssertEqual(SingBoxFormatters.formatBytes(Int64(999)), "999 B")
        XCTAssertEqual(SingBoxFormatters.formatBytes(Int64(1500)), "1.5 KB")
        XCTAssertEqual(SingBoxFormatters.formatBytes(Int64(2_000_000)), "2 MB")
        XCTAssertEqual(SingBoxFormatters.formatMemoryBytes(UInt64(1024 * 1024 * 32)), "32 MB")
    }

    func testCompactMenuBarSpeed() {
        XCTAssertEqual(SingBoxFormatters.formatCompactMenuBarSpeed(0), "0B")
        XCTAssertEqual(SingBoxFormatters.formatCompactMenuBarSpeed(512), "512B")
        XCTAssertEqual(SingBoxFormatters.formatCompactMenuBarSpeed(12_400), "12.4K")
        XCTAssertEqual(SingBoxFormatters.formatCompactMenuBarSpeed(128_400), "128K")
        XCTAssertEqual(SingBoxFormatters.formatCompactMenuBarSpeed(3_450_000), "3.5M")
    }

    func testDelayTonesMatchDashboard() {
        XCTAssertEqual(DelayTone.from(delayMs: 0), .neutral)
        XCTAssertEqual(DelayTone.from(delayMs: 120), .good)
        XCTAssertEqual(DelayTone.from(delayMs: 799), .good)
        XCTAssertEqual(DelayTone.from(delayMs: 800), .medium)
        XCTAssertEqual(DelayTone.from(delayMs: 1499), .medium)
        XCTAssertEqual(DelayTone.from(delayMs: 1500), .bad)
    }

    func testConnectionSearchTokens() {
        let conn = DaemonConnection(
            id: "1",
            inbound: "mixed-in",
            inboundType: "mixed",
            network: "tcp",
            source: "127.0.0.1:54321",
            destination: "1.1.1.1:443",
            domain: "github.com",
            rule: "geosite=github",
            outbound: "HK-01"
        )
        let row = ConnectionRow(connection: conn)

        XCTAssertTrue(SingBoxFormatters.matchesConnectionSearch(row, query: ""))
        XCTAssertTrue(SingBoxFormatters.matchesConnectionSearch(row, query: "github"))
        XCTAssertTrue(SingBoxFormatters.matchesConnectionSearch(row, query: "network:tcp outbound:hk"))
        XCTAssertFalse(SingBoxFormatters.matchesConnectionSearch(row, query: "network:udp"))
        XCTAssertTrue(SingBoxFormatters.matchesConnectionSearch(row, query: "inbound.type:mix"))
    }
}
