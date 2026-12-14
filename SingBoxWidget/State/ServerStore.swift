import Foundation

public enum ServerStoreError: Error, LocalizedError {
    case invalidImportFormat
    case noValidServersInImport

    public var errorDescription: String? {
        switch self {
        case .invalidImportFormat:
            return L("配置文件格式无效，需要包含服务器列表的 JSON 文件", "Invalid configuration file; expected a JSON file containing servers")
        case .noValidServersInImport:
            return L("导入文件中没有有效的远程实例配置", "No valid remote server entries found in the imported file")
        }
    }
}

public final class ServerStore: Sendable {
    public static let defaultFileURL: URL = {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return appSupport
            .appendingPathComponent("SingBoxWidget", isDirectory: true)
            .appendingPathComponent("servers.json", isDirectory: false)
    }()

    public let fileURL: URL

    public init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultFileURL
    }

    public func load() -> ServersFileState {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return ServersFileState()
        }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoded = try JSONDecoder().decode(ServersFileState.self, from: data)
            let validServers = decoded.servers.filter { !$0.url.isEmpty }
            return ServersFileState(servers: validServers, activeId: decoded.activeId)
        } catch {
            return ServersFileState()
        }
    }

    public func save(_ state: ServersFileState) throws {
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(
                at: dir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(state)

        // Write atomically, then strictly enforce 0600 permissions (owner read/write only).
        try data.write(to: fileURL, options: [.atomic])
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    public func exportData(for state: ServersFileState) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(state)
    }

    public func parseImportData(_ data: Data) throws -> [ServerConfig] {
        let decoder = JSONDecoder()
        if let wrapped = try? decoder.decode(ServersFileState.self, from: data) {
            let valid = wrapped.servers.filter { !$0.url.isEmpty }
            guard !valid.isEmpty else { throw ServerStoreError.noValidServersInImport }
            return valid
        }
        if let list = try? decoder.decode([ServerConfig].self, from: data) {
            let valid = list.filter { !$0.url.isEmpty }
            guard !valid.isEmpty else { throw ServerStoreError.noValidServersInImport }
            return valid
        }
        throw ServerStoreError.invalidImportFormat
    }

    public static func mergeImported(
        existing: ServersFileState,
        imported: [ServerConfig]
    ) -> ServersFileState {
        var result = existing.servers
        for server in imported {
            if let idx = result.firstIndex(where: { $0.id == server.id }) {
                result[idx] = server
            } else if let idx = result.firstIndex(where: {
                $0.url.caseInsensitiveCompare(server.url) == .orderedSame && $0.name == server.name
            }) {
                result[idx] = ServerConfig(
                    id: result[idx].id,
                    name: server.name,
                    url: server.url,
                    secret: server.secret,
                    allowInsecureTLS: server.allowInsecureTLS,
                    apiMode: server.apiMode
                )
            } else {
                result.append(server)
            }
        }
        return ServersFileState(servers: result, activeId: existing.activeId ?? result.first?.id)
    }
}
