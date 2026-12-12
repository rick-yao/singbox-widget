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
        case .ok: return "正常"
        case .cancelled: return "已取消"
        case .unknown: return "未知错误"
        case .invalidArgument: return "参数无效"
        case .deadlineExceeded: return "请求超时"
        case .notFound: return "接口不存在"
        case .alreadyExists: return "已存在"
        case .permissionDenied: return "拒绝访问"
        case .resourceExhausted: return "资源耗尽"
        case .failedPrecondition: return "前置条件不满足"
        case .aborted: return "操作中断"
        case .outOfRange: return "超出范围"
        case .unimplemented: return "后端不支持该功能"
        case .internalError: return "后端内部错误"
        case .unavailable: return "服务不可用"
        case .dataLoss: return "数据损坏"
        case .unauthenticated: return "认证失败（请检查 Secret Key）"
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
            return "无效的服务器地址：\(url)"
        case .httpStatus(let status, let detail):
            if status == 401 {
                return "认证失败 (HTTP 401)，请检查 Secret Key"
            }
            if status == 404 {
                return "未找到 sing-box RPC 接口 (HTTP 404)"
            }
            return detail.isEmpty ? "HTTP 请求失败 (\(status))" : "HTTP \(status): \(detail)"
        case .grpc(let code, let message):
            if message.isEmpty {
                return code.localizedName
            }
            if code == .unauthenticated {
                return "认证失败：\(message)"
            }
            return "\(code.localizedName)：\(message)"
        case .compressedFrameUnsupported:
            return "不支持压缩的 gRPC-Web 数据帧"
        case .unexpectedEndOfStream:
            return "数据流意外中断"
        case .network(let message):
            return message
        case .decodeFailed(let message):
            return "响应解码失败：\(message)"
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
    private var isBase64Text: Bool
    private var base64Remainder = ""

    public init(isBase64Text: Bool = false) {
        self.isBase64Text = isBase64Text
    }

    public mutating func append(_ chunk: Data) throws -> [GRPCWebFrame] {
        if isBase64Text {
            guard let text = String(data: chunk, encoding: .ascii) else {
                throw GRPCWebError.decodeFailed("非法的 grpc-web-text 编码")
            }
            let combined = base64Remainder + text.filter { !$0.isWhitespace }
            let usableCount = (combined.count / 4) * 4
            let prefixEnd = combined.index(combined.startIndex, offsetBy: usableCount)
            let decodable = String(combined[..<prefixEnd])
            base64Remainder = String(combined[prefixEnd...])
            if !decodable.isEmpty {
                guard let decoded = Data(base64Encoded: decodable) else {
                    throw GRPCWebError.decodeFailed("Base64 解码失败")
                }
                buffer.append(decoded)
            }
        } else {
            buffer.append(chunk)
        }

        var frames: [GRPCWebFrame] = []
        while buffer.count >= 5 {
            let start = buffer.startIndex
            let flag = buffer[start]
            let length = (UInt32(buffer[start + 1]) << 24)
                | (UInt32(buffer[start + 2]) << 16)
                | (UInt32(buffer[start + 3]) << 8)
                | UInt32(buffer[start + 4])
            let total = 5 + Int(length)
            guard buffer.count >= total else {
                break
            }
            let bodyStart = buffer.index(start, offsetBy: 5)
            let bodyEnd = buffer.index(start, offsetBy: total)
            let body = Data(buffer[bodyStart..<bodyEnd])
            buffer.removeSubrange(start..<bodyEnd)

            if (flag & 0x80) != 0 {
                frames.append(.trailers(GRPCWebFrameCodec.parseTrailers(body)))
            } else {
                if (flag & 0x01) != 0 {
                    throw GRPCWebError.compressedFrameUnsupported
                }
                frames.append(.data(body))
            }
        }
        return frames
    }

    public var hasTrailingBytes: Bool {
        !buffer.isEmpty || !base64Remainder.isEmpty
    }
}

public final class GRPCWebClient: @unchecked Sendable {
    public let server: ServerConfig
    public let language: String

    private let session: URLSession
    private let delegate: SessionDelegate

