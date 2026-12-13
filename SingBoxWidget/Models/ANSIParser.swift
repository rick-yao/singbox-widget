import Foundation
import os
import SwiftUI

public struct ANSIRGB: Equatable, Hashable, Sendable {
    public let r: Double
    public let g: Double
    public let b: Double

    @inline(__always)
    public init(_ r: Double, _ g: Double, _ b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }
}

public struct ANSIStyle: Equatable, Sendable {
    public var color: ANSIRGB?
    public var colorCode: UInt8
    public var bold: Bool
    public var italic: Bool
    public var underline: Bool

    @inline(__always)
    public init(
        color: ANSIRGB? = nil,
        colorCode: UInt8 = 0,
        bold: Bool = false,
        italic: Bool = false,
        underline: Bool = false
    ) {
        self.color = color
        self.colorCode = colorCode
        self.bold = bold
        self.italic = italic
        self.underline = underline
    }
}

public struct ANSISegment: Equatable, Sendable {
    public let text: String
    public let style: ANSIStyle?

    @inline(__always)
    public init(text: String, style: ANSIStyle?) {
        self.text = text
        self.style = style
    }
}

/// High-performance zero-regex UTF-8 ANSI SGR parser with precomputed O(1) WCAG 4.5 contrast tables
/// and bounded AttributedString render cache.
public enum ANSIParser {
    private static let darkBackground = ANSIRGB(24, 26, 30)
    private static let lightBackground = ANSIRGB(246, 247, 250)

    // Indexed by code 30...125 (offset = code - 30, count = 96)
    private static let rawColorTable: [ANSIRGB] = {
        var table = [ANSIRGB](repeating: ANSIRGB(0, 0, 0), count: 96)
        let standard: [ANSIRGB] = [
            ANSIRGB(0, 0, 0),       // 30
            ANSIRGB(255, 33, 89),   // 31
            ANSIRGB(46, 204, 112),  // 32
            ANSIRGB(230, 230, 0),   // 33
            ANSIRGB(51, 153, 219),  // 34
            ANSIRGB(156, 89, 181),  // 35
            ANSIRGB(92, 173, 227),  // 36
            ANSIRGB(237, 240, 242), // 37
        ]
        for i in 0..<8 {
            table[i] = standard[i]
        }
        for code in 38...125 {
            let adjusted = code % 125
            let row = adjusted / 36
            let column = adjusted % 36
            table[code - 30] = ANSIRGB(
                Double(row * 51),
                Double((column / 6) * 51),
                Double((column % 6) * 51)
            )
        }
        return table
    }()

    private static let darkAdjustedColors: [Color] = rawColorTable.map { rgb in
        let adj = adjustForContrast(rgb, background: darkBackground)
        return Color(red: adj.r / 255.0, green: adj.g / 255.0, blue: adj.b / 255.0)
    }

    private static let lightAdjustedColors: [Color] = rawColorTable.map { rgb in
        let adj = adjustForContrast(rgb, background: lightBackground)
        return Color(red: adj.r / 255.0, green: adj.g / 255.0, blue: adj.b / 255.0)
    }

    private struct RenderCacheKey: Hashable, Sendable {
        let message: String
        let query: String
        let isDark: Bool
    }

    private final class RenderCache: @unchecked Sendable {
        private let lock = OSAllocatedUnfairLock<[RenderCacheKey: AttributedString]>(initialState: [:])
        private let maxEntries = 256

        func get(_ key: RenderCacheKey) -> AttributedString? {
            lock.withLock { $0[key] }
        }

        func set(_ value: AttributedString, for key: RenderCacheKey) {
            lock.withLock { dict in
                if dict.count >= maxEntries {
                    dict.removeAll(keepingCapacity: false)
                }
                dict[key] = value
            }
        }

        func clear() {
            lock.withLock { dict in
                dict.removeAll(keepingCapacity: false)
            }
        }
    }

    private static let renderCache = RenderCache()

    public static func clearRenderCache() {
        renderCache.clear()
    }

    // MARK: - SIMD memchr + Zero-Intermediate-Buffer UTF-8 Strip

    public static func strip(_ text: String) -> String {
        if let result = text.utf8.withContiguousStorageIfAvailable({ utf8 -> String? in
            stripBuffer(utf8)
        }) {
            return result ?? text
        }
        var copy = text
        return copy.withUTF8 { stripBuffer($0) } ?? text
    }

