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

    func testBitrateAccuracyAndNATFormatters() {
        let previousLanguage = Localization.currentLanguage
        defer {
            Localization.apply(preference: previousLanguage == .zhHans ? .zhHans : .english)
        }

        XCTAssertEqual(SingBoxFormatters.formatBitrate(500), "500 bps")
        XCTAssertEqual(SingBoxFormatters.formatBitrate(12_500), "12.5 kbps")
        XCTAssertEqual(SingBoxFormatters.formatBitrate(245_000_000), "245.0 Mbps")
        XCTAssertEqual(SingBoxFormatters.formatBitrate(1_500_000_000), "1.5 Gbps")

        Localization.apply(preference: .zhHans)
        XCTAssertEqual(SingBoxFormatters.accuracyDescription(2), "高")
        XCTAssertEqual(SingBoxFormatters.accuracyTone(2), .good)
        XCTAssertEqual(SingBoxFormatters.accuracyDescription(1), "中")
        XCTAssertEqual(SingBoxFormatters.accuracyTone(1), .medium)
        XCTAssertEqual(SingBoxFormatters.accuracyDescription(0), "低")
        XCTAssertEqual(SingBoxFormatters.accuracyTone(0), .bad)

        Localization.apply(preference: .english)
        XCTAssertEqual(SingBoxFormatters.accuracyDescription(2), "High")
        XCTAssertEqual(SingBoxFormatters.accuracyDescription(1), "Medium")
        XCTAssertEqual(SingBoxFormatters.accuracyDescription(0), "Low")

        XCTAssertEqual(SingBoxFormatters.natMappingTone(2), .good)
        XCTAssertEqual(SingBoxFormatters.natMappingTone(3), .medium)
        XCTAssertEqual(SingBoxFormatters.natMappingTone(4), .bad)
        XCTAssertEqual(SingBoxFormatters.natFilteringTone(1), .good)
        XCTAssertEqual(SingBoxFormatters.natFilteringTone(2), .medium)
        XCTAssertEqual(SingBoxFormatters.natFilteringTone(3), .bad)
    }

    func testANSIParserStripAndStyles() {
        let raw = "\u{1B}[32mINFO\u{1B}[0m [12:00] \u{1B}[1;31mERROR\u{1B}[0m done"
        XCTAssertEqual(ANSIParser.strip(raw), "INFO [12:00] ERROR done")

        let segments = ANSIParser.parse(raw)
        XCTAssertEqual(segments.count, 4)
        XCTAssertEqual(segments[0].text, "INFO")
        XCTAssertEqual(segments[0].style?.color, ANSIRGB(46, 204, 112))
        XCTAssertEqual(segments[1].text, " [12:00] ")
        XCTAssertNil(segments[1].style)
        XCTAssertEqual(segments[2].text, "ERROR")
        XCTAssertEqual(segments[2].style?.bold, true)
        XCTAssertEqual(segments[2].style?.color, ANSIRGB(255, 33, 89))
        XCTAssertEqual(segments[3].text, " done")
        XCTAssertNil(segments[3].style)

        let attr = ANSIParser.attributedString(for: raw, highlight: "error", isDark: true)
        XCTAssertEqual(String(attr.characters), "INFO [12:00] ERROR done")
    }
}
