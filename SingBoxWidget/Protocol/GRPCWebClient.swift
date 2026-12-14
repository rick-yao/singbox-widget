import Foundation
import os

public enum GRPCStatusCode: Int, Equatable, Sendable {
    case ok = 0
    case cancelled = 1
    case unknown = 2
    case invalidArgument = 3
    case deadlineExceeded = 4
    case notFound = 5
    case alreadyExists = 6
    case permissionDenied = 7
    case resourceExhausted = 8
    case failedPrecondition = 9
    case aborted = 10
    case outOfRange = 11
    case unimplemented = 12
    case internalError = 13
    case unavailable = 14
    case dataLoss = 15
    case unauthenticated = 16

    public var isTerminal: Bool {
        switch self {
        case .unimplemented, .notFound, .unauthenticated, .permissionDenied:
            return true
        default:
            return false
        }
    }

    public var localizedName: String {
        switch self {
        case .ok: return L("正常", "OK")
        case .cancelled: return L("已取消", "Cancelled")
        case .unknown: return L("未知错误", "Unknown error")
        case .invalidArgument: return L("参数无效", "Invalid argument")
        case .deadlineExceeded: return L("请求超时", "Request timed out")
        case .notFound: return L("接口不存在", "Endpoint not found")
        case .alreadyExists: return L("已存在", "Already exists")
        case .permissionDenied: return L("拒绝访问", "Permission denied")
        case .resourceExhausted: return L("资源耗尽", "Resource exhausted")
        case .failedPrecondition: return L("前置条件不满足", "Failed precondition")
        case .aborted: return L("操作中断", "Operation aborted")
        case .outOfRange: return L("超出范围", "Out of range")
        case .unimplemented: return L("后端不支持该功能", "Not supported by server")
        case .internalError: return L("后端内部错误", "Internal server error")
        case .unavailable: return L("服务不可用", "Service unavailable")
        case .dataLoss: return L("数据损坏", "Data loss")
        case .unauthenticated: return L("认证失败（请检查 Secret Key）", "Authentication failed (check Secret Key)")
        }
    }
}

public enum GRPCWebError: Error, LocalizedError, Equatable, Sendable {
    case invalidURL(String)
    case httpStatus(Int, String)
    case grpc(code: GRPCStatusCode, message: String)
    case compressedFrameUnsupported
    case unexpectedEndOfStream
    case network(String)
    case decodeFailed(String)

    public var grpcCode: GRPCStatusCode? {
        switch self {
        case .grpc(let code, _):
            return code
        case .httpStatus(401, _):
            return .unauthenticated
        case .httpStatus(403, _):
            return .permissionDenied
        case .httpStatus(404, _):
            return .unimplemented
        case .httpStatus(429, _), .httpStatus(502, _), .httpStatus(503, _), .httpStatus(504, _):
            return .unavailable
        default:
            return nil
        }
    }

    public var isTerminal: Bool {
        if case .invalidURL = self {
            return true
        }
        return grpcCode?.isTerminal ?? false
    }

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let url):
            return L("无效的服务器地址：\(url)", "Invalid server URL: \(url)")
        case .httpStatus(let status, let detail):
            if status == 401 {
                return L("认证失败 (HTTP 401)，请检查 Secret Key", "Authentication failed (HTTP 401); check your Secret Key")
            }
            if status == 404 {
                return L("未找到 sing-box RPC 接口 (HTTP 404)", "sing-box RPC endpoint not found (HTTP 404)")
            }
            return detail.isEmpty ? L("HTTP 请求失败 (\(status))", "HTTP request failed (\(status))") : "HTTP \(status): \(detail)"
        case .grpc(let code, let message):
            if message.isEmpty {
                return code.localizedName
            }
            if code == .unauthenticated {
                return L("认证失败：\(message)", "Authentication failed: \(message)")
            }
            return "\(code.localizedName): \(message)"
        case .compressedFrameUnsupported:
            return L("不支持压缩的 gRPC-Web 数据帧", "Compressed gRPC-Web frames are not supported")
        case .unexpectedEndOfStream:
            return L("数据流意外中断", "Stream ended unexpectedly")
        case .network(let message):
            return message
        case .decodeFailed(let message):
            return L("响应解码失败：\(message)", "Failed to decode response: \(message)")
        }
    }
}

