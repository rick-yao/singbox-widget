import Foundation

public struct ServerConfig: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var url: String
    public var secret: String
    public var allowInsecureTLS: Bool

    public init(
        id: String = UUID().uuidString,
        name: String = "",
        url: String,
        secret: String = "",
        allowInsecureTLS: Bool = false
    ) {
        self.id = id
        self.name = name
        self.url = Self.normalizeURL(url)
        self.secret = secret
        self.allowInsecureTLS = allowInsecureTLS
    }

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case url
        case secret
        case allowInsecureTLS
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        let rawURL = try container.decode(String.self, forKey: .url)
        self.url = Self.normalizeURL(rawURL)
        self.secret = try container.decodeIfPresent(String.self, forKey: .secret) ?? ""
        self.allowInsecureTLS = try container.decodeIfPresent(Bool.self, forKey: .allowInsecureTLS) ?? false
    }

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        if let parsed = connectURL, let host = parsed.host {
            if let port = parsed.port {
                return "\(host):\(port)"
            }
            return host
        }
        return url
    }

    public var connectURLString: String {
        Self.connectURLString(for: url)
    }

    public var connectURL: URL? {
        let str = connectURLString
        guard !str.isEmpty else { return nil }
        return URL(string: str)
    }

    public static func normalizeURL(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        if trimmed.lowercased().hasPrefix("http://") {
            trimmed = String(trimmed.dropFirst("http://".count))
        }
        return trimmed
    }

    public static func connectURLString(for raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        guard !trimmed.isEmpty else { return "" }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            return trimmed
        }
        return "http://\(trimmed)"
    }
}

public struct ServersFileState: Codable, Equatable, Sendable {
    public var servers: [ServerConfig]
    public var activeId: String?

    public init(servers: [ServerConfig] = [], activeId: String? = nil) {
        self.servers = servers
        if let activeId, servers.contains(where: { $0.id == activeId }) {
            self.activeId = activeId
        } else {
            self.activeId = servers.first?.id
        }
    }
}
