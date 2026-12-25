// Draws the pictures for the app icon into a folder. scripts/build.sh compiles this together with Logo.swift.
import AppKit
import SwiftUI

/// Follows the macOS icon grid for a size of 1024.
struct AppIcon: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 185, style: .continuous)
        Logo()
            .frame(height: 540)
            .offset(y: -18)
            .frame(width: 824, height: 824)
            .background(LinearGradient(colors: [.white, Color(.sRGB, white: 0.92)], startPoint: .top, endPoint: .bottom), in: shape)
            .overlay(shape.strokeBorder(.black.opacity(0.08), lineWidth: 2))
            .compositingGroup()
            .shadow(color: .black.opacity(0.3), radius: 12, y: 10)
            .frame(width: 1024, height: 1024)
    }
}

let folder = URL(filePath: CommandLine.arguments[1])
// No pictures with 16 and 32 pixels: macOS does not recognize the shape in them and adds a gray frame.
// It scales the larger ones down instead.
for name in ["32x32@2x", "128x128", "128x128@2x", "256x256", "256x256@2x", "512x512", "512x512@2x"] {
    let pixels = Int(name.prefix { $0 != "x" })! * (name.hasSuffix("@2x") ? 2 : 1)
    let renderer = ImageRenderer(content: AppIcon().environment(\.colorScheme, .light))
    renderer.scale = Double(pixels) / 1024
    guard let image = renderer.cgImage, image.width == pixels,
        let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { fatalError("The icon with \(pixels) pixels could not be drawn.") }
    try data.write(to: folder.appending(path: "icon_\(name).png"))
}
