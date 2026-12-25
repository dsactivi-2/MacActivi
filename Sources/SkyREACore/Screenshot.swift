import AppKit
import ImageIO
@preconcurrency import ScreenCaptureKit
import UniformTypeIdentifiers

/// Maps pixels of a screenshot back to points on the screen.
struct Shot: Sendable {
    let frame: CGRect
    let width: Int
    let height: Int

    func screenPoint(x: Double, y: Double) -> CGPoint? {
        guard x >= 0, y >= 0, x <= Double(width), y <= Double(height) else { return nil }
        return CGPoint(
            x: frame.minX + x * frame.width / Double(width),
            y: frame.minY + y * frame.height / Double(height)
        )
    }
}

enum Screenshot {
    /// Captures a single window, also when other windows cover it.
    static func capture(pid: pid_t, frame: CGRect) async throws -> (shot: Shot, jpeg: Data)? {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        func distance(_ other: CGRect) -> CGFloat {
            abs(other.minX - frame.minX) + abs(other.minY - frame.minY)
                + abs(other.width - frame.width) + abs(other.height - frame.height)
        }
        let window = content.windows
            .filter { $0.owningApplication?.processID == pid && distance($0.frame) < 8 }
            .min { distance($0.frame) < distance($1.frame) }
        guard let window else { return nil }

        let filter = SCContentFilter(desktopIndependentWindow: window)
        let scale = CGFloat(filter.pointPixelScale)
        let size = ImageSize.fit(
            width: Int((window.frame.width * scale).rounded()), height: Int((window.frame.height * scale).rounded())
        )
        let configuration = SCStreamConfiguration()
        configuration.width = size.width
        configuration.height = size.height
        configuration.scalesToFit = true
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        configuration.includeChildWindows = false

        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        guard let jpeg = encode(image) else { return nil }
        return (Shot(frame: window.frame, width: image.width, height: image.height), jpeg)
    }

    private static func encode(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard
            let target = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.75] as CFDictionary)
        return CGImageDestinationFinalize(target) ? data as Data : nil
    }
}