    @inline(__always)
    private static func stripBuffer(_ utf8: UnsafeBufferPointer<UInt8>) -> String? {
        let count = utf8.count
        guard count > 0, let ptr = utf8.baseAddress else { return nil }
        guard let firstEscPtr = memchr(ptr, 0x1B, count) else { return nil }
        let firstEsc = ptr.distance(to: firstEscPtr.assumingMemoryBound(to: UInt8.self))

        return String(unsafeUninitializedCapacity: count) { dst in
            let outPtr = dst.baseAddress!
            var written = 0
            if firstEsc > 0 {
                memcpy(outPtr, ptr, firstEsc)
                written = firstEsc
            }
            var i = firstEsc
            while i < count {
                if ptr[i] == 0x1B, let seqEnd = matchSGRSequence(ptr: ptr, count: count, start: i) {
                    i = seqEnd
                } else {
                    let chunkStart = i
                    let nextStart = i + 1
                    if nextStart < count, let nextEsc = memchr(ptr.advanced(by: nextStart), 0x1B, count - nextStart) {
                        i = ptr.distance(to: nextEsc.assumingMemoryBound(to: UInt8.self))
                    } else {
                        i = count
                    }
                    let chunkLen = i - chunkStart
                    memcpy(outPtr.advanced(by: written), ptr.advanced(by: chunkStart), chunkLen)
                    written += chunkLen
                }
            }
            return written
        }
    }

    // MARK: - Zero-Regex UTF-8 Parse

    public static func parse(_ text: String) -> [ANSISegment] {
        guard !text.isEmpty else { return [] }
        var copy = text
        return copy.withUTF8 { utf8 -> [ANSISegment] in
            let count = utf8.count
            guard count > 0, let ptr = utf8.baseAddress else { return [] }

            var firstEsc = -1
            for i in 0..<count {
                if ptr[i] == 0x1B {
                    firstEsc = i
                    break
                }
            }
            guard firstEsc >= 0 else {
                return [ANSISegment(text: text, style: nil)]
            }

            var segments: [ANSISegment] = []
            segments.reserveCapacity(8)
            var currentStyle: ANSIStyle?
            var cursor = 0
            var i = firstEsc

            while i < count {
                if ptr[i] == 0x1B, let seqEnd = matchSGRSequence(ptr: ptr, count: count, start: i) {
                    if i > cursor {
                        let slice = UnsafeBufferPointer(start: ptr.advanced(by: cursor), count: i - cursor)
                        segments.append(ANSISegment(text: String(decoding: slice, as: UTF8.self), style: currentStyle))
                    }
                    currentStyle = parseSGRBytes(ptr: ptr, start: i + 2, end: seqEnd - 1)
                    cursor = seqEnd
                    i = seqEnd
                } else {
                    i += 1
                }
            }

            if cursor < count {
                let slice = UnsafeBufferPointer(start: ptr.advanced(by: cursor), count: count - cursor)
                segments.append(ANSISegment(text: String(decoding: slice, as: UTF8.self), style: currentStyle))
            }
            return segments
        }
    }

    public static func parseSequence(_ sequence: String) -> ANSIStyle? {
        var copy = sequence
        return copy.withUTF8 { utf8 in
            guard utf8.count >= 3, let ptr = utf8.baseAddress else { return nil }
            return parseSGRBytes(ptr: ptr, start: 2, end: utf8.count - 1)
        }
    }

    // MARK: - Cached Fast AttributedString Renderer

    public static func attributedString(
        for rawMessage: String,
        highlight query: String,
        isDark: Bool
    ) -> AttributedString {
        let trimmed = fastTrimASCII(query)
        let cacheKey = RenderCacheKey(message: rawMessage, query: trimmed, isDark: isDark)
        if let cached = renderCache.get(cacheKey) {
            return cached
        }

        let built = buildAttributedString(rawMessage: rawMessage, trimmedQuery: trimmed, isDark: isDark)
        renderCache.set(built, for: cacheKey)
        return built
    }

