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
        case .truncatedVarint: return L("Protobuf 数据截断（varint）", "Truncated Protobuf varint")
        case .malformedVarint: return L("Protobuf varint 编码溢出", "Malformed Protobuf varint overflow")
        case .truncatedData: return L("Protobuf 数据长度不足", "Truncated Protobuf payload")
        case .invalidWireType(let wire): return L("不支持的 Protobuf wire type: \(wire)", "Unsupported Protobuf wire type: \(wire)")
        case .invalidUTF8: return L("Protobuf 字符串非有效 UTF-8", "Invalid UTF-8 in Protobuf string")
        case .negativeLength: return L("Protobuf 长度字段无效", "Invalid negative Protobuf length")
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
    public private(set) var data: Data

    public init(capacity: Int = 64) {
        self.data = Data(capacity: capacity)
    }

    @inline(__always)
    public mutating func writeVarint(_ value: UInt64) {
        if value < 0x80 {
            data.append(UInt8(value))
            return
        }
        var buf: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        var count = 0
        var remaining = value
        withUnsafeMutableBytes(of: &buf) { raw in
            let ptr = raw.baseAddress!.assumingMemoryBound(to: UInt8.self)
            while remaining >= 0x80 {
                ptr[count] = UInt8((remaining & 0x7F) | 0x80)
                remaining >>= 7
                count += 1
            }
            ptr[count] = UInt8(remaining)
            count += 1
            data.append(ptr, count: count)
        }
    }

    @inline(__always)
    public mutating func writeTag(fieldNumber: Int, wireType: ProtobufWireType) {
        let tag = (UInt64(fieldNumber) << 3) | UInt64(wireType.rawValue)
        writeVarint(tag)
    }

    @inline(__always)
    public mutating func writeInt32(fieldNumber: Int, value: Int32) {
        guard value != 0 else { return }
        writeTag(fieldNumber: fieldNumber, wireType: .varint)
        writeVarint(UInt64(bitPattern: Int64(value)))
    }

    @inline(__always)
    public mutating func writeUInt32(fieldNumber: Int, value: UInt32) {
        guard value != 0 else { return }
        writeTag(fieldNumber: fieldNumber, wireType: .varint)
        writeVarint(UInt64(value))
    }

    @inline(__always)
    public mutating func writeInt64(fieldNumber: Int, value: Int64) {
        guard value != 0 else { return }
        writeTag(fieldNumber: fieldNumber, wireType: .varint)
        writeVarint(UInt64(bitPattern: value))
    }

    @inline(__always)
    public mutating func writeUInt64(fieldNumber: Int, value: UInt64) {
        guard value != 0 else { return }
        writeTag(fieldNumber: fieldNumber, wireType: .varint)
        writeVarint(value)
    }

    @inline(__always)
    public mutating func writeBool(fieldNumber: Int, value: Bool) {
        guard value else { return }
        writeTag(fieldNumber: fieldNumber, wireType: .varint)
        writeVarint(1)
    }

    @inline(__always)
    public mutating func writeString(fieldNumber: Int, value: String) {
        guard !value.isEmpty else { return }
        var copy = value
        copy.withUTF8 { utf8 in
            writeTag(fieldNumber: fieldNumber, wireType: .lengthDelimited)
            writeVarint(UInt64(utf8.count))
            if let base = utf8.baseAddress {
                data.append(base, count: utf8.count)
            }
        }
    }

    @inline(__always)
    public mutating func writeBytes(fieldNumber: Int, value: Data) {
        guard !value.isEmpty else { return }
        writeTag(fieldNumber: fieldNumber, wireType: .lengthDelimited)
        writeVarint(UInt64(value.count))
        data.append(value)
    }

    @inline(__always)
    public mutating func writeMessage(fieldNumber: Int, encodedMessage: Data) {
        writeTag(fieldNumber: fieldNumber, wireType: .lengthDelimited)
        writeVarint(UInt64(encodedMessage.count))
        data.append(encodedMessage)
    }
}

// MARK: - Zero-Copy Unsafe Pointer Reader (Hot Path)

/// Zero-allocation, zero-copy Proto3 binary reader over a contiguous byte buffer.
/// All nested messages are decoded as sub-readers pointing directly into the parent buffer.
public struct ProtobufReader {
    @usableFromInline let base: UnsafePointer<UInt8>?
    @usableFromInline let count: Int
    @usableFromInline var offset: Int = 0

