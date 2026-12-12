import Foundation
import Network
import XCTest
@testable import SingBoxWidget

final class GRPCWebClientTests: XCTestCase {
    func testEncodeAndParseBinaryFrames() throws {
        let payload1 = Data([0x0A, 0x05, 0x68, 0x65, 0x6C, 0x6C, 0x6F])
        let payload2 = Data([0x10, 0x2A])
        let trailerText = "grpc-status: 0\r\ngrpc-message: \r\n"
        let trailerBytes = Data(trailerText.utf8)

        var streamBytes = Data()
        streamBytes.append(GRPCWebFrameCodec.encodeFrame(payload1))
        streamBytes.append(GRPCWebFrameCodec.encodeFrame(payload2))

        // Trailer frame: flag 0x80 + 4-byte length + body
        streamBytes.append(0x80)
        var trailerLen = UInt32(trailerBytes.count).bigEndian
        withUnsafeBytes(of: &trailerLen) { streamBytes.append(contentsOf: $0) }
        streamBytes.append(trailerBytes)

        var parser = GRPCWebStreamParser()
        var collected: [GRPCWebFrame] = []
        var cursor = streamBytes.startIndex
        while cursor < streamBytes.endIndex {
            let next = streamBytes.index(cursor, offsetBy: 3, limitedBy: streamBytes.endIndex) ?? streamBytes.endIndex
            let frames = try parser.append(Data(streamBytes[cursor..<next]))
            collected.append(contentsOf: frames)
            cursor = next
        }

        XCTAssertFalse(parser.hasTrailingBytes)
        XCTAssertEqual(collected.count, 3)
        XCTAssertEqual(collected[0], .data(payload1))
        XCTAssertEqual(collected[1], .data(payload2))
        if case .trailers(let trailers) = collected[2] {
            XCTAssertEqual(trailers["grpc-status"], "0")
            XCTAssertNoThrow(try GRPCWebFrameCodec.checkTrailers(trailers))
        } else {
            XCTFail("Expected trailer frame")
        }
    }

    func testBase64TextStreamParsing() throws {
        let payload = Data([0x08, 0x02])
        let framed = GRPCWebFrameCodec.encodeFrame(payload)
        let b64 = Data(framed.base64EncodedString().utf8)

        var parser = GRPCWebStreamParser(isBase64Text: true)
        var collected: [GRPCWebFrame] = []
        for byte in b64 {
            collected.append(contentsOf: try parser.append(Data([byte])))
        }

        XCTAssertEqual(collected, [.data(payload)])
        XCTAssertFalse(parser.hasTrailingBytes)
    }

    func testErrorTrailersPercentDecoded() {
        let raw = Data("grpc-status: 16\r\ngrpc-message: invalid%20authorization\r\n".utf8)
        let trailers = GRPCWebFrameCodec.parseTrailers(raw)
        XCTAssertThrowsError(try GRPCWebFrameCodec.checkTrailers(trailers)) { error in
            guard let grpcErr = error as? GRPCWebError else {
                return XCTFail("Expected GRPCWebError")
            }
            XCTAssertEqual(grpcErr, .grpc(code: .unauthenticated, message: "invalid authorization"))
            XCTAssertTrue(grpcErr.isTerminal)
        }
    }

    func testCompressedFrameRejected() {
        let bytes = Data([0x01, 0x00, 0x00, 0x00, 0x01, 0xAA])
        var parser = GRPCWebStreamParser()
        XCTAssertThrowsError(try parser.append(bytes)) { error in
            XCTAssertEqual(error as? GRPCWebError, .compressedFrameUnsupported)
        }
    }

    // MARK: - End-to-End Localhost gRPC-Web Integration Tests

    func testDaemonClientEndToEndUnaryStreamAndAuth() async throws {
        let mock = try MockGRPCWebServer(expectedSecret: "my-secret-key")
        defer { mock.stop() }

        let server = ServerConfig(
            name: "LocalMock",
            url: "127.0.0.1:\(mock.port)",
            secret: "my-secret-key"
        )

        // 1. Test connection probe (GetVersion + SubscribeServiceStatus)
        let (version, serviceStatus) = try await DaemonClient.testConnection(server: server, timeoutSeconds: 5)
        XCTAssertEqual(version, DaemonVersion(version: "1.12.0", apiVersion: 4))
        XCTAssertEqual(serviceStatus.status, .started)

        // 2. Test multi-frame server streaming (SubscribeStatus)
        let client = DaemonClient(server: server)
        defer { client.invalidate() }
        var statuses: [DaemonStatus] = []
        for try await st in client.subscribeStatus() {
            statuses.append(st)
        }
        XCTAssertEqual(statuses.count, 2)
        XCTAssertEqual(statuses[0].uplink, 1024)
        XCTAssertEqual(statuses[1].downlink, 8192)

        // 3. Test wrong secret -> Trailers-Only Unauthenticated
        let badServer = ServerConfig(
            name: "BadAuth",
            url: "127.0.0.1:\(mock.port)",
            secret: "wrong-key"
        )
        let badClient = DaemonClient(server: badServer)
        defer { badClient.invalidate() }
        do {
            _ = try await badClient.getVersion(timeout: 5)
            XCTFail("Expected Unauthenticated error")
        } catch let err as GRPCWebError {
            XCTAssertEqual(err.grpcCode, .unauthenticated)
            XCTAssertTrue(err.isTerminal)
        }
    }
}

