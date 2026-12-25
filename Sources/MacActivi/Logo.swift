import AppKit
import SwiftUI

/// The Activi logo, an A made of two bars. App icon, menu bar and window all use this drawing.
struct Logo: View {
    var gap = LogoBar.gap
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let cyan = Color(.sRGB, red: 0.13, green: 0.87, blue: 0.93)
        // The navy of the logo would disappear on a dark background.
        let blue = scheme == .dark
            ? Color(.sRGB, red: 0.12, green: 0.42, blue: 0.72) : Color(.sRGB, red: 0.03, green: 0.16, blue: 0.35)
        ZStack {
            bar(.left, colors: [cyan, blue])
            bar(.right, colors: [blue, cyan])
        }
        .aspectRatio(LogoBar.aspectRatio, contentMode: .fit)
        .accessibilityHidden(true)
    }

    /// The color changes along the bar.
    private func bar(_ side: LogoBar.Side, colors: [Color]) -> some View {
        let bar = LogoBar(side: side, gap: gap)
        let ends = bar.ends.map { UnitPoint(x: $0.x / LogoBar.aspectRatio + 0.5, y: $0.y) }
        return bar.fill(LinearGradient(colors: colors, startPoint: ends[0], endPoint: ends[1]))
    }

    /// One color, which macOS adapts to the menu bar. The wider gap stays visible at this size.
    static func menuBarImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { frame in
            let height = 14.5, width = height * LogoBar.aspectRatio
            let area = CGRect(x: frame.midX - width / 2, y: frame.midY - height / 2, width: width, height: height)
            for side in [LogoBar.Side.left, .right] {
                NSBezierPath(cgPath: LogoBar(side: side, gap: 0.09).path(in: area).cgPath).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "MacActivi"
        return image
    }
}

struct LogoBar: Shape {
    enum Side { case left, right }

    let side: Side
    var gap = Self.gap

    /// All sizes refer to a height of 1. The top is at (0, 0), y points down.
    static let gap = 0.034
    static let aspectRatio = 2 * slope
    /// Sideways per step down, the same for all long edges.
    private static let slope = 0.545
    private static let width = 0.233
    /// The feet are cut at a slight angle.
    private static let foot = 0.122

    /// Where the bar starts at the top and ends at the bottom.
    fileprivate var ends: [CGPoint] {
        switch side {
        case .left: [.zero, CGPoint(x: -Self.slope, y: 1)]
        case .right: [Self.crossing(Self.width + gap), CGPoint(x: Self.slope, y: 1)]
        }
    }

    /// Where the outer edge on the right meets a line that is parallel to the left edge.
    private static func crossing(_ distance: Double) -> CGPoint {
        CGPoint(x: distance / 2, y: distance / 2 / slope)
    }

    private var corners: [CGPoint] {
        let x = (Self.slope - Self.width - Self.slope * Self.slope * Self.foot) / (1 - Self.slope * Self.foot)
        let inner = CGPoint(x: x, y: (x + Self.width) / Self.slope)
        switch side {
        case .left: return [ends[0], Self.crossing(Self.width), CGPoint(x: -inner.x, y: inner.y), ends[1]]
        case .right: return [ends[0], ends[1], inner, CGPoint(x: gap / 2, y: (Self.width + gap / 2) / Self.slope)]
        }
    }

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.addLines(corners.map { CGPoint(x: rect.midX + $0.x * rect.height, y: rect.minY + $0.y * rect.height) })
            path.closeSubpath()
        }
    }
}