public enum GRPCWebFrame: Equatable, Sendable {
    case data(Data)
    case trailers([String: String])
}

public struct GRPCWebFrameCodec {
    public static func encodeFrame(_ payload: Data) -> Data {
        var frame = Data(capacity: 5 + payload.count)
        frame.append(0x00)
        var length = UInt32(payload.count).bigEndian
        withUnsafeBytes(of: &length) { frame.append(contentsOf: $0) }
        frame.append(payload)
        return frame
    }

    public static func parseTrailers(_ body: Data) -> [String: String] {
        guard let text = String(data: body, encoding: .utf8) else {
            return [:]
        }
        var headers: [String: String] = [:]
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            guard let colon = line.firstIndex(of: ":"), colon > line.startIndex else {
                continue
            }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }
        return headers
    }

    public static func decodeGRPCMessage(_ raw: String) -> String {
        raw.removingPercentEncoding ?? raw
    }

    public static func checkTrailers(_ trailers: [String: String]) throws {
        guard let statusString = trailers["grpc-status"],
              let rawCode = Int(statusString) else {
            return
        }
        guard rawCode != 0 else { return }
        let code = GRPCStatusCode(rawValue: rawCode) ?? .unknown
        let message = decodeGRPCMessage(trailers["grpc-message"] ?? "")
        throw GRPCWebError.grpc(code: code, message: message)
    }
}

public struct GRPCWebStreamParser: Sendable {
    private var buffer = Data()
    private var readOffset: Int = 0
    private var isBase64Text: Bool
    private var base64Quad: (UInt8, UInt8, UInt8, UInt8) = (0, 0, 0, 0)
    private var base64QuadCount: Int = 0

    // 256-entry ASCII Base64 decode table: 0..63 = value, 64 = '=', 65 = whitespace, 255 = invalid
    private static let base64Table: [UInt8] = {
        var table = [UInt8](repeating: 255, count: 256)
        for c in UInt8(ascii: "A")...UInt8(ascii: "Z") { table[Int(c)] = c - UInt8(ascii: "A") }
        for c in UInt8(ascii: "a")...UInt8(ascii: "z") { table[Int(c)] = c - UInt8(ascii: "a") + 26 }
        for c in UInt8(ascii: "0")...UInt8(ascii: "9") { table[Int(c)] = c - UInt8(ascii: "0") + 52 }
        table[Int(UInt8(ascii: "+"))] = 62
        table[Int(UInt8(ascii: "/"))] = 63
        table[Int(UInt8(ascii: "="))] = 64
        table[Int(UInt8(ascii: " "))] = 65
        table[Int(UInt8(ascii: "\t"))] = 65
        table[Int(UInt8(ascii: "\r"))] = 65
        table[Int(UInt8(ascii: "\n"))] = 65
        return table
    }()

    public init(isBase64Text: Bool = false) {
        self.isBase64Text = isBase64Text
    }

    public mutating func append(_ chunk: Data) throws -> [GRPCWebFrame] {
        guard !chunk.isEmpty else { return [] }

        if isBase64Text {
            let decoded = try decodeBase64Chunk(chunk)
            guard !decoded.isEmpty else { return [] }
            if readOffset == buffer.count {
                readOffset = 0
                buffer.removeAll(keepingCapacity: true)
                return try parseDirectlyFromChunk(decoded)
            }
            buffer.append(decoded)
            return try drainBufferedFrames()
        }

        // Fast zero-copy path when no buffered remainder exists: parse directly from `chunk`!
        if readOffset == buffer.count {
            readOffset = 0
            buffer.removeAll(keepingCapacity: true)
            return try parseDirectlyFromChunk(chunk)
        }

        buffer.append(chunk)
        return try drainBufferedFrames()
    }

