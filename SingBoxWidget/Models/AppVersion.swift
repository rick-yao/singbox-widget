import Foundation

/// Centralized runtime representation of the application's version metadata.
/// The single source of truth lives in `Config/Version.xcconfig` (`MARKETING_VERSION` & `CURRENT_PROJECT_VERSION`).
struct AppVersion: Sendable, Equatable {
    let marketingVersion: String
    let buildNumber: String
    let bundleIdentifier: String

    static let fallbackMarketingVersion = "1.0"
    static let fallbackBuildNumber = "1"

    static let current = AppVersion(bundle: .main)

    init(
        marketingVersion: String,
        buildNumber: String,
        bundleIdentifier: String = "com.rick.singbox-widget"
    ) {
        let trimmedVersion = marketingVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBuild = buildNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        self.marketingVersion = trimmedVersion.isEmpty ? Self.fallbackMarketingVersion : trimmedVersion
        self.buildNumber = trimmedBuild.isEmpty ? Self.fallbackBuildNumber : trimmedBuild
        self.bundleIdentifier = bundleIdentifier
    }

    init(bundle: Bundle) {
        let info = bundle.infoDictionary ?? [:]
        let shortVersion = info["CFBundleShortVersionString"] as? String ?? Self.fallbackMarketingVersion
        let build = info["CFBundleVersion"] as? String ?? Self.fallbackBuildNumber
        let bundleId = bundle.bundleIdentifier ?? (info["CFBundleIdentifier"] as? String) ?? "com.rick.singbox-widget"
        self.init(
            marketingVersion: shortVersion,
            buildNumber: build,
            bundleIdentifier: bundleId
        )
    }

    /// Short display label, e.g. `v1.0`.
    var shortDisplay: String {
        marketingVersion.hasPrefix("v") || marketingVersion.hasPrefix("V")
            ? marketingVersion
            : "v\(marketingVersion)"
    }

    /// Full display label including build number, e.g. `v1.0 (1)`.
    var fullDisplay: String {
        "\(shortDisplay) (\(buildNumber))"
    }

    /// Parsed semantic version when `marketingVersion` conforms to `MAJOR.MINOR[.PATCH][-prerelease]`.
    var semanticVersion: SemanticVersion? {
        SemanticVersion(marketingVersion)
    }

    /// Diagnostic string suitable for copying into bug reports or support issues.
    var diagnosticSummary: String {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let osVersion = "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
        return "SingBox Widget \(shortDisplay) (Build \(buildNumber)) · macOS \(osVersion)"
    }

    /// Returns whether `candidate` represents a newer release than the current version.
    func isOlder(than candidate: String) -> Bool {
        guard let currentSemVer = semanticVersion,
              let candidateSemVer = SemanticVersion(candidate)
        else {
            return false
        }
        return currentSemVer < candidateSemVer
    }
}

/// SemVer 2.0-compatible version parser & comparator that also accepts two-part versions like `1.0`.
struct SemanticVersion: Sendable, Equatable, Hashable, Comparable, CustomStringConvertible {
    let major: Int
    let minor: Int
    let patch: Int
    let prerelease: [String]

    init(major: Int, minor: Int, patch: Int = 0, prerelease: [String] = []) {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = prerelease
    }

    init?(_ raw: String) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        if text.hasPrefix("v") || text.hasPrefix("V") {
            text.removeFirst()
        }
        // Ignore optional +build metadata per SemVer 2.0.
        if let plusIndex = text.firstIndex(of: "+") {
            text = String(text[..<plusIndex])
        }
        guard !text.isEmpty else { return nil }

        let corePart: String
        let prereleaseParts: [String]
        if let dashIndex = text.firstIndex(of: "-") {
            corePart = String(text[..<dashIndex])
            let preRaw = String(text[text.index(after: dashIndex)...])
            guard !preRaw.isEmpty else { return nil }
            let split = preRaw.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            guard !split.contains(where: { $0.isEmpty }) else { return nil }
            prereleaseParts = split
        } else {
            corePart = text
            prereleaseParts = []
        }

        let numericParts = corePart.split(separator: ".", omittingEmptySubsequences: false)
        guard numericParts.count == 2 || numericParts.count == 3 else { return nil }

        var values: [Int] = []
        values.reserveCapacity(3)
        for part in numericParts {
            guard !part.isEmpty, part.allSatisfy(\.isASCII), part.allSatisfy(\.isNumber),
                  let parsed = Int(part), parsed >= 0
            else {
                return nil
            }
            values.append(parsed)
        }

        self.major = values[0]
        self.minor = values[1]
        self.patch = values.count == 3 ? values[2] : 0
        self.prerelease = prereleaseParts
    }

    var isPrerelease: Bool {
        !prerelease.isEmpty
    }

    var description: String {
        let base = patch == 0 ? "\(major).\(minor)" : "\(major).\(minor).\(patch)"
        if prerelease.isEmpty {
            return base
        }
        return "\(base)-\(prerelease.joined(separator: "."))"
    }

    var threePartDescription: String {
        let base = "\(major).\(minor).\(patch)"
        if prerelease.isEmpty {
            return base
        }
        return "\(base)-\(prerelease.joined(separator: "."))"
    }

    static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        // Stable release has higher precedence than any pre-release of the same core version.
        if lhs.prerelease.isEmpty && rhs.prerelease.isEmpty { return false }
        if lhs.prerelease.isEmpty { return false }
        if rhs.prerelease.isEmpty { return true }

        let count = min(lhs.prerelease.count, rhs.prerelease.count)
        for i in 0..<count {
            let a = lhs.prerelease[i]
            let b = rhs.prerelease[i]
            if a == b { continue }
            let aInt = Int(a)
            let bInt = Int(b)
            switch (aInt, bInt) {
            case let (ai?, bi?):
                return ai < bi
            case (.some, .none):
                // Numeric identifiers always have lower precedence than non-numeric identifiers.
                return true
            case (.none, .some):
                return false
            case (.none, .none):
                return a < b
            }
        }
        return lhs.prerelease.count < rhs.prerelease.count
    }
}
