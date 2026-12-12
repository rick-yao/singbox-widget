import SwiftUI

public extension DelayTone {
    var color: Color {
        switch self {
        case .neutral: return .secondary
        case .good: return .green
        case .medium: return .orange
        case .bad: return .red
        }
    }
}

public extension MenuBarStatusIndicator {
    var color: Color {
        switch self {
        case .running: return .green
        case .connecting: return .orange
        case .stopped: return .secondary
        case .error: return .red
        case .noServer: return .secondary
        }
    }

    var title: String {
        switch self {
        case .running: return "运行中"
        case .connecting: return "连接中"
        case .stopped: return "未运行"
        case .error: return "连接异常"
        case .noServer: return "未配置"
        }
    }
}

struct SparklineChartView: View {
    let values: [Int64]
    let tint: Color

    var body: some View {
        Canvas { context, size in
            guard size.width > 2, size.height > 2 else { return }
            let count = max(values.count, 2)
            let padded: [Double]
            if values.isEmpty {
                padded = [0, 0]
            } else if values.count == 1 {
                padded = [0, Double(values[0])]
            } else {
                padded = values.map { Double(max(0, $0)) }
            }

            let maxValue = max(padded.max() ?? 0, 1)
            let stepX = size.width / CGFloat(max(count - 1, 1))
            let topPad: CGFloat = 2
            let bottomPad: CGFloat = 1
            let usableHeight = max(size.height - topPad - bottomPad, 1)

            var linePath = Path()
            for (idx, val) in padded.enumerated() {
                let x = CGFloat(idx) * stepX
                let ratio = CGFloat(val / maxValue)
                let y = topPad + usableHeight * (1.0 - ratio)
                if idx == 0 {
                    linePath.move(to: CGPoint(x: x, y: y))
                } else {
                    linePath.addLine(to: CGPoint(x: x, y: y))
                }
            }

            var fillPath = linePath
            fillPath.addLine(to: CGPoint(x: CGFloat(padded.count - 1) * stepX, y: size.height))
            fillPath.addLine(to: CGPoint(x: 0, y: size.height))
            fillPath.closeSubpath()

            context.fill(
                fillPath,
                with: .linearGradient(
                    Gradient(colors: [tint.opacity(0.28), tint.opacity(0.02)]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )
            context.stroke(
                linePath,
                with: .color(tint.opacity(0.9)),
                style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
            )
        }
    }
}

struct StatusDotView: View {
    let color: Color
    var size: CGFloat = 7

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
    }
}

struct CardContainer<Content: View>: View {
    let padding: CGFloat
    let content: Content

    init(padding: CGFloat = 10, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.75))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
    }
}

struct PillBadge: View {
    let text: String
    var tint: Color = .secondary

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule(style: .continuous)
                    .fill(tint.opacity(0.12))
            )
    }
}