    private mutating func decodeBase64Chunk(_ chunk: Data) throws -> Data {
        let maxOut = ((chunk.count + base64QuadCount) / 4) * 3
        guard maxOut > 0 else {
            // Still consume/validate 1-3 bytes into base64Quad
            _ = try decodeBase64IntoBuffer(chunk: chunk, outPtr: nil)
            return Data()
        }

        var result = Data(count: maxOut)
        let written = try result.withUnsafeMutableBytes { outRaw -> Int in
            let outPtr = outRaw.baseAddress!.assumingMemoryBound(to: UInt8.self)
            return try decodeBase64IntoBuffer(chunk: chunk, outPtr: outPtr)
        }
        if written < maxOut {
            result.count = written
        }
        return result
    }

    private mutating func decodeBase64IntoBuffer(
        chunk: Data,
        outPtr: UnsafeMutablePointer<UInt8>?
    ) throws -> Int {
        var q0 = base64Quad.0
        var q1 = base64Quad.1
        var q2 = base64Quad.2
        var q3 = base64Quad.3
        var qCount = base64QuadCount
        var outIdx = 0

        try Self.base64Table.withUnsafeBufferPointer { tableBuf in
            let table = tableBuf.baseAddress!
            try chunk.withUnsafeBytes { raw in
                guard let ptr = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                let len = raw.count
                var i = 0

                // Unrolled 4-byte hot loop: decodes 4 clean Base64 chars -> 3 binary bytes in one branch!
                if let outPtr {
                    while qCount == 0 && i + 4 <= len {
                        let b0 = ptr[i]
                        let b1 = ptr[i + 1]
                        let b2 = ptr[i + 2]
                        let b3 = ptr[i + 3]
                        if ((b0 | b1 | b2 | b3) & 0x80) != 0 {
                            throw GRPCWebError.decodeFailed(L("非法的 grpc-web-text 编码", "Invalid grpc-web-text encoding"))
                        }
                        let v0 = table[Int(b0)]
                        let v1 = table[Int(b1)]
                        let v2 = table[Int(b2)]
                        let v3 = table[Int(b3)]
                        if ((v0 | v1 | v2 | v3) & 0xC0) == 0 {
                            outPtr[outIdx] = (v0 << 2) | (v1 >> 4)
                            outPtr[outIdx + 1] = ((v1 & 0x0F) << 4) | (v2 >> 2)
                            outPtr[outIdx + 2] = ((v2 & 0x03) << 6) | v3
                            outIdx += 3
                            i += 4
                        } else {
                            break
                        }
                    }
                }

                // General tail / whitespace / padding handler
                while i < len {
                    let b = ptr[i]
                    i += 1
                    if b >= 0x80 {
                        throw GRPCWebError.decodeFailed(L("非法的 grpc-web-text 编码", "Invalid grpc-web-text encoding"))
                    }
                    let val = table[Int(b)]
                    if val == 65 {
                        continue // whitespace
                    }
                    if val == 255 {
                        throw GRPCWebError.decodeFailed(L("Base64 解码失败", "Base64 decoding failed"))
                    }
                    switch qCount {
                    case 0: q0 = val; qCount = 1
                    case 1: q1 = val; qCount = 2
                    case 2: q2 = val; qCount = 3
                    default:
                        q3 = val
                        qCount = 0
                        if q0 == 64 || q1 == 64 {
                            throw GRPCWebError.decodeFailed(L("Base64 解码失败", "Base64 decoding failed"))
                        }
                        if let outPtr {
                            outPtr[outIdx] = (q0 << 2) | (q1 >> 4)
                            outIdx += 1
                            if q2 != 64 {
                                outPtr[outIdx] = ((q1 & 0x0F) << 4) | (q2 >> 2)
                                outIdx += 1
                                if q3 != 64 {
                                    outPtr[outIdx] = ((q2 & 0x03) << 6) | q3
                                    outIdx += 1
                                }
                            } else if q3 != 64 {
                                throw GRPCWebError.decodeFailed(L("Base64 解码失败", "Base64 decoding failed"))
                            }
                        } else if q2 == 64 && q3 != 64 {
                            throw GRPCWebError.decodeFailed(L("Base64 解码失败", "Base64 decoding failed"))
                        }
                    }
                }
            }
        }

        base64Quad = (q0, q1, q2, q3)
        base64QuadCount = qCount
        return outIdx
    }

