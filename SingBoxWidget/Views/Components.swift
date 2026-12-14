import AppKit
import SwiftUI

// MARK: - Semantic Tones

public extension DelayTone {
    var color: Color {
        switch self {
        case .neutral: return .secondary
        case .good: return Color(red: 0.18, green: 0.80, blue: 0.44)
        case .medium: return Color(red: 0.98, green: 0.62, blue: 0.15)
        case .bad: return Color(red: 0.96, green: 0.31, blue: 0.31)
        }
    }
}

public extension MenuBarStatusIndicator {
    var color: Color {
        switch self {
        case .running: return Color(red: 0.18, green: 0.82, blue: 0.45)
        case .connecting: return Color(red: 0.98, green: 0.65, blue: 0.16)
        case .stopped: return .secondary
        case .error: return Color(red: 0.96, green: 0.30, blue: 0.32)
        case .noServer: return .secondary
        }
    }

    var title: String {
        switch self {
        case .running: return L("运行中", "Running")
        case .connecting: return L("连接中", "Connecting")
        case .stopped: return L("未运行", "Stopped")
        case .error: return L("连接异常", "Error")
        case .noServer: return L("未配置", "No Server")
        }
    }
}

// MARK: - Always-Active macOS Translucent Backdrop

/// Keeps macOS vibrancy active even inside a `.nonactivatingPanel` (where SwiftUI's default
/// `.ultraThinMaterial` would otherwise fall back to flat inactive grey).
struct VibrantPanelBackdrop: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.isEmphasized = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
    }
}

// MARK: - Tactile Interactive Button Styles

struct TactilePillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .opacity(configuration.isPressed ? 0.86 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct HoverIconButton: View {
    let systemImage: String
    var size: CGFloat = 28
    var iconSize: CGFloat = 12.5
    var tint: Color = .primary
    var isSpinning: Bool = false
    var helpText: String = ""
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            Group {
                if isSpinning {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Image(systemName: systemImage)
                        .font(.system(size: iconSize, weight: .medium))
                        .foregroundStyle(isHovered ? tint : tint.opacity(0.82))
                }
            }
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
                    .fill(
                        colorScheme == .dark
                            ? Color.white.opacity(isHovered ? 0.14 : 0.07)
                            : Color.black.opacity(isHovered ? 0.09 : 0.045)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
                    .strokeBorder(
                        Color.white.opacity(colorScheme == .dark ? (isHovered ? 0.20 : 0.10) : 0.45),
                        lineWidth: 0.5
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(TactilePillButtonStyle())
        .onHover { isHovered = $0 }
        .help(helpText)
    }
}

// MARK: - Layered Control-Center Glass Card

struct CardContainer<Content: View>: View {
    let padding: CGFloat
    var cornerRadius: CGFloat
    var tint: Color?
    let content: Content

    @Environment(\.colorScheme) private var colorScheme

    init(
        padding: CGFloat = 12,
        cornerRadius: CGFloat = 13,
        tint: Color? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.tint = tint
        self.content = content()
    }

    var body: some View {
        let isDark = colorScheme == .dark
        content
            .padding(padding)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(
                            isDark
                                ? Color.white.opacity(0.065)
                                : Color.white.opacity(0.66)
                        )
                    if let tint {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        tint.opacity(isDark ? 0.14 : 0.10),
                                        tint.opacity(0.01),
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }
                }
                .shadow(
                    color: Color.black.opacity(isDark ? 0.18 : 0.05),
                    radius: 6,
                    x: 0,
                    y: 2
                )
            }
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: isDark
                                ? [Color.white.opacity(0.18), Color.white.opacity(0.05)]
                                : [Color.white.opacity(0.85), Color.black.opacity(0.06)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.65
                    )
            )
    }
}

// MARK: - Glowing Status Indicator & Badges

struct StatusDotView: View {
    let color: Color
    var size: CGFloat = 7
    var glowing: Bool = true

    var body: some View {
        ZStack {
            if glowing {
                Circle()
                    .fill(color.opacity(0.28))
                    .frame(width: size + 5, height: size + 5)
            }
            Circle()
                .fill(color)
                .frame(width: size, height: size)
                .shadow(color: glowing ? color.opacity(0.55) : .clear, radius: 2.5)
        }
    }
}