    @inline(__always)
    private static func fastTrimASCII(_ s: String) -> String {
        guard !s.isEmpty else { return "" }
        let fast: String? = s.utf8.withContiguousStorageIfAvailable { utf8 in
            guard let ptr = utf8.baseAddress else { return "" }
            var lo = 0
            var hi = utf8.count
            while lo < hi && ptr[lo] <= 0x20 { lo += 1 }
            while hi > lo && ptr[hi - 1] <= 0x20 { hi -= 1 }
            if lo == 0 && hi == utf8.count { return s }
            if lo == hi { return "" }
            return String(unsafeUninitializedCapacity: hi - lo) { dst in
                memcpy(dst.baseAddress!, ptr.advanced(by: lo), hi - lo)
                return hi - lo
            }
        }
        return fast ?? s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private struct StyledSpan {
        let startByte: Int
        let endByte: Int
        let style: ANSIStyle
    }

    private static func buildAttributedString(
        rawMessage: String,
        trimmedQuery: String,
        isDark: Bool
    ) -> AttributedString {
        let colorPalette = isDark ? darkAdjustedColors : lightAdjustedColors

        // Single-pass strip into plainString + record styled UTF-8 spans (1 AttributedString allocation!)
        var spans: [StyledSpan] = []
        let plainString: String = {
            if let fast = rawMessage.utf8.withContiguousStorageIfAvailable({ extractPlainAndSpans($0, spans: &spans) }) {
                return fast ?? rawMessage
            }
            var copy = rawMessage
            return copy.withUTF8 { extractPlainAndSpans($0, spans: &spans) } ?? rawMessage
        }()

        var result = AttributedString(plainString)
        let utf8View = plainString.utf8

        if !spans.isEmpty {
            let baseIdx = utf8View.startIndex
            for span in spans {
                let sIdx = utf8View.index(baseIdx, offsetBy: span.startByte)
                let eIdx = utf8View.index(baseIdx, offsetBy: span.endByte)
                if let attrStart = AttributedString.Index(sIdx, within: result),
                   let attrEnd = AttributedString.Index(eIdx, within: result) {
                    var container = AttributeContainer()
                    if span.style.colorCode >= 30 && span.style.colorCode <= 125 {
                        container.foregroundColor = colorPalette[Int(span.style.colorCode) - 30]
                    }
                    if span.style.bold || span.style.italic {
                        var intent: InlinePresentationIntent = []
                        if span.style.bold { intent.insert(.stronglyEmphasized) }
                        if span.style.italic { intent.insert(.emphasized) }
                        container.inlinePresentationIntent = intent
                    }
                    if span.style.underline {
                        container.underlineStyle = .single
                    }
                    result[attrStart..<attrEnd].mergeAttributes(container)
                }
            }
        }

        if !trimmedQuery.isEmpty {
            applyHighlight(
                query: trimmedQuery,
                plainString: plainString,
                isDark: isDark,
                to: &result
            )
        }

        return result
    }

    private static func extractPlainAndSpans(
        _ utf8: UnsafeBufferPointer<UInt8>,
        spans: inout [StyledSpan]
    ) -> String? {
        let count = utf8.count
        guard count > 0, let ptr = utf8.baseAddress else { return nil }
        guard let firstEscPtr = memchr(ptr, 0x1B, count) else { return nil }
        let firstEsc = ptr.distance(to: firstEscPtr.assumingMemoryBound(to: UInt8.self))

        spans.reserveCapacity(8)
        return String(unsafeUninitializedCapacity: count) { dst in
            let outPtr = dst.baseAddress!
            var written = 0
            if firstEsc > 0 {
                memcpy(outPtr, ptr, firstEsc)
                written = firstEsc
            }
            var currentStyle: ANSIStyle?
            var i = firstEsc
            while i < count {
                if ptr[i] == 0x1B, let seqEnd = matchSGRSequence(ptr: ptr, count: count, start: i) {
                    currentStyle = parseSGRBytes(ptr: ptr, start: i + 2, end: seqEnd - 1)
                    i = seqEnd
                } else {
                    let chunkStart = i
                    let nextStart = i + 1
                    if nextStart < count, let nextEsc = memchr(ptr.advanced(by: nextStart), 0x1B, count - nextStart) {
                        i = ptr.distance(to: nextEsc.assumingMemoryBound(to: UInt8.self))
                    } else {
                        i = count
                    }
                    let chunkLen = i - chunkStart
                    memcpy(outPtr.advanced(by: written), ptr.advanced(by: chunkStart), chunkLen)
                    if let style = currentStyle {
                        spans.append(StyledSpan(startByte: written, endByte: written + chunkLen, style: style))
                    }
                    written += chunkLen
                }
            }
            return written
        }
    }

    private static func applyHighlight(
        query: String,
        plainString: String,
        isDark: Bool,
        to result: inout AttributedString
    ) {
        let highlightBg = Color.yellow.opacity(isDark ? 0.36 : 0.45)
        let highlightFg = isDark ? Color.white : Color.black

        // Fast zero-ICU ASCII UTF-8 byte match
        var needleBytes: [UInt8] = []
        var isASCII = true
        for b in query.utf8 {
            if b >= 0x80 { isASCII = false; break }
            needleBytes.append((b >= 65 && b <= 90) ? (b | 0x20) : b)
        }

        if isASCII && !needleBytes.isEmpty {
            let nCount = needleBytes.count
            var matches: [(Int, Int)] = []
            plainString.utf8.withContiguousStorageIfAvailable { utf8 in
                let hCount = utf8.count
                guard hCount >= nCount, let ptr = utf8.baseAddress else { return }
                let first = needleBytes[0]
                let limit = hCount - nCount
                var i = 0
                while i <= limit {
                    let b0 = ptr[i]
                    if ((b0 >= 65 && b0 <= 90) ? (b0 | 0x20) : b0) == first {
                        var j = 1
                        while j < nCount {
                            let bj = ptr[i + j]
                            if ((bj >= 65 && bj <= 90) ? (bj | 0x20) : bj) != needleBytes[j] { break }
                            j += 1
                        }
                        if j == nCount {
                            matches.append((i, i + nCount))
                            i += nCount
                            continue
                        }
                    }
                    i += 1
                }
            }
            guard !matches.isEmpty else { return }
            let utf8View = plainString.utf8
            let base = utf8View.startIndex
            for (s, e) in matches {
                let sIdx = utf8View.index(base, offsetBy: s)
                let eIdx = utf8View.index(base, offsetBy: e)
                if let aStart = AttributedString.Index(sIdx, within: result),
                   let aEnd = AttributedString.Index(eIdx, within: result) {
                    result[aStart..<aEnd].backgroundColor = highlightBg
                    result[aStart..<aEnd].foregroundColor = highlightFg
                }
            }
            return
        }

        var searchStart = result.startIndex
        while searchStart < result.endIndex,
              let found = result[searchStart..<result.endIndex].range(
                  of: query,
                  options: [.caseInsensitive, .literal]
              ) {
            result[found].backgroundColor = highlightBg
            result[found].foregroundColor = highlightFg
            searchStart = found.upperBound
        }
    }

    /// Matches `\x1B\[[;\d]*m` starting at `start` (where `ptr[start] == 0x1B`).
    /// Returns index immediately after `'m'`, or nil if not a valid SGR sequence.
    @inline(__always)
    private static func matchSGRSequence(
        ptr: UnsafePointer<UInt8>,
        count: Int,
        start: Int
    ) -> Int? {
        guard start + 2 < count, ptr[start + 1] == 0x5B else { return nil } // '['
        var j = start + 2
        while j < count {
            let b = ptr[j]
            if b == 0x6D { // 'm'
                return j + 1
            }
            if (b >= 0x30 && b <= 0x39) || b == 0x3B { // '0'...'9' or ';'
                j += 1
                continue
            }
            return nil
        }
        return nil
    }

    @inline(__always)
    private static func parseSGRBytes(
        ptr: UnsafePointer<UInt8>,
        start: Int,
        end: Int
    ) -> ANSIStyle? {
        var style = ANSIStyle()
        var hasAttribute = false
        var idx = start

        while idx < end {
            if ptr[idx] == 0x3B {
                idx += 1
                continue
            }
            var code = 0
            while idx < end && ptr[idx] != 0x3B {
                code = code &* 10 &+ Int(ptr[idx] - 0x30)
                idx += 1
            }

            if code == 0 {
                return nil
            } else if code == 1 {
                style.bold = true
                hasAttribute = true
            } else if code == 3 {
                style.italic = true
                hasAttribute = true
            } else if code == 4 {
                style.underline = true
                hasAttribute = true
            } else if code >= 30 && code <= 125 {
                style.colorCode = UInt8(code)
                style.color = rawColorTable[code - 30]
                hasAttribute = true
            }
        }
        return hasAttribute ? style : nil
    }

    // MARK: - WCAG 4.5 Contrast Adjustment

    public static func adjustForContrast(
        _ color: ANSIRGB,
        background: ANSIRGB,
        minRatio: Double = 4.5
    ) -> ANSIRGB {
        if contrastRatio(color, background) >= minRatio {
            return color
        }
        let shouldDarken = relativeLuminance(background) > 0.5
        var low = 0.0
        var high = 1.0
        var best = color
        for _ in 0..<10 {
            let mid = (low + high) / 2.0
            let candidate: ANSIRGB
            if shouldDarken {
                candidate = ANSIRGB(
                    color.r * (1.0 - mid),
                    color.g * (1.0 - mid),
                    color.b * (1.0 - mid)
                )
            } else {
                candidate = ANSIRGB(
                    color.r + (255.0 - color.r) * mid,
                    color.g + (255.0 - color.g) * mid,
                    color.b + (255.0 - color.b) * mid
                )
            }
            if contrastRatio(candidate, background) >= minRatio {
                best = candidate
                high = mid
            } else {
                low = mid
            }
        }
        return best
    }

    private static func linearize(_ channel: Double) -> Double {
        let c = channel / 255.0
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    private static func relativeLuminance(_ rgb: ANSIRGB) -> Double {
        0.2126 * linearize(rgb.r) + 0.7152 * linearize(rgb.g) + 0.0722 * linearize(rgb.b)
    }

    private static func contrastRatio(_ lhs: ANSIRGB, _ rhs: ANSIRGB) -> Double {
        let l1 = relativeLuminance(lhs)
        let l2 = relativeLuminance(rhs)
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }
}
