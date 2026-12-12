import Foundation

public enum ProtobufError: Error, LocalizedError, Equatable {
    case truncatedVarint
    case malformedVarint
    case truncatedData
    case invalidWireType(UInt8)
    case invalidUTF8
    case negativeLength

    public var errorDescription: String? {
        switch self {
        case .truncatedVarint: return "Protobuf 数据截断（varint）"
        case .malformedVarint: return "Protobuf varint 编码溢出"
        case .truncatedData: return "Protobuf 数据长度不足"
        case .invalidWireType(let wire): return "不支持的 Protobuf wire type: \(wire)"
        case .invalidUTF8: return "Protobuf 字符串非有效 UTF-8"
        case .negativeLength: return "Protobuf 长度字段无效"
        }
    }
}

public enum ProtobufWireType: UInt8 {
    case varint = 0
    case fixed64 = 1
    case lengthDelimited = 2
    case fixed32 = 5
}

public struct ProtobufEncoder {
    public private(set) var data = Data()

    public init() {}

    public mutating func writeVarint(_ value: UInt64) {
        var remaining = value
        while remaining >= 0x80 {
            data.append(UInt8((remaining & 0x7F) | 0x80))
            remaining >>= 7
        }
        data.append(UInt8(remaining))
    }

    public mutating func writeTag(fieldNumber: Int, wireType: ProtobufWireType) {
        let tag = (UInt64(fieldNumber) << 3) | UInt64(wireType.rawValue)
        writeVarint(tag)
    }

    public mutating func writeInt32(fieldNumber: Int, value: Int32) {
        guard value != 0 else { return }
        writeTag(fieldNumber: fieldNumber, wireType: .varint)
        writeVarint(UInt64(bitPattern: Int64(value)))
    }

    public mutating func writeUInt32(fieldNumber: Int, value: UInt32) {
        guard value != 0 else { return }
        writeTag(fieldNumber: fieldNumber, wireType: .varint)
        writeVarint(UInt64(value))
    }

    public mutating func writeInt64(fieldNumber: Int, value: Int64) {
        guard value != 0 else { return }
        writeTag(fieldNumber: fieldNumber, wireType: .varint)
        writeVarint(UInt64(bitPattern: value))
    }

    public mutating func writeUInt64(fieldNumber: Int, value: UInt64) {
        guard value != 0 else { return }
        writeTag(fieldNumber: fieldNumber, wireType: .varint)
        writeVarint(value)
    }

    public mutating func writeBool(fieldNumber: Int, value: Bool) {
        guard value else { return }
        writeTag(fieldNumber: fieldNumber, wireType: .varint)
        writeVarint(1)
    }

    public mutating func writeString(fieldNumber: Int, value: String) {
        guard !value.isEmpty else { return }
        let bytes = Data(value.utf8)
        writeTag(fieldNumber: fieldNumber, wireType: .lengthDelimited)
        writeVarint(UInt64(bytes.count))
        data.append(bytes)
    }

    public mutating func writeBytes(fieldNumber: Int, value: Data) {
        guard !value.isEmpty else { return }
        writeTag(fieldNumber: fieldNumber, wireType: .lengthDelimited)
        writeVarint(UInt64(value.count))
        data.append(value)
    }

    public mutating func writeMessage(fieldNumber: Int, encodedMessage: Data) {
        writeTag(fieldNumber: fieldNumber, wireType: .lengthDelimited)
        writeVarint(UInt64(encodedMessage.count))
        data.append(encodedMessage)
    }
}

public struct ProtobufDecoder {
    private let bytes: [UInt8]
    private var offset: Int = 0

    public init(data: Data) {
        self.bytes = Array(data)
    }

    public var hasMore: Bool {
        offset < bytes.count
    }

    public mutating func readVarint() throws -> UInt64 {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while true {
            guard offset < bytes.count else {
                throw ProtobufError.truncatedVarint
            }
            let byte = bytes[offset]
            offset += 1
            if shift == 63 && (byte & 0xFE) != 0 {
                throw ProtobufError.malformedVarint
            }
            result |= UInt64(byte & 0x7F) << shift
            if (byte & 0x80) == 0 {
                return result
            }
            shift += 7
            if shift >= 70 {
                throw ProtobufError.malformedVarint
            }
        }
    }

    public mutating func nextField() throws -> (fieldNumber: Int, wireType: ProtobufWireType)? {
        guard hasMore else { return nil }
        let tag = try readVarint()
        let rawWire = UInt8(tag & 0x07)
        let fieldNumber = Int(tag >> 3)
        guard fieldNumber > 0, let wireType = ProtobufWireType(rawValue: rawWire) else {
            throw ProtobufError.invalidWireType(rawWire)
        }
        return (fieldNumber, wireType)
    }

    public mutating func readInt32() throws -> Int32 {
        Int32(truncatingIfNeeded: try readVarint())
    }

    public mutating func readUInt32() throws -> UInt32 {
        UInt32(truncatingIfNeeded: try readVarint())
    }

    public mutating func readInt64() throws -> Int64 {
        Int64(bitPattern: try readVarint())
    }

    public mutating func readUInt64() throws -> UInt64 {
        try readVarint()
    }

    public mutating func readBool() throws -> Bool {
        try readVarint() != 0
    }

    public mutating func readDouble() throws -> Double {
        guard offset + 8 <= bytes.count else {
            throw ProtobufError.truncatedData
        }
        var bits: UInt64 = 0
        for i in 0..<8 {
            bits |= UInt64(bytes[offset + i]) << (UInt64(i) * 8)
        }
        offset += 8
        return Double(bitPattern: bits)
    }

    public mutating func readLengthDelimited() throws -> Data {
        let lengthUInt = try readVarint()
        guard lengthUInt <= UInt64(Int.max) else {
            throw ProtobufError.negativeLength
        }
        let length = Int(lengthUInt)
        guard offset + length <= bytes.count else {
            throw ProtobufError.truncatedData
        }
        let slice = Data(bytes[offset..<(offset + length)])
        offset += length
        return slice
    }

    public mutating func readString() throws -> String {
        let raw = try readLengthDelimited()
        guard let str = String(data: raw, encoding: .utf8) else {
            throw ProtobufError.invalidUTF8
        }
        return str
    }

    public mutating func skipField(wireType: ProtobufWireType) throws {
        switch wireType {
        case .varint:
            _ = try readVarint()
        case .fixed64:
            guard offset + 8 <= bytes.count else { throw ProtobufError.truncatedData }
            offset += 8
        case .lengthDelimited:
            _ = try readLengthDelimited()
        case .fixed32:
            guard offset + 4 <= bytes.count else { throw ProtobufError.truncatedData }
            offset += 4
        }
    }
}