struct PillBadge: View {
    let text: String
    var tint: Color = .secondary

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .foregroundStyle(tint)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2)
            .background(
                Capsule(style: .continuous)
                    .fill(tint.opacity(colorScheme == .dark ? 0.18 : 0.13))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(tint.opacity(0.22), lineWidth: 0.5)
            )
    }
}

struct IconSquircleBadge: View {
    let systemImage: String
    let tint: Color
    var size: CGFloat = 26
    var iconSize: CGFloat = 12.5

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            tint.opacity(colorScheme == .dark ? 0.28 : 0.20),
                            tint.opacity(colorScheme == .dark ? 0.14 : 0.10),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                .strokeBorder(tint.opacity(0.28), lineWidth: 0.5)
            Image(systemName: systemImage)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(tint)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Spotlight-Style Search Bar

struct GlassSearchField: View {
    let placeholder: String
    @Binding var text: String

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6.5)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isDark ? Color.black.opacity(0.24) : Color.black.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(
                    isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.08),
                    lineWidth: 0.5
                )
        )
    }
}

// MARK: - Smooth Bezier Area Sparkline Chart

struct SparklineChartView: View {
    let values: [Int64]
    let tint: Color

    var body: some View {
        Canvas { context, size in
            guard size.width > 4, size.height > 4 else { return }
            let padded: [Double]
            if values.isEmpty {
                padded = Array(repeating: 0, count: 12)
            } else if values.count == 1 {
                padded = [0, Double(max(0, values[0]))]
            } else {
                padded = values.map { Double(max(0, $0)) }
            }

            let maxValue = max(padded.max() ?? 0, 1)
            let hasActivity = (padded.max() ?? 0) > 0
            let stepX = size.width / CGFloat(max(padded.count - 1, 1))
            let topPad: CGFloat = 3.5
            let bottomPad: CGFloat = 2.0
            let usableHeight = max(size.height - topPad - bottomPad, 1)

            let points: [CGPoint] = padded.enumerated().map { idx, val in
                let x = CGFloat(idx) * stepX
                let ratio = hasActivity ? CGFloat(val / maxValue) : 0.04
                let y = topPad + usableHeight * (1.0 - ratio)
                return CGPoint(x: x, y: y)
            }

            let linePath = Self.smoothCurvePath(through: points)

            var fillPath = linePath
            if let last = points.last, let first = points.first {
                fillPath.addLine(to: CGPoint(x: last.x, y: size.height))
                fillPath.addLine(to: CGPoint(x: first.x, y: size.height))
                fillPath.closeSubpath()
            }

            context.fill(
                fillPath,
                with: .linearGradient(
                    Gradient(colors: [
                        tint.opacity(hasActivity ? 0.32 : 0.08),
                        tint.opacity(0.01),
                    ]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )

            context.stroke(
                linePath,
                with: .color(tint.opacity(hasActivity ? 0.92 : 0.35)),
                style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round)
            )

            if hasActivity, let last = points.last {
                let glowRect = CGRect(x: last.x - 3.5, y: last.y - 3.5, width: 7, height: 7)
                context.fill(Path(ellipseIn: glowRect), with: .color(tint.opacity(0.30)))
                let dotRect = CGRect(x: last.x - 1.8, y: last.y - 1.8, width: 3.6, height: 3.6)
                context.fill(Path(ellipseIn: dotRect), with: .color(tint))
            }
        }
    }

    private static func smoothCurvePath(through points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        guard points.count > 1 else { return path }

        if points.count == 2 {
            path.addLine(to: points[1])
            return path
        }

        for i in 0..<(points.count - 1) {
            let p0 = points[max(i - 1, 0)]
            let p1 = points[i]
            let p2 = points[i + 1]
            let p3 = points[min(i + 2, points.count - 1)]

            let tension: CGFloat = 0.22
            let cp1 = CGPoint(
                x: p1.x + (p2.x - p0.x) * tension,
                y: min(max(p1.y + (p2.y - p0.y) * tension, min(p1.y, p2.y)), max(p1.y, p2.y))
            )
            let cp2 = CGPoint(
                x: p2.x - (p3.x - p1.x) * tension,
                y: min(max(p2.y - (p3.y - p1.y) * tension, min(p1.y, p2.y)), max(p1.y, p2.y))
            )
            path.addCurve(to: p2, control1: cp1, control2: cp2)
        }
        return path
    }
}
