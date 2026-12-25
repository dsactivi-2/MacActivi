import Foundation
import Testing
@testable import MacActivi

@Suite @MainActor struct LogoTests {
    @Test(arguments: [LogoBar.gap, 0.07, 0.09]) func barsFillTheFrameAndStayApart(gap: Double) {
        let frame = CGRect(x: 10, y: 20, width: 100 * LogoBar.aspectRatio, height: 100)
        let left = LogoBar(side: .left, gap: gap).path(in: frame), right = LogoBar(side: .right, gap: gap).path(in: frame)
        let both = left.boundingRect.union(right.boundingRect)
        #expect(abs(both.minX - frame.minX) < 0.01 && abs(both.maxX - frame.maxX) < 0.01)
        #expect(abs(both.minY - frame.minY) < 0.01 && abs(both.maxY - frame.maxY) < 0.01)
        #expect(!left.cgPath.intersects(right.cgPath))
    }

    @Test func menuBarImageAdaptsToTheMenuBar() {
        #expect(Logo.menuBarImage().isTemplate)
    }
}