    private mutating func parseDirectlyFromChunk(_ chunk: Data) throws -> [GRPCWebFrame] {
        var frames: [GRPCWebFrame] = []
        var cursor = 0
        let count = chunk.count

        try chunk.withUnsafeBytes { raw in
            let ptr = raw.baseAddress!.assumingMemoryBound(to: UInt8.self)
            while count - cursor >= 5 {
                let flag = ptr[cursor]
                let length = (UInt32(ptr[cursor + 1]) << 24)
                    | (UInt32(ptr[cursor + 2]) << 16)
                    | (UInt32(ptr[cursor + 3]) << 8)
                    | UInt32(ptr[cursor + 4])
                let total = 5 + Int(length)
                guard count - cursor >= total else {
                    break
                }
                let bodyStart = chunk.startIndex + cursor + 5
                let bodyEnd = bodyStart + Int(length)
                // COW zero-copy slice of `chunk` when body is non-empty!
                let body = length > 0 ? chunk[bodyStart..<bodyEnd] : Data()
                cursor += total

                if (flag & 0x80) != 0 {
                    frames.append(.trailers(GRPCWebFrameCodec.parseTrailers(body)))
                } else {
                    if (flag & 0x01) != 0 {
                        throw GRPCWebError.compressedFrameUnsupported
                    }
                    frames.append(.data(body))
                }
            }
        }

        if cursor < count {
            buffer.append(chunk[(chunk.startIndex + cursor)..<chunk.endIndex])
            readOffset = 0
        }
        return frames
    }

    private mutating func drainBufferedFrames() throws -> [GRPCWebFrame] {
        var frames: [GRPCWebFrame] = []
        let totalCount = buffer.count
        var cursor = readOffset

        try buffer.withUnsafeBytes { raw in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            while totalCount - cursor >= 5 {
                let flag = base[cursor]
                let length = (UInt32(base[cursor + 1]) << 24)
                    | (UInt32(base[cursor + 2]) << 16)
                    | (UInt32(base[cursor + 3]) << 8)
                    | UInt32(base[cursor + 4])
                let total = 5 + Int(length)
                guard totalCount - cursor >= total else {
                    break
                }
                let body = length > 0
                    ? Data(bytes: base.advanced(by: cursor + 5), count: Int(length))
                    : Data()
                cursor += total

                if (flag & 0x80) != 0 {
                    frames.append(.trailers(GRPCWebFrameCodec.parseTrailers(body)))
                } else {
                    if (flag & 0x01) != 0 {
                        throw GRPCWebError.compressedFrameUnsupported
                    }
                    frames.append(.data(body))
                }
            }
        }

        readOffset = cursor
        if readOffset >= totalCount {
            readOffset = 0
            buffer.removeAll(keepingCapacity: true)
        } else if readOffset >= 65_536 && readOffset * 2 >= totalCount {
            buffer.removeSubrange(buffer.startIndex..<(buffer.startIndex + readOffset))
            readOffset = 0
        }
        return frames
    }

    public var hasTrailingBytes: Bool {
        readOffset < buffer.count || base64QuadCount > 0
    }
}

