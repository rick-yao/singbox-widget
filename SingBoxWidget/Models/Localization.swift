import Foundation
import os
import SwiftUI

/// User-selectable language preference persisted in `UserDefaults`.
public enum AppLanguagePreference: String, CaseIterable, Identifiable, Codable, Sendable {
    /// Follow macOS system language (`zh*` -> Simplified Chinese, `en*` -> English, any other language -> English).
    case system
    case zhHans = "zh-Hans"
    case english = "en"

    public var id: String { rawValue }

    /// Native display title shown in language selectors.
    public var displayTitle: String {
        switch self {
        case .system:
            return L("跟随系统", "System")
        case .zhHans:
            return "简体中文"
        case .english:
            return "English"
        }
    }
}

/// Concrete resolved runtime language used to render UI copy.
public enum ResolvedLanguage: String, Equatable, Hashable, Sendable {
    case zhHans = "zh-Hans"
    case english = "en"

    public var locale: Locale {
        switch self {
        case .zhHans:
            return Locale(identifier: "zh_Hans")
        case .english:
            return Locale(identifier: "en_US")
        }
    }

    public var nativeName: String {
        switch self {
        case .zhHans:
            return "简体中文"
        case .english:
            return "English"
        }
    }
}

/// Thread-safe runtime localization state supporting instant language switching without restarting the app.
public enum Localization {
    private static let currentState = OSAllocatedUnfairLock<ResolvedLanguage>(
        initialState: resolve(preference: .system, preferredLanguages: Locale.preferredLanguages)
    )

    public static let languageDidChangeNotification = Notification.Name("SingBoxWidgetLanguageDidChange")

    /// Active resolved language, readable safely from any actor or background queue.
    public static var currentLanguage: ResolvedLanguage {
        currentState.withLock { $0 }
    }

    /// Updates the global active language. Returns the newly resolved language.
    @discardableResult
    public static func apply(
        preference: AppLanguagePreference,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> ResolvedLanguage {
        let resolved = resolve(preference: preference, preferredLanguages: preferredLanguages)
        let changed = currentState.withLock { current -> Bool in
            let diff = (current != resolved)
            current = resolved
            return diff
        }
        if changed {
            NotificationCenter.default.post(name: languageDidChangeNotification, object: resolved)
        }
        return resolved
    }

    /// Resolves the concrete language for a preference and ordered list of system preferred languages.
    ///
    /// Rules:
    /// - `.zhHans` -> `.zhHans`
    /// - `.english` -> `.english`
    /// - `.system`: checks the primary system language (`preferredLanguages.first`).
    ///   - Chinese (`zh`, `zh-Hans`, `zh-Hant`, `zh-CN`, etc.) -> `.zhHans`
    ///   - English (`en`, `en-US`, `en-GB`, etc.) -> `.english`
    ///   - Any other language (or empty) -> `.english`
    public static func resolve(
        preference: AppLanguagePreference,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> ResolvedLanguage {
        switch preference {
        case .zhHans:
            return .zhHans
        case .english:
            return .english
        case .system:
            guard let primary = preferredLanguages.first?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !primary.isEmpty
            else {
                return .english
            }
            let normalized = primary.lowercased()
            if normalized == "zh" || normalized.hasPrefix("zh-") || normalized.hasPrefix("zh_") {
                return .zhHans
            }
            if normalized == "en" || normalized.hasPrefix("en-") || normalized.hasPrefix("en_") {
                return .english
            }
            return .english
        }
    }
}

/// Fast, zero-overhead bilingual lookup resolved against `Localization.currentLanguage`.
@inline(__always)
public func L(_ zh: String, _ en: String) -> String {
    Localization.currentLanguage == .zhHans ? zh : en
}

// MARK: - SwiftUI Environment Integration

private struct AppLanguageEnvironmentKey: EnvironmentKey {
    static let defaultValue: ResolvedLanguage = Localization.currentLanguage
}

extension EnvironmentValues {
    public var appLanguage: ResolvedLanguage {
        get { self[AppLanguageEnvironmentKey.self] }
        set { self[AppLanguageEnvironmentKey.self] = newValue }
    }
}
