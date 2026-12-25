// Draws the background of the DMG window for scripts/dmg.sh.
// The Finder puts the app at (150, 155) and the applications folder at (450, 155).
import AppKit
import SwiftUI

struct Background: View {
    var body: some View {
        ZStack {
            // Always bright, because the Finder writes the names in black on a picture, in dark mode too.
            LinearGradient(colors: [.white, Color(.sRGB, red: 0.84, green: 0.93, blue: 0.97)], startPoint: .top, endPoint: .bottom)
            Image(systemName: "arrow.right")
                .font(.system(size: 54, weight: .semibold))
                .foregroundStyle(Color(.sRGB, red: 0.08, green: 0.52, blue: 0.64))
                .position(x: 300, y: 150)
            VStack(spacing: 6) {
                Text("MacActivi auf den Ordner „Programme“ ziehen").font(.system(size: 17, weight: .semibold))
                Text("Zum Aktualisieren MacActivi vorher beenden und dann „Ersetzen“ wählen.").font(.system(size: 12))
            }
            .foregroundStyle(.black.opacity(0.8))
            .position(x: 300, y: 312)
        }
        .frame(width: 600, height: 400)
    }
}

let folder = URL(filePath: CommandLine.arguments[1])
for scale in [1, 2] {
    let renderer = ImageRenderer(content: Background())
    renderer.scale = Double(scale)
    guard let image = renderer.cgImage else { fatalError("The background could not be drawn.") }
    let bitmap = NSBitmapImageRep(cgImage: image)
    bitmap.size = NSSize(width: 600, height: 400)
    try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "background\(scale).png"))
}
