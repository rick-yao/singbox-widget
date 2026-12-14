import XCTest
@testable import SingBoxWidget

final class LocalizationTests: XCTestCase {
    private var originalLanguage: ResolvedLanguage!

    override func setUp() {
        super.setUp()
        originalLanguage = Localization.currentLanguage
    }

    override func tearDown() {
        Localization.apply(preference: originalLanguage == .zhHans ? .zhHans : .english)
        super.tearDown()
    }

    func testSystemLanguageResolutionMatchesSpec() {
        // Chinese variants resolve to Simplified Chinese
        XCTAssertEqual(Localization.resolve(preference: .system, preferredLanguages: ["zh-Hans-CN"]), .zhHans)
        XCTAssertEqual(Localization.resolve(preference: .system, preferredLanguages: ["zh-Hant-TW"]), .zhHans)
        XCTAssertEqual(Localization.resolve(preference: .system, preferredLanguages: ["zh-HK", "en-US"]), .zhHans)
        XCTAssertEqual(Localization.resolve(preference: .system, preferredLanguages: ["zh"]), .zhHans)

        // English variants resolve to English
        XCTAssertEqual(Localization.resolve(preference: .system, preferredLanguages: ["en-US"]), .english)
        XCTAssertEqual(Localization.resolve(preference: .system, preferredLanguages: ["en-GB", "zh-Hans-CN"]), .english)
        XCTAssertEqual(Localization.resolve(preference: .system, preferredLanguages: ["en"]), .english)

        // Non-Chinese / non-English primary system language defaults to English
        XCTAssertEqual(Localization.resolve(preference: .system, preferredLanguages: ["ja-JP"]), .english)
        XCTAssertEqual(Localization.resolve(preference: .system, preferredLanguages: ["ja-JP", "zh-Hans-CN"]), .english)
        XCTAssertEqual(Localization.resolve(preference: .system, preferredLanguages: ["ko-KR"]), .english)
        XCTAssertEqual(Localization.resolve(preference: .system, preferredLanguages: ["fr-FR"]), .english)
        XCTAssertEqual(Localization.resolve(preference: .system, preferredLanguages: ["de-DE"]), .english)
        XCTAssertEqual(Localization.resolve(preference: .system, preferredLanguages: []), .english)
    }

    func testExplicitPreferenceOverridesSystemLanguage() {
        XCTAssertEqual(Localization.resolve(preference: .zhHans, preferredLanguages: ["en-US"]), .zhHans)
        XCTAssertEqual(Localization.resolve(preference: .zhHans, preferredLanguages: ["ja-JP"]), .zhHans)
        XCTAssertEqual(Localization.resolve(preference: .english, preferredLanguages: ["zh-Hans-CN"]), .english)
    }

    func testLiveLanguageLookupAndRelativeTime() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        Localization.apply(preference: .zhHans)
        XCTAssertEqual(L("概览", "Overview"), "概览")
        XCTAssertEqual(PopoverTab.groups.title, "节点")
        XCTAssertEqual(SingBoxFormatters.formatRelativeTime(seconds: 1_700_000_000 - 3, relativeTo: now), "刚刚")
        XCTAssertEqual(SingBoxFormatters.formatRelativeTime(seconds: 1_700_000_000 - 120, relativeTo: now), "2 分钟前")

        Localization.apply(preference: .english)
        XCTAssertEqual(L("概览", "Overview"), "Overview")
        XCTAssertEqual(PopoverTab.groups.title, "Groups")
        XCTAssertEqual(SingBoxFormatters.formatRelativeTime(seconds: 1_700_000_000 - 3, relativeTo: now), "Just now")
        XCTAssertEqual(SingBoxFormatters.formatRelativeTime(seconds: 1_700_000_000 - 120, relativeTo: now), "2m ago")
    }

    @MainActor
    func testLanguagePreferencePersistsAcrossAppStateRestarts() {
        let suiteName = "com.rick.singbox-widget.tests.lang.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("servers-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempFile) }

        let state1 = AppState(store: ServerStore(fileURL: tempFile), defaults: defaults)
        XCTAssertEqual(state1.languagePreference, .system)

        state1.setLanguagePreference(.english)
        XCTAssertEqual(state1.languagePreference, .english)
        XCTAssertEqual(state1.resolvedLanguage, .english)
        XCTAssertEqual(Localization.currentLanguage, .english)
        state1.shutdown()

        let state2 = AppState(store: ServerStore(fileURL: tempFile), defaults: defaults)
        XCTAssertEqual(state2.languagePreference, .english)
        XCTAssertEqual(state2.resolvedLanguage, .english)
        state2.setLanguagePreference(.zhHans)
        XCTAssertEqual(state2.resolvedLanguage, .zhHans)
        state2.shutdown()

        let state3 = AppState(store: ServerStore(fileURL: tempFile), defaults: defaults)
        XCTAssertEqual(state3.languagePreference, .zhHans)
        XCTAssertEqual(state3.resolvedLanguage, .zhHans)
        state3.shutdown()
    }
}