    @inline(__always)
    public init(buffer: UnsafeBufferPointer<UInt8>) {
        self.base = buffer.baseAddress
        self.count = buffer.count
        self.offset = 0
    }

    @inline(__always)
    public init(base: UnsafePointer<UInt8>?, count: Int) {
        self.base = base
        self.count = count
        self.offset = 0
    }

    @inline(__always)
    public static func decode<T>(_ data: Data, _ body: (inout ProtobufReader) throws -> T) throws -> T {
        try data.withUnsafeBytes { raw in
            var reader = ProtobufReader(buffer: raw.bindMemory(to: UInt8.self))
            return try body(&reader)
        }
    }

    @inline(__always)
    public var hasMore: Bool {
        offset < count
    }

    @inline(__always)
    public mutating func readVarint() throws -> UInt64 {
        guard offset < count, let base else {
            throw ProtobufError.truncatedVarint
        }
        let first = base[offset]
        offset += 1
        if first < 0x80 {
            return UInt64(first)
        }
        return try readVarintSlow(first: first, base: base)
    }

    @usableFromInline
    mutating func readVarintSlow(first: UInt8, base: UnsafePointer<UInt8>) throws -> UInt64 {
        var result = UInt64(first & 0x7F)
        var shift: UInt64 = 7
        while true {
            guard offset < count else {
                throw ProtobufError.truncatedVarint
            }
            let byte = base[offset]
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

    @inline(__always)
    public mutating func nextField() throws -> (fieldNumber: Int, wireType: ProtobufWireType)? {
        guard offset < count else { return nil }
        let tag = try readVarint()
        let rawWire = UInt8(tag & 0x07)
        let fieldNumber = Int(tag >> 3)
        guard fieldNumber > 0, let wireType = ProtobufWireType(rawValue: rawWire) else {
            throw ProtobufError.invalidWireType(rawWire)
        }
        return (fieldNumber, wireType)
    }

    @inline(__always)
    public mutating func readInt32() throws -> Int32 {
        Int32(truncatingIfNeeded: try readVarint())
    }

    @inline(__always)
    public mutating func readUInt32() throws -> UInt32 {
        UInt32(truncatingIfNeeded: try readVarint())
    }

    @inline(__always)
    public mutating func readInt64() throws -> Int64 {
        Int64(bitPattern: try readVarint())
    }

    @inline(__always)
    public mutating func readUInt64() throws -> UInt64 {
        try readVarint()
    }

    @inline(__always)
    public mutating func readBool() throws -> Bool {
        try readVarint() != 0
    }

    @inline(__always)
    public mutating func readDouble() throws -> Double {
        guard offset + 8 <= count, let base else {
            throw ProtobufError.truncatedData
        }
        let rawPtr = UnsafeRawPointer(base.advanced(by: offset))
        let bits = rawPtr.loadUnaligned(as: UInt64.self).littleEndian
        offset += 8
        return Double(bitPattern: bits)
    }

    @inline(__always)
    public mutating func readSubReader() throws -> ProtobufReader {
        let lengthUInt = try readVarint()
        guard lengthUInt <= UInt64(Int.max) else {
            throw ProtobufError.negativeLength
        }
        let length = Int(lengthUInt)
        guard offset + length <= count else {
            throw ProtobufError.truncatedData
        }
        let sub = ProtobufReader(base: base?.advanced(by: offset), count: length)
        offset += length
        return sub
    }

    @inline(__always)
    public mutating func readLengthDelimited() throws -> Data {
        let sub = try readSubReader()
        guard sub.count > 0, let subBase = sub.base else {
            return Data()
        }
        return Data(bytes: subBase, count: sub.count)
    }

    @inline(__always)
    public mutating func readString() throws -> String {
        let sub = try readSubReader()
        guard sub.count > 0, let subBase = sub.base else {
            return ""
        }
        // Ultra-fast SWAR ASCII validation (8 bytes/cycle): skips redundant UTF-8 re-validation
        // and constructs Swift Small Strings (<= 15 bytes) with zero heap allocation.
        if Self.isValidASCII(subBase, count: sub.count) {
            return String(unsafeUninitializedCapacity: sub.count) { dst in
                memcpy(dst.baseAddress!, subBase, sub.count)
                return sub.count
            }
        }
        let buf = UnsafeBufferPointer(start: subBase, count: sub.count)
        return try Self.decodeUTF8Validated(buf)
    }

    @inline(__always)
    public mutating func skipField(wireType: ProtobufWireType) throws {
        switch wireType {
        case .varint:
            _ = try readVarint()
        case .fixed64:
            guard offset + 8 <= count else { throw ProtobufError.truncatedData }
            offset += 8
        case .lengthDelimited:
            let lengthUInt = try readVarint()
            guard lengthUInt <= UInt64(Int.max) else {
                throw ProtobufError.negativeLength
            }
            let length = Int(lengthUInt)
            guard offset + length <= count else {
                throw ProtobufError.truncatedData
            }
            offset += length
        case .fixed32:
            guard offset + 4 <= count else { throw ProtobufError.truncatedData }
            offset += 4
        }
    }

    @inline(__always)
    private static func isValidASCII(_ ptr: UnsafePointer<UInt8>, count: Int) -> Bool {
        var i = 0
        let raw = UnsafeRawPointer(ptr)
        while i + 8 <= count {
            let word = raw.loadUnaligned(fromByteOffset: i, as: UInt64.self)
            if (word & 0x8080_8080_8080_8080) != 0 {
                return false
            }
            i += 8
        }
        while i < count {
            if (ptr[i] & 0x80) != 0 {
                return false
            }
            i += 1
        }
        return true
    }

    private static func decodeUTF8Validated(_ buf: UnsafeBufferPointer<UInt8>) throws -> String {
        var iterator = buf.makeIterator()
        var utf8Decoder = UTF8()
        while true {
            switch utf8Decoder.decode(&iterator) {
            case .scalarValue:
                continue
            case .emptyInput:
                return String(decoding: buf, as: UTF8.self)
            case .error:
                throw ProtobufError.invalidUTF8
            }
        }
    }
}

// MARK: - Public Value-Type ProtobufDecoder (Zero-Copy Data Slice Backed)

public struct ProtobufDecoder {
    private let data: Data
    private var offset: Int

    public init(data: Data) {
        self.data = data
        self.offset = data.startIndex
    }

    public var hasMore: Bool {
        offset < data.endIndex
    }

    public mutating func readVarint() throws -> UInt64 {
        let localOffset = offset - data.startIndex
        let (value, consumed) = try data.withUnsafeBytes { raw -> (UInt64, Int) in
            var reader = ProtobufReader(buffer: raw.bindMemory(to: UInt8.self))
            reader.offset = localOffset
            let v = try reader.readVarint()
            return (v, reader.offset - localOffset)
        }
        offset += consumed
        return value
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
        let localOffset = offset - data.startIndex
        let value = try data.withUnsafeBytes { raw -> Double in
            var reader = ProtobufReader(buffer: raw.bindMemory(to: UInt8.self))
            reader.offset = localOffset
            return try reader.readDouble()
        }
        offset += 8
        return value
    }

    public mutating func readLengthDelimited() throws -> Data {
        let lengthUInt = try readVarint()
        guard lengthUInt <= UInt64(Int.max) else {
            throw ProtobufError.negativeLength
        }
        let length = Int(lengthUInt)
        guard offset + length <= data.endIndex else {
            throw ProtobufError.truncatedData
        }
        let slice = data[offset..<(offset + length)]
        offset += length
        return slice
    }

    public mutating func readString() throws -> String {
        let localOffset = offset - data.startIndex
        let (str, consumed) = try data.withUnsafeBytes { raw -> (String, Int) in
            var reader = ProtobufReader(buffer: raw.bindMemory(to: UInt8.self))
            reader.offset = localOffset
            let s = try reader.readString()
            return (s, reader.offset - localOffset)
        }
        offset += consumed
        return str
    }

    public mutating func skipField(wireType: ProtobufWireType) throws {
        switch wireType {
        case .varint:
            _ = try readVarint()
        case .fixed64:
            guard offset + 8 <= data.endIndex else { throw ProtobufError.truncatedData }
            offset += 8
        case .lengthDelimited:
            let lengthUInt = try readVarint()
            guard lengthUInt <= UInt64(Int.max) else {
                throw ProtobufError.negativeLength
            }
            let length = Int(lengthUInt)
            guard offset + length <= data.endIndex else {
                throw ProtobufError.truncatedData
            }
            offset += length
        case .fixed32:
            guard offset + 4 <= data.endIndex else { throw ProtobufError.truncatedData }
            offset += 4
        }
    }
}