    public init(server: ServerConfig, language: String = "zh-CN") {
        self.server = server
        self.language = language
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
        guard let baseURL = server.connectURL else {
            return AsyncThrowingStream { continuation in
                continuation.finish(throwing: GRPCWebError.invalidURL(server.url))
            }
        }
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
        if !server.secret.isEmpty {
            request.setValue("Bearer \(server.secret)", forHTTPHeaderField: "Authorization")
        }
        if let timeout {
            request.timeoutInterval = timeout
        }
        request.httpBody = GRPCWebFrameCodec.encodeFrame(requestPayload)

        let task = session.dataTask(with: request)
        let delegate = self.delegate

        return AsyncThrowingStream { continuation in
            delegate.register(task: task, continuation: continuation)
            continuation.onTermination = { _ in
                delegate.unregister(taskIdentifier: task.taskIdentifier)
                task.cancel()
            }
            task.resume()
        }
    }
}

private final class SessionDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private struct ActiveStream: @unchecked Sendable {
        let task: URLSessionDataTask
        let continuation: AsyncThrowingStream<Data, Error>.Continuation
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

    func register(task: URLSessionDataTask, continuation: AsyncThrowingStream<Data, Error>.Continuation) {
        state.withLock { streams in
            streams[task.taskIdentifier] = ActiveStream(
                task: task,
                continuation: continuation,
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
            stream.continuation.finish()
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
                immediateError = GRPCWebError.decodeFailed("目标服务返回的不是 gRPC-Web 响应 (\(contentType))")
            }
        }

        let resolvedImmediateError = immediateError
        let removedContinuation: AsyncThrowingStream<Data, Error>.Continuation? = state.withLock { streams in
            guard var entry = streams[dataTask.taskIdentifier] else { return nil }
            entry.httpStatusCode = http.statusCode
            entry.parser = GRPCWebStreamParser(isBase64Text: isBase64)
            if resolvedImmediateError != nil {
                streams.removeValue(forKey: dataTask.taskIdentifier)
                return entry.continuation
            }
            streams[dataTask.taskIdentifier] = entry
            return nil
        }

        if let resolvedImmediateError, let continuation = removedContinuation {
            continuation.finish(throwing: resolvedImmediateError)
            completionHandler(.cancel)
            return
        }

        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        enum Action {
            case none
            case yield([Data])
            case fail(AsyncThrowingStream<Data, Error>.Continuation, Error)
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
                            return .fail(entry.continuation, error)
                        }
                    }
                }
                streams[dataTask.taskIdentifier] = entry
                return payloads.isEmpty ? .none : .yield(payloads)
            } catch {
                streams.removeValue(forKey: dataTask.taskIdentifier)
                return .fail(entry.continuation, error)
            }
        }

        switch action {
        case .none:
            break
        case .yield(let payloads):
            let continuation = state.withLock { $0[dataTask.taskIdentifier]?.continuation }
            if let continuation {
                for payload in payloads {
                    continuation.yield(payload)
                }
            }
        case .fail(let continuation, let error):
            dataTask.cancel()
            continuation.finish(throwing: error)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let entry = state.withLock({ $0.removeValue(forKey: task.taskIdentifier) }) else {
            return
        }

        if let error {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                entry.continuation.finish()
                return
            }
            entry.continuation.finish(throwing: GRPCWebError.network(friendlyNetworkError(nsError)))
            return
        }

        if let status = entry.httpStatusCode, status != 200 {
            let detail = String(data: entry.errorBodyBuffer, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            entry.continuation.finish(throwing: GRPCWebError.httpStatus(status, String(detail.prefix(160))))
            return
        }

        entry.continuation.finish()
    }

    private func friendlyNetworkError(_ error: NSError) -> String {
        guard error.domain == NSURLErrorDomain else {
            return error.localizedDescription
        }
        switch error.code {
        case NSURLErrorTimedOut:
            return "连接超时"
        case NSURLErrorCannotConnectToHost:
            return "无法连接到服务器"
        case NSURLErrorCannotFindHost:
            return "无法解析服务器域名"
        case NSURLErrorNetworkConnectionLost:
            return "网络连接已断开"
        case NSURLErrorNotConnectedToInternet:
            return "当前无网络连接"
        case NSURLErrorServerCertificateUntrusted,
             NSURLErrorServerCertificateHasBadDate,
             NSURLErrorServerCertificateHasUnknownRoot,
             NSURLErrorServerCertificateNotYetValid,
             NSURLErrorSecureConnectionFailed:
            return "TLS 证书验证失败（如使用自签证书，请在实例配置中开启“允许自签 TLS 证书”）"
        default:
            return error.localizedDescription
        }
    }
}
