import Foundation
import os

// MARK: - Precompiled Zero-Allocation Connection Query

public struct CompiledConnectionQuery: Equatable, Sendable {
    enum Predicate: Equatable, Sendable {
        case network(String, [UInt8], Bool)
        case inbound(String, [UInt8], Bool)
        case inboundType(String, [UInt8], Bool)
        case source(String, [UInt8], Bool)
        case destination(String, [UInt8], Bool)
        case outbound(String, [UInt8], Bool)
        case plain(String, [UInt8], Bool)
    }

    let predicates: [Predicate]

    public var isEmpty: Bool { predicates.isEmpty }

    public init(_ rawQuery: String) {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            self.predicates = []
            return
        }
        var parsed: [Predicate] = []
        for token in trimmed.split(whereSeparator: \.isWhitespace) {
            if let sep = token.firstIndex(of: ":"), sep > token.startIndex {
                let key = token[..<sep].lowercased()
                let rawVal = String(token[token.index(after: sep)...])
                let (needle, lowerASCII, isASCII) = Self.prepareNeedle(rawVal)
                switch key {
                case "network":
                    parsed.append(.network(needle, lowerASCII, isASCII))
                case "inbound":
                    parsed.append(.inbound(needle, lowerASCII, isASCII))
                case "inbound.type":
                    parsed.append(.inboundType(needle, lowerASCII, isASCII))
                case "source":
                    parsed.append(.source(needle, lowerASCII, isASCII))
                case "destination":
                    parsed.append(.destination(needle, lowerASCII, isASCII))
                case "outbound":
                    parsed.append(.outbound(needle, lowerASCII, isASCII))
                default:
                    let full = String(token)
                    let (fNeedle, fBytes, fASCII) = Self.prepareNeedle(full)
                    parsed.append(.plain(fNeedle, fBytes, fASCII))
                }
            } else {
                let full = String(token)
                let (needle, lowerASCII, isASCII) = Self.prepareNeedle(full)
                parsed.append(.plain(needle, lowerASCII, isASCII))
            }
        }
        self.predicates = parsed
    }

    @inline(__always)
    public func matches(_ row: ConnectionRow) -> Bool {
        guard !predicates.isEmpty else { return true }
        let conn = row.connection
        for predicate in predicates {
            let matched: Bool
            switch predicate {
            case .network(let str, let ascii, let isASCII):
                matched = Self.equalsCaseInsensitive(conn.network, str, ascii, isASCII)
            case .inbound(let str, let ascii, let isASCII):
                matched = Self.containsCaseInsensitive(conn.inbound, str, ascii, isASCII)
            case .inboundType(let str, let ascii, let isASCII):
                matched = Self.containsCaseInsensitive(conn.inboundType, str, ascii, isASCII)
            case .source(let str, let ascii, let isASCII):
                matched = Self.containsCaseInsensitive(conn.source, str, ascii, isASCII)
            case .destination(let str, let ascii, let isASCII):
                matched = Self.containsCaseInsensitive(conn.destination, str, ascii, isASCII)
            case .outbound(let str, let ascii, let isASCII):
                matched = Self.containsCaseInsensitive(conn.outbound, str, ascii, isASCII)
            case .plain(let str, let ascii, let isASCII):
                matched = Self.containsCaseInsensitive(conn.domain, str, ascii, isASCII)
                    || Self.containsCaseInsensitive(conn.destination, str, ascii, isASCII)
                    || Self.containsCaseInsensitive(conn.outbound, str, ascii, isASCII)
                    || Self.containsCaseInsensitive(conn.rule, str, ascii, isASCII)
                    || Self.containsCaseInsensitive(conn.source, str, ascii, isASCII)
            }
            if !matched {
                return false
            }
        }
        return true
    }

    private static func prepareNeedle(_ raw: String) -> (String, [UInt8], Bool) {
        var isASCII = true
        var bytes: [UInt8] = []
        bytes.reserveCapacity(raw.utf8.count)
        for b in raw.utf8 {
            if b >= 0x80 {
                isASCII = false
                break
            }
            bytes.append((b >= 65 && b <= 90) ? (b | 0x20) : b)
        }
        return (raw, bytes, isASCII)
    }

    @inline(__always)
    private static func equalsCaseInsensitive(
        _ haystack: String,
        _ needle: String,
        _ lowerASCII: [UInt8],
        _ isASCII: Bool
    ) -> Bool {
        if isASCII {
            let targetCount = lowerASCII.count
            if let fast = haystack.utf8.withContiguousStorageIfAvailable({ utf8 -> Bool in
                guard utf8.count == targetCount else { return false }
                guard let ptr = utf8.baseAddress else { return targetCount == 0 }
                for i in 0..<targetCount {
                    let b = ptr[i]
                    if ((b >= 65 && b <= 90) ? (b | 0x20) : b) != lowerASCII[i] {
                        return false
                    }
                }
                return true
            }) {
                return fast
            }
        }
        return haystack.compare(needle, options: [.caseInsensitive, .literal]) == .orderedSame
    }

    @inline(__always)
    private static func containsCaseInsensitive(
        _ haystack: String,
        _ needle: String,
        _ lowerASCII: [UInt8],
        _ isASCII: Bool
    ) -> Bool {
        if isASCII {
            let nCount = lowerASCII.count
            guard nCount > 0 else { return true }
            if let fast = haystack.utf8.withContiguousStorageIfAvailable({ utf8 -> Bool in
                let hCount = utf8.count
                guard hCount >= nCount, let ptr = utf8.baseAddress else { return false }
                let first = lowerASCII[0]
                let limit = hCount - nCount
                var i = 0
                while i <= limit {
                    let b0 = ptr[i]
                    if ((b0 >= 65 && b0 <= 90) ? (b0 | 0x20) : b0) == first {
                        var j = 1
                        while j < nCount {
                            let bj = ptr[i + j]
                            if ((bj >= 65 && bj <= 90) ? (bj | 0x20) : bj) != lowerASCII[j] {
                                break
                            }
                            j += 1
                        }
                        if j == nCount {
                            return true
                        }
                    }
                    i += 1
                }
                return false
            }) {
                return fast
            }
        }
        return haystack.range(of: needle, options: [.caseInsensitive, .literal]) != nil
    }
}