public final class GRPCWebClient: @unchecked Sendable {
    public let server: ServerConfig
    public let language: String

    private let baseURL: URL?
    private let authHeader: String?
    private let session: URLSession
    private let delegate: SessionDelegate

    public init(server: ServerConfig, language: String = "zh-CN") {
        self.server = server
        self.language = language
        self.baseURL = server.connectURL
        self.authHeader = server.secret.isEmpty ? nil : "Bearer \(server.secret)"
        self.delegate = SessionDelegate(allowInsecureTLS: server.allowInsecureTLS)
        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.timeoutIntervalForRequest = 60 * 60 * 24
        config.timeoutIntervalForResource = 60 * 60 * 24 * 7
        self.session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    public func invalidate() {
        delegate.cancelAll()
        session.invalidateAndCancel()
    }

    public func unary(
        service: String,
        method: String,
        requestPayload: Data,
        timeout: TimeInterval = 15
    ) async throws -> Data {
        var lastData = Data()
        for try await frameData in serverStream(
            service: service,
            method: method,
            requestPayload: requestPayload,
            timeout: timeout
        ) {
            lastData = frameData
        }
        return lastData
    }

    public func serverStream(
        service: String,
        method: String,
        requestPayload: Data,
        timeout: TimeInterval? = nil
    ) -> AsyncThrowingStream<Data, Error> {
        guard let baseURL else {
            return AsyncThrowingStream { continuation in
                continuation.finish(throwing: GRPCWebError.invalidURL(server.url))
            }
        }
        let request = makeRequest(
            baseURL: baseURL,
            service: service,
            method: method,
            requestPayload: requestPayload,
            timeout: timeout
        )
        let task = session.dataTask(with: request)
        let delegate = self.delegate

        return AsyncThrowingStream { continuation in
            delegate.register(
                task: task,
                onPayload: { payload in
                    continuation.yield(payload)
                },
                onFinish: { error in
                    if let error {
                        continuation.finish(throwing: error)
                    } else {
                        continuation.finish()
                    }
                }
            )
            continuation.onTermination = { _ in
                delegate.unregister(taskIdentifier: task.taskIdentifier)
                task.cancel()
            }
            task.resume()
        }
    }

    /// Direct typed streaming API: decodes Protobuf frames directly on URLSession's background
    /// delegate queue with zero extra Task or AsyncThrowingStream hop.
    public func serverStream<T: Sendable>(
        service: String,
        method: String,
        requestPayload: Data,
        timeout: TimeInterval? = nil,
        decode: @escaping @Sendable (Data) throws -> T
    ) -> AsyncThrowingStream<T, Error> {
        guard let baseURL else {
            return AsyncThrowingStream { continuation in
                continuation.finish(throwing: GRPCWebError.invalidURL(server.url))
            }
        }
        let request = makeRequest(
            baseURL: baseURL,
            service: service,
            method: method,
            requestPayload: requestPayload,
            timeout: timeout
        )
        let task = session.dataTask(with: request)
        let delegate = self.delegate

        return AsyncThrowingStream { continuation in
            delegate.register(
                task: task,
                onPayload: { payload in
                    let decoded = try decode(payload)
                    continuation.yield(decoded)
                },
                onFinish: { error in
                    if let error {
                        continuation.finish(throwing: error)
                    } else {
                        continuation.finish()
                    }
                }
            )
            continuation.onTermination = { _ in
                delegate.unregister(taskIdentifier: task.taskIdentifier)
                task.cancel()
            }
            task.resume()
        }
    }

    private func makeRequest(
        baseURL: URL,
        service: String,
        method: String,
        requestPayload: Data,
        timeout: TimeInterval?
    ) -> URLRequest {
        let endpointURL = baseURL
            .appendingPathComponent(service, isDirectory: false)
            .appendingPathComponent(method, isDirectory: false)

        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.setValue("application/grpc-web+proto", forHTTPHeaderField: "Content-Type")
        request.setValue("application/grpc-web+proto", forHTTPHeaderField: "Accept")
        request.setValue("1", forHTTPHeaderField: "X-Grpc-Web")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        request.setValue(language, forHTTPHeaderField: "Accept-Language")
        if let authHeader {
            request.setValue(authHeader, forHTTPHeaderField: "Authorization")
        }
        if let timeout {
            request.timeoutInterval = timeout
        }
        request.httpBody = GRPCWebFrameCodec.encodeFrame(requestPayload)
        return request
    }
}

private final class SessionDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private struct ActiveStream: @unchecked Sendable {
        let task: URLSessionDataTask
        let onPayload: @Sendable (Data) throws -> Void
        let onFinish: @Sendable (Error?) -> Void
        var parser: GRPCWebStreamParser
        var httpStatusCode: Int?
        var errorBodyBuffer: Data
        var finishedWithTrailerError: Bool
    }

