import Foundation

public enum SingBoxFormatters {
    private static let units = ["B", "KB", "MB", "GB", "TB", "PB"]
    private static let compactUnits = ["B", "K", "M", "G", "T", "P"]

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

    public static func formatBytes(_ value: Int64) -> String {
        formatUnits(Double(max(0, value)), base: 1000.0, unitNames: units, space: true)
    }

    public static func formatBytes(_ value: UInt64) -> String {
        formatUnits(Double(value), base: 1000.0, unitNames: units, space: true)
    }

    public static func formatRate(_ bytesPerSecond: Int64) -> String {
        "\(formatBytes(bytesPerSecond))/s"
    }

    public static func formatCompactMenuBarSpeed(_ bytesPerSecond: Int64) -> String {
        let clamped = Double(max(0, bytesPerSecond))
        if clamped < 1000 {
            return "\(Int(clamped.rounded()))B"
        }
        var value = clamped
        var unitIndex = 0
        while value >= 1000.0 && unitIndex < compactUnits.count - 1 {
            value /= 1000.0
            unitIndex += 1
        }
        let number: String
        if value >= 100 {
            number = String(format: "%.0f", value)
        } else if value >= 10 {
            number = String(format: "%.1f", value)
        } else {
            number = String(format: "%.1f", value)
        }
        let trimmed = number.hasSuffix(".0") ? String(number.dropLast(2)) : number
        return "\(trimmed)\(compactUnits[unitIndex])"
    }

    public static func formatMemoryBytes(_ value: UInt64) -> String {
        formatUnits(Double(value), base: 1024.0, unitNames: units, space: true)
    }

    public static func formatDurationMs(_ durationMs: Int64) -> String {
        let clamped = max(0, durationMs)
        if clamped < 1000 {
            return "\(clamped)ms"
        }
        let seconds = Double(clamped) / 1000.0
        if seconds < 60 {
            return seconds < 10 ? String(format: "%.1fs", seconds) : String(format: "%.0fs", seconds)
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
        return clockFormatter.string(from: date)
    }

    public static func formatDateTime(milliseconds: Int64) -> String {
        guard milliseconds > 0 else { return "--" }
        let date = Date(timeIntervalSince1970: TimeInterval(milliseconds) / 1000.0)
        return dateTimeFormatter.string(from: date)
    }

    public static func formatRelativeTime(seconds: Int64, relativeTo now: Date = Date()) -> String {
        guard seconds > 0 else { return "--" }
        let target = Date(timeIntervalSince1970: TimeInterval(seconds))
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.unitsStyle = .full
        return formatter.localizedString(for: target, relativeTo: now)
    }

    public static func proxyDisplayType(_ type: String) -> String {
        switch type.lowercased() {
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
        case "selector": return "手动选择"
        case "urltest": return "自动测速"
        default: return type
        }
    }

    public static func matchesConnectionSearch(_ row: ConnectionRow, query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let conn = row.connection
        let tokens = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
        for token in tokens {
            let matched: Bool
            if let sep = token.firstIndex(of: ":"), sep > token.startIndex {
                let key = token[..<sep].lowercased()
                let value = token[token.index(after: sep)...].lowercased()
                switch key {
                case "network":
                    matched = conn.network.lowercased() == value
                case "inbound":
                    matched = conn.inbound.lowercased().contains(value)
                case "inbound.type":
                    matched = conn.inboundType.lowercased().contains(value)
                case "source":
                    matched = conn.source.lowercased().contains(value)
                case "destination":
                    matched = conn.destination.lowercased().contains(value)
                case "outbound":
                    matched = conn.outbound.lowercased().contains(value)
                default:
                    matched = plainMatch(conn, token.lowercased())
                }
            } else {
                matched = plainMatch(conn, token.lowercased())
            }
            if !matched {
                return false
            }
        }
        return true
    }

    private static func plainMatch(_ conn: DaemonConnection, _ needle: String) -> Bool {
        conn.destination.lowercased().contains(needle)
            || conn.domain.lowercased().contains(needle)
            || conn.source.lowercased().contains(needle)
            || conn.outbound.lowercased().contains(needle)
            || conn.rule.lowercased().contains(needle)
    }

    private static func formatUnits(
        _ rawValue: Double,
        base: Double,
        unitNames: [String],
        space: Bool
    ) -> String {
        var value = rawValue.isFinite && rawValue >= 0 ? rawValue : 0
        var unitIndex = 0
        while value >= base && unitIndex < unitNames.count - 1 {
            value /= base
            unitIndex += 1
        }
        let number: String
        if unitIndex == 0 {
            number = String(Int(value.rounded()))
        } else {
            let formatted = String(format: "%.1f", value)
            number = formatted.hasSuffix(".0") ? String(formatted.dropLast(2)) : formatted
        }
        return space ? "\(number) \(unitNames[unitIndex])" : "\(number)\(unitNames[unitIndex])"
    }
}