private final class MockGRPCWebServer: @unchecked Sendable {
    private(set) var port: UInt16 = 0
    private let listener: NWListener
    private let queue = DispatchQueue(label: "com.rick.singbox-widget.mock-grpc")
    private let expectedSecret: String

    init(expectedSecret: String) throws {
        self.expectedSecret = expectedSecret
        let listener = try NWListener(using: .tcp, on: .any)
        self.listener = listener

        let readySem = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { state in
            if case .ready = state {
                readySem.signal()
            }
        }
        listener.newConnectionHandler = { [weak self] conn in
            self?.handleConnection(conn)
        }
        listener.start(queue: queue)
        readySem.wait()
        self.port = listener.port?.rawValue ?? 0
    }

    func stop() {
        listener.cancel()
    }

    private func handleConnection(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, _, _ in
            guard let self, let data, let requestText = String(data: data, encoding: .utf8) else {
                conn.cancel()
                return
            }
            let lines = requestText.components(separatedBy: "\r\n")
            let requestLine = lines.first ?? ""
            let parts = requestLine.split(separator: " ")
            let path = parts.count >= 2 ? String(parts[1]) : ""

            var headers: [String: String] = [:]
            for line in lines.dropFirst() {
                if line.isEmpty { break }
                if let sep = line.firstIndex(of: ":") {
                    let k = line[..<sep].trimmingCharacters(in: .whitespaces).lowercased()
                    let v = line[line.index(after: sep)...].trimmingCharacters(in: .whitespaces)
                    headers[k] = v
                }
            }

            let responseData: Data
            if headers["authorization"] != "Bearer \(self.expectedSecret)" {
                let headerText =
                    "HTTP/1.1 200 OK\r\n" +
                    "Content-Type: application/grpc-web+proto\r\n" +
                    "grpc-status: 16\r\n" +
                    "grpc-message: invalid%20authorization\r\n" +
                    "Content-Length: 0\r\n" +
                    "Connection: close\r\n\r\n"
                responseData = Data(headerText.utf8)
            } else if path == "/daemon.StartedService/GetVersion" {
                var enc = ProtobufEncoder()
                enc.writeString(fieldNumber: 1, value: "1.12.0")
                enc.writeInt32(fieldNumber: 2, value: 4)
                responseData = self.httpResponse(frames: [enc.data])
            } else if path == "/daemon.StartedService/SubscribeServiceStatus" {
                var enc = ProtobufEncoder()
                enc.writeInt32(fieldNumber: 1, value: ServiceStatusType.started.rawValue)
                responseData = self.httpResponse(frames: [enc.data])
            } else if path == "/daemon.StartedService/SubscribeStatus" {
                var enc1 = ProtobufEncoder()
                enc1.writeBool(fieldNumber: 5, value: true)
                enc1.writeInt64(fieldNumber: 6, value: 1024)
                enc1.writeInt64(fieldNumber: 7, value: 2048)

                var enc2 = ProtobufEncoder()
                enc2.writeBool(fieldNumber: 5, value: true)
                enc2.writeInt64(fieldNumber: 6, value: 4096)
                enc2.writeInt64(fieldNumber: 7, value: 8192)

                responseData = self.httpResponse(frames: [enc1.data, enc2.data])
            } else {
                let headerText =
                    "HTTP/1.1 200 OK\r\n" +
                    "Content-Type: application/grpc-web+proto\r\n" +
                    "grpc-status: 12\r\n" +
                    "grpc-message: unimplemented\r\n" +
                    "Content-Length: 0\r\n" +
                    "Connection: close\r\n\r\n"
                responseData = Data(headerText.utf8)
            }

            conn.send(content: responseData, completion: .contentProcessed { _ in
                conn.cancel()
            })
        }
    }

    private func httpResponse(frames: [Data]) -> Data {
        var body = Data()
        for payload in frames {
            body.append(GRPCWebFrameCodec.encodeFrame(payload))
        }
        let trailerBytes = Data("grpc-status: 0\r\n".utf8)
        body.append(0x80)
        var len = UInt32(trailerBytes.count).bigEndian
        withUnsafeBytes(of: &len) { body.append(contentsOf: $0) }
        body.append(trailerBytes)

        let head =
            "HTTP/1.1 200 OK\r\n" +
            "Content-Type: application/grpc-web+proto\r\n" +
            "Content-Length: \(body.count)\r\n" +
            "Connection: close\r\n\r\n"
        var full = Data(head.utf8)
        full.append(body)
        return full
    }
}