// MARK: - High-Speed Zero-printf Formatters

public enum SingBoxFormatters {
    private static let unitBytes: [[UInt8]] = [
        [UInt8(ascii: "B")],
        [UInt8(ascii: "K"), UInt8(ascii: "B")],
        [UInt8(ascii: "M"), UInt8(ascii: "B")],
        [UInt8(ascii: "G"), UInt8(ascii: "B")],
        [UInt8(ascii: "T"), UInt8(ascii: "B")],
        [UInt8(ascii: "P"), UInt8(ascii: "B")],
    ]
    private static let compactUnitBytes: [UInt8] = [
        UInt8(ascii: "B"), UInt8(ascii: "K"), UInt8(ascii: "M"),
        UInt8(ascii: "G"), UInt8(ascii: "T"), UInt8(ascii: "P"),
    ]
    private static let bpsUnitBytes: [[UInt8]] = [
        Array(" bps".utf8),
        Array(" kbps".utf8),
        Array(" Mbps".utf8),
        Array(" Gbps".utf8),
    ]

    private static let formatterLock = OSAllocatedUnfairLock<Void>(initialState: ())
    private static let clockFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    private static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    private static let exportFileNameFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HH.mm.ss"
        return formatter
    }()

    private static let lastQueryCache = OSAllocatedUnfairLock<(String, CompiledConnectionQuery)>(
        initialState: ("", CompiledConnectionQuery(""))
    )

    @inline(__always)
    public static func formatBytes(_ value: Int64) -> String {
        formatUnitsInline(Double(max(0, value)), base: 1000.0)
    }

    @inline(__always)
    public static func formatBytes(_ value: UInt64) -> String {
        formatUnitsInline(Double(value), base: 1000.0)
    }

    @inline(__always)
    public static func formatRate(_ bytesPerSecond: Int64) -> String {
        "\(formatBytes(bytesPerSecond))/s"
    }

    @inline(__always)
    public static func formatCompactMenuBarSpeed(_ bytesPerSecond: Int64) -> String {
        let clamped = Double(max(0, bytesPerSecond))
        if clamped < 1000 {
            return makeSmallIntUnitString(Int(clamped.rounded()), suffix: compactUnitBytes[0])
        }
        var value = clamped
        var unitIndex = 0
        while value >= 1000.0 && unitIndex < compactUnitBytes.count - 1 {
            value /= 1000.0
            unitIndex += 1
        }
        if value >= 100 {
            return makeSmallIntUnitString(Int(value.rounded()), suffix: compactUnitBytes[unitIndex])
        }
        let tenths = Int((value * 10.0).rounded())
        return makeSmallDecimalUnitString(
            whole: tenths / 10,
            frac: tenths % 10,
            trimZero: true,
            suffixByte: compactUnitBytes[unitIndex]
        )
    }

    @inline(__always)
    public static func formatMemoryBytes(_ value: UInt64) -> String {
        formatUnitsInline(Double(value), base: 1024.0)
    }

    @inline(__always)
    public static func formatBitrate(_ bps: Int64) -> String {
        let value = Double(max(0, bps))
        let scaled: Double
        let unitIdx: Int
        if value >= 1_000_000_000 {
            scaled = value / 1_000_000_000.0
            unitIdx = 3
        } else if value >= 1_000_000 {
            scaled = value / 1_000_000.0
            unitIdx = 2
        } else if value >= 1_000 {
            scaled = value / 1_000.0
            unitIdx = 1
        } else {
            return makeSmallIntSuffixString(Int(value.rounded()), suffix: bpsUnitBytes[0])
        }
        let tenths = Int((scaled * 10.0).rounded())
        return makeSmallDecimalSuffixString(
            whole: tenths / 10,
            frac: tenths % 10,
            trimZero: false,
            suffix: bpsUnitBytes[unitIdx]
        )
    }

    public static func accuracyDescription(_ value: Int32) -> String {
        switch value {
        case 2: return L("高", "High")
        case 1: return L("中", "Medium")
        default: return L("低", "Low")
        }
    }

    public static func accuracyTone(_ value: Int32) -> DelayTone {
        switch value {
        case 2: return .good
        case 1: return .medium
        default: return .bad
        }
    }

    public static func natMappingDescription(_ value: Int32) -> String {
        switch value {
        case 2: return L("端点无关 (Full Cone)", "Endpoint Independent (Full Cone)")
        case 3: return L("地址相关 (Address Dependent)", "Address Dependent")
        case 4: return L("地址与端口相关 (Symmetric)", "Address & Port Dependent (Symmetric)")
        default: return L("未知", "Unknown")
        }
    }

    public static func natMappingTone(_ value: Int32) -> DelayTone {
        switch value {
        case 2: return .good
        case 3: return .medium
        case 4: return .bad
        default: return .neutral
        }
    }

    public static func natFilteringDescription(_ value: Int32) -> String {
        switch value {
        case 1: return L("端点无关 (Endpoint Independent)", "Endpoint Independent")
        case 2: return L("地址相关 (Address Dependent)", "Address Dependent")
        case 3: return L("地址与端口相关 (Restricted)", "Address & Port Dependent (Restricted)")
        default: return L("未知", "Unknown")
        }
    }

    public static func natFilteringTone(_ value: Int32) -> DelayTone {
        switch value {
        case 1: return .good
        case 2: return .medium
        case 3: return .bad
        default: return .neutral
        }
    }

    public static func logExportFileName(date: Date = Date()) -> String {
        formatterLock.withLock { _ in
            "logs-\(exportFileNameFormatter.string(from: date)).txt"
        }
    }

    @inline(__always)
    public static func formatDurationMs(_ durationMs: Int64) -> String {
        let clamped = max(0, durationMs)
        if clamped < 1000 {
            return "\(clamped)ms"
        }
        let seconds = Double(clamped) / 1000.0
        if seconds < 60 {
            return seconds < 10
                ? "\(formatOneDecimal(seconds, trimZero: false))s"
                : "\(Int(seconds.rounded()))s"
        }
        let totalSeconds = clamped / 1000
        let minutes = totalSeconds / 60
        let remSeconds = totalSeconds % 60
        if minutes < 60 {
            return "\(minutes)m \(remSeconds)s"
        }
        let hours = minutes / 60
        let remMinutes = minutes % 60
        return "\(hours)h \(remMinutes)m"
    }

    public static func formatClockTime(milliseconds: Int64) -> String {
        guard milliseconds > 0 else { return "--:--:--" }
        let date = Date(timeIntervalSince1970: TimeInterval(milliseconds) / 1000.0)
        return formatterLock.withLock { _ in
            clockFormatter.string(from: date)
        }
    }

    public static func formatDateTime(milliseconds: Int64) -> String {
        guard milliseconds > 0 else { return "--" }
        let date = Date(timeIntervalSince1970: TimeInterval(milliseconds) / 1000.0)
        return formatterLock.withLock { _ in
            dateTimeFormatter.string(from: date)
        }
    }

    /// Pure integer relative time formatting (zero ICU / Foundation allocation).
    @inline(__always)
    public static func formatRelativeTime(seconds: Int64, relativeTo now: Date = Date()) -> String {
        guard seconds > 0 else { return "--" }
        let delta = seconds - Int64(now.timeIntervalSince1970.rounded())
        let absDelta = delta < 0 ? -delta : delta
        let isZh = Localization.currentLanguage == .zhHans
        if absDelta < 5 {
            return isZh ? "刚刚" : "Just now"
        }
        if isZh {
            let suffix = delta < 0 ? "前" : "后"
            if absDelta < 60 {
                return "\(absDelta) 秒\(suffix)"
            }
            if absDelta < 3600 {
                return "\(absDelta / 60) 分钟\(suffix)"
            }
            if absDelta < 86_400 {
                return "\(absDelta / 3600) 小时\(suffix)"
            }
            return "\(absDelta / 86_400) 天\(suffix)"
        } else {
            let value: Int64
            let unit: String
            if absDelta < 60 {
                value = absDelta
                unit = "s"
            } else if absDelta < 3600 {
                value = absDelta / 60
                unit = "m"
            } else if absDelta < 86_400 {
                value = absDelta / 3600
                unit = "h"
            } else {
                value = absDelta / 86_400
                unit = "d"
            }
            return delta < 0 ? "\(value)\(unit) ago" : "in \(value)\(unit)"
        }
    }

    public static func proxyDisplayType(_ type: String) -> String {
        switch type {
        case "direct", "Direct": return "Direct"
        case "block", "Block": return "Block"
        case "dns", "DNS": return "DNS"
        case "socks", "SOCKS": return "SOCKS"
        case "http", "HTTP": return "HTTP"
        case "shadowsocks": return "Shadowsocks"
        case "vmess": return "VMess"
        case "trojan": return "Trojan"
        case "naive": return "Naive"
        case "wireguard": return "WireGuard"
        case "hysteria": return "Hysteria"
        case "tor": return "Tor"
        case "ssh": return "SSH"
        case "shadowtls": return "ShadowTLS"
        case "shadowsocksr": return "ShadowsocksR"
        case "vless": return "VLESS"
        case "tuic": return "TUIC"
        case "hysteria2": return "Hysteria2"
        case "anytls": return "AnyTLS"
        case "tailscale": return "Tailscale"
        case "selector": return L("手动选择", "Selector")
        case "urltest": return L("自动测速", "URLTest")
        default:
            let lower = type.lowercased()
            if lower != type {
                return proxyDisplayTypeLowered(lower, original: type)
            }
            return type
        }
    }

    private static func proxyDisplayTypeLowered(_ lower: String, original: String) -> String {
        switch lower {
        case "direct": return "Direct"
        case "block": return "Block"
        case "dns": return "DNS"
        case "socks": return "SOCKS"
        case "http": return "HTTP"
        case "shadowsocks": return "Shadowsocks"
        case "vmess": return "VMess"
        case "trojan": return "Trojan"
        case "naive": return "Naive"
        case "wireguard": return "WireGuard"
        case "hysteria": return "Hysteria"
        case "tor": return "Tor"
        case "ssh": return "SSH"
        case "shadowtls": return "ShadowTLS"
        case "shadowsocksr": return "ShadowsocksR"
        case "vless": return "VLESS"
        case "tuic": return "TUIC"
        case "hysteria2": return "Hysteria2"
        case "anytls": return "AnyTLS"
        case "tailscale": return "Tailscale"
        case "selector": return L("手动选择", "Selector")
        case "urltest": return L("自动测速", "URLTest")
        default: return original
        }
    }

    @inline(__always)
    public static func matchesConnectionSearch(_ row: ConnectionRow, query: String) -> Bool {
        guard !query.isEmpty else { return true }
        let compiled = lastQueryCache.withLock { cached -> CompiledConnectionQuery in
            if cached.0 == query {
                return cached.1
            }
            let next = CompiledConnectionQuery(query)
            cached = (query, next)
            return next
        }
        return compiled.matches(row)
    }

    @inline(__always)
    private static func formatUnitsInline(_ rawValue: Double, base: Double) -> String {
        var value = rawValue.isFinite && rawValue >= 0 ? rawValue : 0
        var unitIndex = 0
        while value >= base && unitIndex < unitBytes.count - 1 {
            value /= base
            unitIndex += 1
        }
        if unitIndex == 0 {
            return makeSmallIntSpaceUnitString(Int(value.rounded()), unit: unitBytes[0])
        }
        let tenths = Int((value * 10.0).rounded())
        return makeSmallDecimalSpaceUnitString(
            whole: tenths / 10,
            frac: tenths % 10,
            trimZero: true,
            unit: unitBytes[unitIndex]
        )
    }

    @inline(__always)
    private static func writeUnsignedInt(_ value: Int, into ptr: UnsafeMutablePointer<UInt8>) -> Int {
        var v = value
        if v == 0 {
            ptr[0] = 0x30
            return 1
        }
        var len = 0
        while v > 0 {
            ptr[len] = UInt8(0x30 + (v % 10))
            v /= 10
            len += 1
        }
        var lo = 0
        var hi = len - 1
        while lo < hi {
            let tmp = ptr[lo]
            ptr[lo] = ptr[hi]
            ptr[hi] = tmp
            lo += 1
            hi -= 1
        }
        return len
    }

    @inline(__always)
    private static func makeSmallIntUnitString(_ value: Int, suffix: UInt8) -> String {
        guard value >= 0 && value < 1_000_000 else { return "\(value)\(Character(UnicodeScalar(suffix)))" }
        return String(unsafeUninitializedCapacity: 15) { dst in
            let ptr = dst.baseAddress!
            var n = writeUnsignedInt(value, into: ptr)
            ptr[n] = suffix
            n += 1
            return n
        }
    }

    @inline(__always)
    private static func makeSmallDecimalUnitString(
        whole: Int,
        frac: Int,
        trimZero: Bool,
        suffixByte: UInt8
    ) -> String {
        guard whole >= 0 && whole < 1_000_000 else {
            let s = Character(UnicodeScalar(suffixByte))
            return trimZero && frac == 0 ? "\(whole)\(s)" : "\(whole).\(frac)\(s)"
        }
        return String(unsafeUninitializedCapacity: 15) { dst in
            let ptr = dst.baseAddress!
            var n = writeUnsignedInt(whole, into: ptr)
            if !trimZero || frac != 0 {
                ptr[n] = 0x2E // '.'
                ptr[n + 1] = UInt8(0x30 + frac)
                n += 2
            }
            ptr[n] = suffixByte
            n += 1
            return n
        }
    }

    @inline(__always)
    private static func makeSmallIntSpaceUnitString(_ value: Int, unit: [UInt8]) -> String {
        guard value >= 0 && value < 1_000_000 else { return "\(value) \(String(decoding: unit, as: UTF8.self))" }
        return String(unsafeUninitializedCapacity: 15) { dst in
            let ptr = dst.baseAddress!
            var n = writeUnsignedInt(value, into: ptr)
            ptr[n] = 0x20
            n += 1
            for b in unit {
                ptr[n] = b
                n += 1
            }
            return n
        }
    }

    @inline(__always)
    private static func makeSmallDecimalSpaceUnitString(
        whole: Int,
        frac: Int,
        trimZero: Bool,
        unit: [UInt8]
    ) -> String {
        guard whole >= 0 && whole < 1_000_000 else {
            let u = String(decoding: unit, as: UTF8.self)
            return trimZero && frac == 0 ? "\(whole) \(u)" : "\(whole).\(frac) \(u)"
        }
        return String(unsafeUninitializedCapacity: 15) { dst in
            let ptr = dst.baseAddress!
            var n = writeUnsignedInt(whole, into: ptr)
            if !trimZero || frac != 0 {
                ptr[n] = 0x2E
                ptr[n + 1] = UInt8(0x30 + frac)
                n += 2
            }
            ptr[n] = 0x20
            n += 1
            for b in unit {
                ptr[n] = b
                n += 1
            }
            return n
        }
    }

    @inline(__always)
    private static func makeSmallIntSuffixString(_ value: Int, suffix: [UInt8]) -> String {
        guard value >= 0 && value < 1_000_000 else { return "\(value)\(String(decoding: suffix, as: UTF8.self))" }
        return String(unsafeUninitializedCapacity: 15) { dst in
            let ptr = dst.baseAddress!
            var n = writeUnsignedInt(value, into: ptr)
            for b in suffix {
                ptr[n] = b
                n += 1
            }
            return n
        }
    }

    @inline(__always)
    private static func makeSmallDecimalSuffixString(
        whole: Int,
        frac: Int,
        trimZero: Bool,
        suffix: [UInt8]
    ) -> String {
        guard whole >= 0 && whole < 1_000_000 else {
            let s = String(decoding: suffix, as: UTF8.self)
            return trimZero && frac == 0 ? "\(whole)\(s)" : "\(whole).\(frac)\(s)"
        }
        return String(unsafeUninitializedCapacity: 15) { dst in
            let ptr = dst.baseAddress!
            var n = writeUnsignedInt(whole, into: ptr)
            if !trimZero || frac != 0 {
                ptr[n] = 0x2E
                ptr[n + 1] = UInt8(0x30 + frac)
                n += 2
            }
            for b in suffix {
                ptr[n] = b
                n += 1
            }
            return n
        }
    }

    @inline(__always)
    private static func formatOneDecimal(_ value: Double, trimZero: Bool) -> String {
        let tenths = Int((value * 10.0).rounded())
        let whole = tenths / 10
        let frac = tenths % 10
        guard whole >= 0 && whole < 1_000_000 else {
            return trimZero && frac == 0 ? "\(whole)" : "\(whole).\(frac)"
        }
        return String(unsafeUninitializedCapacity: 15) { dst in
            let ptr = dst.baseAddress!
            var n = writeUnsignedInt(whole, into: ptr)
            if !trimZero || frac != 0 {
                ptr[n] = 0x2E
                ptr[n + 1] = UInt8(0x30 + frac)
                n += 2
            }
            return n
        }
    }
}
