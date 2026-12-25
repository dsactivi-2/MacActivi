import AppKit
import MacActiviCore
import SwiftUI

if CommandLine.arguments.dropFirst().first == "mcp" {
    // Started by an MCP client: only pass messages on to the app, which holds the macOS permissions.
    exit(Bridge.run {
        let open = Process()
        open.executableURL = URL(filePath: "/usr/bin/open")
        open.arguments = ["-g", Bundle.main.bundlePath]
        try? open.run()
    })
}

#if SELFTEST
if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "selftest" {
    let folder = URL(filePath: CommandLine.arguments[2])
    NSApplication.shared.setActivationPolicy(.accessory)
    Task {
        let report = await SelfTest(folder: folder).run()
        try? report.write(to: folder.appending(path: "ergebnis.txt"), atomically: true, encoding: .utf8)
        exit(0)
    }
    NSApplication.shared.run()
}
#endif

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private let mark = PointerMark()
    private var model: AppModel!
    private var overlay: OverlayPanel!
    private var settings: NSWindow?
    private var statusItem: NSStatusItem!
    private var shortcuts: GlobalShortcuts!
    private var escape: DoubleEscape!
    private var server: SocketServer!
    private var holding: Task<Void, Never>?
    private var isHeld = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        Preferences.takeOver()
        model = AppModel(hooks: Computer.Hooks(
            willAct: { [weak self] point in await self?.mark.show(at: point) },
            pointerInUse: { [weak self] inUse in await self?.setClickThrough(inUse) }
        ))
        overlay = OverlayPanel(model: model)
        model.showOverlay = { [weak self] in self?.overlay.show(focused: false) }
        model.showSettings = { [weak self] in self?.openSettings() }
        model.releaseKeyboard = { [weak self] in self?.overlay.releaseKeyboard() }
        model.onShortcutChange = { [weak self] in self?.registerShortcuts() }

        NSApp.mainMenu = makeMainMenu()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "cursorarrow.rays", accessibilityDescription: "MacActivi")
        statusItem.menu = makeStatusMenu()

        shortcuts = GlobalShortcuts { [weak self] action, isDown in
            switch action {
            case .window: self?.windowShortcutChanged(isDown)
            case .conversation: if isDown { self?.toggleConversation() }
            case .stop: if isDown { self?.emergencyStop() }
            }
        }
        registerShortcuts()
        escape = DoubleEscape { [weak self] in self?.model.stop() }

        let model = model!
        server = SocketServer(server: MCPServer { call, client in await model.runMCP(call, client: client) })
        do {
            try server.start()
        } catch is SocketServer.AlreadyRunning {
            NSApp.terminate(nil)
            return
        } catch {
            show(problem: error.localizedDescription)
        }
        if model.preferences[model.preferences.provider].model.isEmpty { openSettings() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        overlay.show(focused: true)
        return false
    }

    // MARK: - Shortcuts

    private func registerShortcuts() {
        shortcuts.unregisterAll()
        // While the user chooses new keys, the current ones must not trigger anything.
        guard model.recordingShortcut == nil else { return }
        for action in ShortcutAction.allCases {
            guard let shortcut = model.preferences[action], !shortcuts.register(shortcut, for: action) else { continue }
            show(problem: "\(shortcut.title) lässt sich nicht benutzen. Bitte in den Einstellungen einen anderen Kurzbefehl wählen.")
        }
    }

    /// A short press opens the window, holding the keys records speech.
    private func windowShortcutChanged(_ isDown: Bool) {
        holding?.cancel()
        if isDown {
            holding = Task {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                isHeld = true
                model.startListening(held: true)
            }
        } else if isHeld {
            isHeld = false
            model.finishListening()
        } else if overlay.isVisible, overlay.isKeyWindow {
            overlay.orderOut(nil)
        } else {
            overlay.show(focused: true)
        }
    }

    // MARK: - Windows and menus

    private func setClickThrough(_ on: Bool) {
        overlay.ignoresMouseEvents = on
        settings?.ignoresMouseEvents = on
    }

    private func show(problem: String) {
        let alert = NSAlert()
        alert.messageText = problem
        NSApp.activate()
        alert.runModal()
    }

    @objc private func openOverlay() { overlay.show(focused: true) }
    @objc private func newConversation() {
        model.newConversation()
        overlay.show(focused: true)
    }
    @objc private func toggleConversation() { model.toggleConversation() }
    @objc private func emergencyStop() { model.emergencyStop() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleConversation) {
            item.title = model.isConversing ? "Gespräch beenden" : "Gespräch starten"
        }
        return true
    }

    @objc private func openSettings() {
        if settings == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            window.title = "MacActivi"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settings = window
        }
        NSApp.activate()
        settings?.makeKeyAndOrderFront(nil)
    }

    private func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Öffnen", action: #selector(openOverlay), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Neue Unterhaltung", action: #selector(newConversation), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Gespräch starten", action: #selector(toggleConversation), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Notausstopp", action: #selector(emergencyStop), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Einstellungen …", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "MacActivi beenden", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        return menu
    }

    /// Never visible, but without it cmd+C, cmd+V and the like do not work in text fields.
    private func makeMainMenu() -> NSMenu {
        let edit = NSMenu(title: "Bearbeiten")
        edit.addItem(withTitle: "Widerrufen", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Wiederholen", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "Ausschneiden", action: #selector(NSText.cut), keyEquivalent: "x")
        edit.addItem(withTitle: "Kopieren", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Einsetzen", action: #selector(NSText.paste), keyEquivalent: "v")
        edit.addItem(withTitle: "Alles auswählen", action: #selector(NSText.selectAll), keyEquivalent: "a")
        let window = NSMenu(title: "Fenster")
        window.addItem(withTitle: "Schließen", action: #selector(NSWindow.performClose), keyEquivalent: "w")

        let main = NSMenu()
        main.addItem(NSMenuItem())
        for menu in [edit, window] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        return main
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