    private let allowInsecureTLS: Bool
    private let state = OSAllocatedUnfairLock<[Int: ActiveStream]>(initialState: [:])

    init(allowInsecureTLS: Bool) {
        self.allowInsecureTLS = allowInsecureTLS
    }

    func register(
        task: URLSessionDataTask,
        onPayload: @escaping @Sendable (Data) throws -> Void,
        onFinish: @escaping @Sendable (Error?) -> Void
    ) {
        state.withLock { streams in
            streams[task.taskIdentifier] = ActiveStream(
                task: task,
                onPayload: onPayload,
                onFinish: onFinish,
                parser: GRPCWebStreamParser(),
                httpStatusCode: nil,
                errorBodyBuffer: Data(),
                finishedWithTrailerError: false
            )
        }
    }

    func unregister(taskIdentifier: Int) {
        _ = state.withLock { streams in
            streams.removeValue(forKey: taskIdentifier)
        }
    }

    func cancelAll() {
        let removed = state.withLock { streams -> [ActiveStream] in
            let all = Array(streams.values)
            streams.removeAll()
            return all
        }
        for stream in removed {
            stream.task.cancel()
            stream.onFinish(nil)
        }
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if allowInsecureTLS,
           challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let http = response as? HTTPURLResponse else {
            completionHandler(.allow)
            return
        }

        let contentType = http.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
        let isBase64 = contentType.contains("grpc-web-text")

        // Check Trailers-Only gRPC status header
        var headerTrailers: [String: String] = [:]
        if let status = http.value(forHTTPHeaderField: "grpc-status") {
            headerTrailers["grpc-status"] = status
        }
        if let message = http.value(forHTTPHeaderField: "grpc-message") {
            headerTrailers["grpc-message"] = message
        }

        var immediateError: Error?
        if http.statusCode == 200 {
            do {
                try GRPCWebFrameCodec.checkTrailers(headerTrailers)
            } catch {
                immediateError = error
            }
            if immediateError == nil,
               !contentType.isEmpty,
               !contentType.contains("application/grpc-web"),
               !contentType.contains("application/grpc") {
                immediateError = GRPCWebError.decodeFailed(L("目标服务返回的不是 gRPC-Web 响应 (\(contentType))", "Target server did not return a gRPC-Web response (\(contentType))"))
            }
        }

        let resolvedImmediateError = immediateError
        let finishHandler: (@Sendable (Error?) -> Void)? = state.withLock { streams in
            guard var entry = streams[dataTask.taskIdentifier] else { return nil }
            entry.httpStatusCode = http.statusCode
            entry.parser = GRPCWebStreamParser(isBase64Text: isBase64)
            if resolvedImmediateError != nil {
                streams.removeValue(forKey: dataTask.taskIdentifier)
                return entry.onFinish
            }
            streams[dataTask.taskIdentifier] = entry
            return nil
        }

        if let resolvedImmediateError, let finishHandler {
            finishHandler(resolvedImmediateError)
            completionHandler(.cancel)
            return
        }

        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        enum Action {
            case none
            case yield(@Sendable (Data) throws -> Void, @Sendable (Error?) -> Void, [Data])
            case fail(@Sendable (Error?) -> Void, Error)
        }

        let action: Action = state.withLock { streams in
            guard var entry = streams[dataTask.taskIdentifier] else { return .none }
            if let status = entry.httpStatusCode, status != 200 {
                if entry.errorBodyBuffer.count < 512 {
                    entry.errorBodyBuffer.append(data.prefix(512 - entry.errorBodyBuffer.count))
                }
                streams[dataTask.taskIdentifier] = entry
                return .none
            }

            do {
                let frames = try entry.parser.append(data)
                var payloads: [Data] = []
                payloads.reserveCapacity(frames.count)
                for frame in frames {
                    switch frame {
                    case .data(let payload):
                        payloads.append(payload)
                    case .trailers(let trailers):
                        do {
                            try GRPCWebFrameCodec.checkTrailers(trailers)
                        } catch {
                            entry.finishedWithTrailerError = true
                            streams.removeValue(forKey: dataTask.taskIdentifier)
                            return .fail(entry.onFinish, error)
                        }
                    }
                }
                streams[dataTask.taskIdentifier] = entry
                return payloads.isEmpty ? .none : .yield(entry.onPayload, entry.onFinish, payloads)
            } catch {
                streams.removeValue(forKey: dataTask.taskIdentifier)
                return .fail(entry.onFinish, error)
            }
        }

        switch action {
        case .none:
            break
        case .yield(let onPayload, let onFinish, let payloads):
            for payload in payloads {
                do {
                    try onPayload(payload)
                } catch {
                    unregister(taskIdentifier: dataTask.taskIdentifier)
                    dataTask.cancel()
                    onFinish(error)
                    return
                }
            }
        case .fail(let onFinish, let error):
            dataTask.cancel()
            onFinish(error)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let entry = state.withLock({ $0.removeValue(forKey: task.taskIdentifier) }) else {
            return
        }

        if let error {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                entry.onFinish(nil)
                return
            }
            entry.onFinish(GRPCWebError.network(friendlyNetworkError(nsError)))
            return
        }

        if let status = entry.httpStatusCode, status != 200 {
            let detail = String(data: entry.errorBodyBuffer, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            entry.onFinish(GRPCWebError.httpStatus(status, String(detail.prefix(160))))
            return
        }

        entry.onFinish(nil)
    }

    private func friendlyNetworkError(_ error: NSError) -> String {
        guard error.domain == NSURLErrorDomain else {
            return error.localizedDescription
        }
        switch error.code {
        case NSURLErrorTimedOut:
            return L("连接超时", "Connection timed out")
        case NSURLErrorCannotConnectToHost:
            return L("无法连接到服务器", "Cannot connect to server")
        case NSURLErrorCannotFindHost:
            return L("无法解析服务器域名", "Cannot resolve server hostname")
        case NSURLErrorNetworkConnectionLost:
            return L("网络连接已断开", "Network connection lost")
        case NSURLErrorNotConnectedToInternet:
            return L("当前无网络连接", "No internet connection")
        case NSURLErrorServerCertificateUntrusted,
             NSURLErrorServerCertificateHasBadDate,
             NSURLErrorServerCertificateHasUnknownRoot,
             NSURLErrorServerCertificateNotYetValid,
             NSURLErrorSecureConnectionFailed:
            return L(
                "TLS 证书验证失败（如使用自签证书，请在实例配置中开启“允许自签 TLS 证书”）",
                "TLS certificate verification failed (enable \"Allow self-signed TLS certificates\" in server settings if needed)"
            )
        default:
            return error.localizedDescription
        }
    }
}
