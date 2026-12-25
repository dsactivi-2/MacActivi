import AppKit
import SwiftUI

/// Floating window that takes keyboard input without activating the app.
final class OverlayPanel: NSPanel {
    init(model: AppModel) {
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true
        )
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        let controller = NSHostingController(rootView: OverlayView(model: model))
        controller.sizingOptions = .preferredContentSize
        contentViewController = controller
    }

    override var canBecomeKey: Bool { true }

    private var wasPlaced = false

    func show(focused: Bool) {
        if !wasPlaced {
            wasPlaced = true
            layoutIfNeeded()
            let mouse = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
            if let area = screen?.visibleFrame { setFrameTopLeftPoint(NSPoint(x: area.maxX - frame.width - 8, y: area.maxY - 8)) }
        }
        if focused { makeKeyAndOrderFront(nil) } else { orderFrontRegardless() }
    }

    /// Gives keyboard focus back to the app in front, but stays visible.
    func releaseKeyboard() {
        guard isKeyWindow else { return }
        orderOut(nil)
        orderFrontRegardless()
    }

    override func cancelOperation(_ sender: Any?) {
        orderOut(nil)
    }
}

/// Shows for a moment where the agent acts. Clicks pass through.
final class PointerMark: NSPanel {
    private var fading: Task<Void, Never>?
    private static let size: CGFloat = 44

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: Self.size, height: Self.size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true
        )
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        contentView = NSHostingView(
            rootView: Circle().strokeBorder(.tint, lineWidth: 4).background(Circle().fill(.tint.opacity(0.2))).padding(4)
        )
    }

    /// `point` has its origin at the top left of the main display.
    func show(at point: CGPoint) async {
        guard let main = NSScreen.screens.first else { return }
        let origin = NSPoint(x: point.x - Self.size / 2, y: main.frame.maxY - point.y - Self.size / 2)
        fading?.cancel()
        if isVisible {
            let target = NSRect(origin: origin, size: frame.size)
            await NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                animator().setFrame(target, display: true)
            }
        } else {
            setFrameOrigin(origin)
            orderFrontRegardless()
        }
        fading = Task {
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { orderOut(nil) }
        }
    }
}
