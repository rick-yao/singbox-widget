import Foundation
import SwiftUI

public struct ANSIRGB: Equatable, Hashable, Sendable {
    public let r: Double
    public let g: Double
    public let b: Double

    public init(_ r: Double, _ g: Double, _ b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }
}

public struct ANSIStyle: Equatable, Sendable {
    public var color: ANSIRGB?
    public var bold: Bool
    public var italic: Bool
    public var underline: Bool

    public init(color: ANSIRGB? = nil, bold: Bool = false, italic: Bool = false, underline: Bool = false) {
        self.color = color
        self.bold = bold
        self.italic = italic
        self.underline = underline
    }
}

public struct ANSISegment: Equatable, Sendable {
    public let text: String
    public let style: ANSIStyle?

    public init(text: String, style: ANSIStyle?) {
        self.text = text
        self.style = style
    }
}

/// Pure Swift port of sing-box-dashboard's `ansi.ts` (mirroring sing-box-for-apple palette,
/// SGR style-replacement semantics, 38...125 color-cube approximation, and WCAG 4.5 contrast).
public enum ANSIParser {
    private static let standardColors: [String: ANSIRGB] = [
        "30": ANSIRGB(0, 0, 0),
        "31": ANSIRGB(255, 33, 89),
        "32": ANSIRGB(46, 204, 112),
        "33": ANSIRGB(230, 230, 0),
        "34": ANSIRGB(51, 153, 219),
        "35": ANSIRGB(156, 89, 181),
        "36": ANSIRGB(92, 173, 227),
        "37": ANSIRGB(237, 240, 242),
    ]

    private static let ansiRegex: NSRegularExpression = {
        // Matches ESC [ <digits or semicolons> m
        try! NSRegularExpression(pattern: "\\x1B\\[[;\\d]*m")
    }()

    public static func strip(_ text: String) -> String {
        guard text.utf8.contains(0x1B) else { return text }
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        return ansiRegex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "")
    }

    public static func parse(_ text: String) -> [ANSISegment] {
        guard !text.isEmpty else { return [] }
        guard text.utf8.contains(0x1B) else {
            return [ANSISegment(text: text, style: nil)]
        }

        let ns = text as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        let matches = ansiRegex.matches(in: text, options: [], range: fullRange)
        guard !matches.isEmpty else {
            return [ANSISegment(text: text, style: nil)]
        }

        var segments: [ANSISegment] = []
        var currentStyle: ANSIStyle?
        var cursor = 0

        for match in matches {
            let range = match.range
            if range.location > cursor {
                let chunk = ns.substring(with: NSRange(location: cursor, length: range.location - cursor))
                segments.append(ANSISegment(text: chunk, style: currentStyle))
            }
            let seq = ns.substring(with: range)
            currentStyle = parseSequence(seq)
            cursor = range.location + range.length
        }

        if cursor < ns.length {
            let tail = ns.substring(with: NSRange(location: cursor, length: ns.length - cursor))
            segments.append(ANSISegment(text: tail, style: currentStyle))
        }

        return segments
    }

    public static func parseSequence(_ sequence: String) -> ANSIStyle? {
        guard sequence.count >= 3 else { return nil }
        let inner = sequence.dropFirst(2).dropLast(1)
        let codes = inner.split(separator: ";").map(String.init)
        var style = ANSIStyle()
        var hasAttribute = false

        for code in codes {
            if code == "0" {
                return nil
            }
            if code == "1" {
                style.bold = true
                hasAttribute = true
            } else if code == "3" {
                style.italic = true
                hasAttribute = true
            } else if code == "4" {
                style.underline = true
                hasAttribute = true
            } else if let rgb = standardColors[code] {
                style.color = rgb
                hasAttribute = true
            } else if let codeInt = Int(code), codeInt >= 38 && codeInt <= 125 {
                let adjusted = codeInt % 125
                let row = adjusted / 36
                let column = adjusted % 36
                style.color = ANSIRGB(
                    Double(row * 51),
                    Double((column / 6) * 51),
                    Double((column % 6) * 51)
                )
                hasAttribute = true
            }
        }
        return hasAttribute ? style : nil
    }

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

    public static func attributedString(
        for rawMessage: String,
        highlight query: String,
        isDark: Bool
    ) -> AttributedString {
        let segments = parse(rawMessage)
        let background = isDark ? ANSIRGB(24, 26, 30) : ANSIRGB(246, 247, 250)

        var result = AttributedString()
        for segment in segments {
            guard !segment.text.isEmpty else { continue }
            var piece = AttributedString(segment.text)
            if let style = segment.style {
                if let rgb = style.color {
                    let adjusted = adjustForContrast(rgb, background: background)
                    piece.foregroundColor = Color(
                        red: adjusted.r / 255.0,
                        green: adjusted.g / 255.0,
                        blue: adjusted.b / 255.0
                    )
                }
                if style.bold {
                    piece.inlinePresentationIntent = .stronglyEmphasized
                }
                if style.italic {
                    var intent = piece.inlinePresentationIntent ?? []
                    intent.insert(.emphasized)
                    piece.inlinePresentationIntent = intent
                }
                if style.underline {
                    piece.underlineStyle = .single
                }
            }
            result.append(piece)
        }

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            var searchStart = result.startIndex
            while searchStart < result.endIndex,
                  let found = result[searchStart..<result.endIndex].range(
                      of: trimmed,
                      options: [.caseInsensitive]
                  ) {
                result[found].backgroundColor = Color.yellow.opacity(isDark ? 0.36 : 0.45)
                result[found].foregroundColor = isDark ? Color.white : Color.black
                searchStart = found.upperBound
            }
        }

        return result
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
