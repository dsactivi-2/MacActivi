import AppKit

// Target of scripts/selftest.sh. It writes everything that happens to it into a file next to itself,
// so the check does not have to believe what MacActivi reports.
// Copies whose bundle ID is on the block list show a magenta window on top of the canvas of the first one.

let isBlocked = Bundle.main.bundleIdentifier != "io.activi.macactivi.testapp"
let secret = "Geheimnis-4711"

final class Canvas: NSView {
    var clicks = 0, doubleClicks = 0, rightClicks = 0, dragged = 0.0, wheel = 0.0
    private var start = NSPoint.zero

    override func draw(_ dirtyRect: NSRect) {
        NSColor(srgbRed: 0, green: 0.8, blue: 0, alpha: 1).setFill()
        bounds.fill()
    }
    override func mouseDown(with event: NSEvent) {
        start = event.locationInWindow
        if event.clickCount == 2 { doubleClicks += 1 } else { clicks += 1 }
    }
    override func rightMouseDown(with event: NSEvent) { rightClicks += 1 }
    override func scrollWheel(with event: NSEvent) { wheel += event.scrollingDeltaY }
    override func mouseUp(with event: NSEvent) {
        let distance = hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y)
        if distance > 5 { dragged = distance }
    }
}

final class Delegate: NSObject, NSApplicationDelegate, NSTextFieldDelegate {
    private let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 520, height: 560), styleMask: [.titled, .closable], backing: .buffered,
        defer: false
    )
    private let field = NSTextField(), password = NSSecureTextField(), area = NSTextView()
    private let check = NSButton(checkboxWithTitle: "Haken", target: nil, action: nil)
    private let slider = NSSlider(value: 0, minValue: 0, maxValue: 10, target: nil, action: nil)
    private let stepper = NSStepper(), list = NSScrollView(), canvas = Canvas()
    private var pressed = 0, saved = 0
    private var written = Data()

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = isBlocked ? "Gesperrt" : "Testfenster"
        window.isReleasedWhenClosed = false
        let screen = NSScreen.screens[0].visibleFrame
        let origin = NSPoint(x: screen.midX - 260, y: screen.midY - 280)
        if isBlocked {
            window.styleMask = [.borderless]
            window.setFrame(NSRect(x: origin.x + 20, y: origin.y + 20, width: 220, height: 160), display: true)
            window.backgroundColor = NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)
            window.level = .floating
            window.contentView?.addSubview(NSTextField(labelWithString: secret))
            window.contentView?.subviews[0].frame = NSRect(x: 20, y: 60, width: 180, height: 24)
        } else {
            window.setFrameOrigin(origin)
            build()
        }
        window.makeKeyAndOrderFront(nil)
        makeMenu()
        write()
        Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { _ in MainActor.assumeIsolated { self.write() } }
    }

    private func build() {
        func add(_ view: NSView, _ label: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) {
            view.frame = NSRect(x: x, y: y, width: width, height: height)
            if !label.isEmpty { view.setAccessibilityLabel(label) }
            window.contentView?.addSubview(view)
        }
        add(NSButton(title: "Zähler", target: self, action: #selector(press)), "", 20, 510, 120, 30)
        add(check, "", 160, 510, 100, 30)
        add(stepper, "Stufe", 270, 510, 20, 30)
        add(slider, "Regler", 310, 510, 190, 30)
        add(field, "Textfeld", 20, 470, 230, 24)
        password.stringValue = secret
        add(password, "Passwort", 270, 470, 230, 24)

        area.isRichText = false
        area.isAutomaticQuoteSubstitutionEnabled = false
        area.isAutomaticTextCompletionEnabled = false
        area.setAccessibilityLabel("Textbereich")
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        add(scroll, "", 20, 200, 480, 250)
        area.frame = scroll.bounds
        area.isVerticallyResizable = true
        area.autoresizingMask = [.width]
        scroll.documentView = area

        canvas.setAccessibilityElement(true)
        canvas.setAccessibilityRole(.group)
        add(canvas, "Fläche", 20, 20, 220, 160)
        let rows = NSTextView(frame: NSRect(x: 0, y: 0, width: 220, height: 3000))
        rows.string = (1...150).map { "Reihe \($0)" }.joined(separator: "\n")
        rows.isEditable = false
        rows.setAccessibilityLabel("Reihen")
        list.hasVerticalScroller = true
        list.documentView = rows
        add(list, "Liste", 260, 20, 240, 160)
    }

    private func makeMenu() {
        let menu = NSMenu(title: "Test")
        menu.addItem(withTitle: "Sichern", action: #selector(save), keyEquivalent: "s").target = self
        let main = NSMenu()
        main.addItem(NSMenuItem())
        let item = NSMenuItem()
        item.submenu = menu
        main.addItem(item)
        NSApp.mainMenu = main
    }

    @objc private func press() { pressed += 1 }
    @objc private func save() { saved += 1 }

    private func write() {
        // Screen coordinates with the origin at the top left, as MacActivi uses them.
        func rect(_ frame: NSRect) -> [Double] {
            [frame.minX, NSScreen.screens[0].frame.maxY - frame.maxY, frame.width, frame.height].map { Double($0) }
        }
        let state: [String: Any] = [
            "pressed": pressed, "saved": saved, "check": check.state == .on, "slider": slider.doubleValue,
            "stepper": stepper.doubleValue, "field": field.stringValue, "area": area.string,
            "passwordUntouched": password.stringValue == secret, "clicks": canvas.clicks,
            "doubleClicks": canvas.doubleClicks, "rightClicks": canvas.rightClicks, "dragged": canvas.dragged,
            "wheel": canvas.wheel, "scrolled": Double(list.contentView.bounds.minY), "window": rect(window.frame),
            "canvas": rect(window.convertToScreen(canvas.frame)),
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: state, options: .sortedKeys), data != written else { return }
        written = data
        try? data.write(to: Bundle.main.bundleURL.deletingPathExtension().appendingPathExtension("json"), options: .atomic)
    }
}

let app = NSApplication.shared
let delegate = Delegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
