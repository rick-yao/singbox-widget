import XCTest
@testable import SingBoxWidget

final class AppVersionTests: XCTestCase {
    func testCurrentBundleVersionIsValid() {
        let current = AppVersion.current
        let parsed = current.semanticVersion
        XCTAssertNotNil(parsed)
        XCTAssertGreaterThanOrEqual(parsed!, SemanticVersion(major: 1, minor: 0, patch: 0))
        XCTAssertGreaterThan(Int(current.buildNumber) ?? 0, 0)
        XCTAssertEqual(current.shortDisplay, "v\(current.marketingVersion)")
        XCTAssertEqual(current.fullDisplay, "v\(current.marketingVersion) (\(current.buildNumber))")
    }

    func testSemanticVersionParsing() {
        XCTAssertEqual(SemanticVersion("1.0"), SemanticVersion(major: 1, minor: 0, patch: 0))
        XCTAssertEqual(SemanticVersion("v1.0"), SemanticVersion(major: 1, minor: 0, patch: 0))
        XCTAssertEqual(SemanticVersion("1.2.3"), SemanticVersion(major: 1, minor: 2, patch: 3))
        XCTAssertEqual(
            SemanticVersion("v1.2.0-beta.2+20261214"),
            SemanticVersion(major: 1, minor: 2, patch: 0, prerelease: ["beta", "2"])
        )

        XCTAssertNil(SemanticVersion(""))
        XCTAssertNil(SemanticVersion("1"))
        XCTAssertNil(SemanticVersion("1.0.0.1"))
        XCTAssertNil(SemanticVersion("1.a"))
        XCTAssertNil(SemanticVersion("1.0-"))
        XCTAssertNil(SemanticVersion("1.0-beta..1"))
    }

    func testSemanticVersionComparison() {
        XCTAssertEqual(SemanticVersion("1.0"), SemanticVersion("1.0.0"))
        XCTAssertTrue(SemanticVersion("1.0")! < SemanticVersion("1.0.1")!)
        XCTAssertTrue(SemanticVersion("1.0.9")! < SemanticVersion("1.1")!)
        XCTAssertTrue(SemanticVersion("1.9.9")! < SemanticVersion("2.0")!)

        // Pre-release precedence
        XCTAssertTrue(SemanticVersion("1.0-alpha.1")! < SemanticVersion("1.0-beta.1")!)
        XCTAssertTrue(SemanticVersion("1.0-beta.2")! < SemanticVersion("1.0-beta.10")!)
        XCTAssertTrue(SemanticVersion("1.0-rc.1")! < SemanticVersion("1.0")!)
    }

    func testIsOlderComparison() {
        let v1 = AppVersion(marketingVersion: "1.0", buildNumber: "1")
        XCTAssertTrue(v1.isOlder(than: "1.0.1"))
        XCTAssertTrue(v1.isOlder(than: "v1.1"))
        XCTAssertFalse(v1.isOlder(than: "1.0"))
        XCTAssertFalse(v1.isOlder(than: "1.0.0"))
        XCTAssertFalse(v1.isOlder(than: "1.0-beta.1"))
        XCTAssertFalse(v1.isOlder(than: "invalid"))
    }

    func testFallbackOnEmptyMetadata() {
        let fallback = AppVersion(marketingVersion: "  ", buildNumber: "")
        XCTAssertEqual(fallback.marketingVersion, "1.0")
        XCTAssertEqual(fallback.buildNumber, "1")
        XCTAssertEqual(fallback.shortDisplay, "v1.0")
    }
}
