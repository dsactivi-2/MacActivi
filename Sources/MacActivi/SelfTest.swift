#if SELFTEST
import AppKit
import Carbon.HIToolbox
import MacActiviCore

/// Runs every tool, the block list and the emergency stop against the test apps of scripts/selftest.sh.
/// Only part of the build that this script makes. The shipped app does not contain it.
final class SelfTest {
    private let folder: URL
    private let model: AppModel
    private var shortcuts: GlobalShortcuts!
    private var escape: DoubleEscape!
    private var report: [String] = []
    private var failures = 0
    /// Clicks and keys of the user, who got in the way of the check.
    private var disturbances = 0
    /// Escape of the user can trigger the stop, which would then look as if the check had done it.
    private var foreignEscapes = 0
    private var errors = 0
    /// Everything a model would have seen.
    private var transcript = ""
    private var shotWidth = 0.0

    private var app: String { path("Testfenster") }
    private var vault: String { path("Testtresor") }
    private var terminal: String { path("Testterminal") }
    private func path(_ name: String) -> String { folder.appending(path: name + ".app").path }

    init(folder: URL) {
        self.folder = folder
        var preferences = Preferences()
        preferences.allowsMCP = true
        model = AppModel(hooks: Computer.Hooks(), preferences: preferences)
        shortcuts = GlobalShortcuts { [model] action, isDown in if action == .stop, isDown { model.emergencyStop() } }
        escape = DoubleEscape { [model] in model.stop() }
    }

    func run() async -> String {
        guard AXIsProcessTrusted(), CGPreflightScreenCaptureAccess() else {
            return "ABGEBROCHEN: Bedienungshilfen oder Bildschirmaufnahme sind nicht freigegeben."
        }
        await waitForIdleUser()
        await answerScreenRecordingQuestion()
        let kinds: NSEvent.EventTypeMask = [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel]
        let monitor = NSEvent.addGlobalMonitorForEvents(matching: kinds) { [weak self] event in
            let marker = event.cgEvent?.getIntegerValueField(.eventSourceUserData)
            guard let self, marker != Input.marker, marker != Self.marker else { return }
            disturbances += 1
            if event.type == .keyDown, event.keyCode == UInt16(kVK_Escape) { foreignEscapes += 1 }
        }
        defer { monitor.map(NSEvent.removeMonitor) }
        await tools()
        await passwords()
        await emergencyStop()
        await blockedApps()
        check("Geheimtext taucht in keiner Antwort auf", !transcript.contains("4711"))
        let passed = report.count { $0.hasPrefix("✔") }
        let foreign = "\(disturbances) Klicks oder Tasten kamen während der Prüfung von außen"
        if foreignEscapes > 0 || (failures > 0 && disturbances > 0) {
            report.append("UNGÜLTIG: \(failures) Fehler, aber \(foreign), davon \(foreignEscapes) Escape. Bitte wiederholen.")
        } else if failures > 0 {
            report.append("FEHLER: \(failures)")
        } else {
            // Input of the user breaks checks, it does not make them pass.
            report.append("ALLES BESTANDEN: \(passed)" + (disturbances > 0 ? " (\(foreign))" : ""))
        }
        return report.joined(separator: "\n")
    }

    // MARK: - Tools

    private func tools() async {
        report.append("\nFunktionen")
        errors = 0
        var output = await call("list_apps", [:])
        check("list_apps: nennt laufende Apps", output.text.contains("Finder"))
        output = await call("read_app")
        check("read_app: öffnet die App und liest sie", output.text.contains("Zähler") && output.jpeg != nil, output.text)

        for finder in NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder") {
            AXUIElementSetAttributeValue(
                AXUIElementCreateApplication(finder.processIdentifier), kAXFrontmostAttribute as CFString, kCFBooleanTrue
            )
            await pause(500)
        }
        await call("click", ["element": await number("Button \"Zähler\"")])
        let front = NSWorkspace.shared.frontmostApplication
        check("click: Knopf im Hintergrund, ohne die App nach vorn zu holen", state["pressed"] as? Int == 1 && front?.bundleIdentifier != "io.activi.macactivi.testapp", "\(state["pressed"] ?? "") \(front?.localizedName ?? "?")")

        await call("click", ["element": await number("CheckBox \"Haken\"")])
        check("click: Häkchen", state["check"] as? Bool == true)
        output = await call("click", point("canvas"))
        check("click: Stelle im Screenshot", state["clicks"] as? Int == 1, "\(state["clicks"] ?? "") \(output.text.prefix(200))")
        await call("click", point("canvas").merging(["button": "right"]) { $1 })
        check("click: rechte Maustaste", state["rightClicks"] as? Int == 1)
        await call("click", point("canvas").merging(["count": 2]) { $1 })
        check("click: Doppelklick", state["doubleClicks"] as? Int == 1)

        let from = point("canvas", 0.2, 0.5), to = point("canvas", 0.8, 0.5)
        await call("drag", ["from_x": from["x"]!, "from_y": from["y"]!, "to_x": to["x"]!, "to_y": to["y"]!])
        check("drag: Ziehen", abs((state["dragged"] as? Double ?? 0) - 132) < 8, "\(state["dragged"] ?? "")")

        // The same place, named the way other models do it.
        let computer = Computer(), pixel = point("canvas"), size = state["window"] as? [Double] ?? [0, 0, 1, 1]
        func click(_ scale: PointScale?, _ x: Double, _ y: Double) async -> ToolOutput {
            _ = await computer.execute(ToolCall(id: "", name: "read_app", arguments: ["app": .string(app)]))
            let call = ToolCall(id: "", name: "click", arguments: ["app": .string(app), "x": .number(x), "y": .number(y)])
            let output = await computer.execute(call, options: Computer.Options(scale: scale))
            await pause(80)
            return output
        }
        let before = state["clicks"] as? Int ?? 0
        let x = (pixel["x"]?.double ?? 0) / shotWidth * 1000
        let y = (pixel["y"]?.double ?? 0) / (shotWidth * size[3] / size[2]) * 1000
        output = await click(.grid(1000), x, y)
        check("click: Stelle im Raster 0 bis 1000", state["clicks"] as? Int == before + 1, output.text)
        output = await click(nil, x, y)
        check("click: Stelle abgelehnt, wenn das Modell nicht trifft", output.isError && state["clicks"] as? Int == before + 1, output.text)

        output = await call("scroll", ["element": await number("\"Reihen\""), "direction": "down"])
        check("scroll: eine Seite nach unten", (state["scrolled"] as? Double ?? 0) > 80, "\(state["scrolled"] ?? "") \(output.text)")

        // The list is 160 points high. A page may be a little shorter, so that a line stays visible.
        let first = state["scrolled"] as? Double ?? 0
        await call("scroll", ["element": await number("\"Reihen\""), "direction": "down", "pages": 2])
        let second = state["scrolled"] as? Double ?? 0
        await call("scroll", ["element": await number("\"Reihen\""), "direction": "up", "pages": 2])
        let third = state["scrolled"] as? Double ?? 0
        await call("scroll", ["element": await number("\"Reihen\""), "direction": "up", "pages": 3])
        let top = state["scrolled"] as? Double
        let steps = "\(first), \(second), \(third), \(top ?? -1)"
        check("scroll: zwei Seiten hinunter und zurück (\(steps))", abs(second - first - 288) < 40 && abs(third - first) < 40)
        check("scroll: bis zum Anfang", top == 0)
        await call("scroll", ["element": await number("\"Fläche\""), "direction": "down", "pages": 2])
        check("scroll: Mausrad, wo es keinen Rollbalken gibt", state["wheel"] as? Double == -288, "\(state["wheel"] ?? "")")
        output = await call("scroll", ["element": .null, "direction": "down"])
        check("scroll: ganzes Fenster, wenn das Element leer ist", !output.isError, output.text)

        await call("set_value", ["element": await number("\"Regler\""), "value": "7"])
        check("set_value: Regler", state["slider"] as? Double == 7)
        await call("set_value", ["element": await number("\"Textfeld\""), "value": "Hallo Welt"])
        check("set_value: Textfeld", state["field"] as? String == "Hallo Welt")
        await call("select_text", ["element": await number("\"Textfeld\""), "text": "Welt"])
        await call("type_text", ["text": "Größe"])
        check("select_text und type_text: ersetzt die Markierung", state["field"] as? String == "Hallo Größe", "\(state["field"] ?? "")")

        await call("click", ["element": await number("\"Textbereich\"")])
        await call("type_text", ["text": "Äpfel\nBrot 🍞"])
        check("type_text: mehrere Zeilen über die Tastatur", state["area"] as? String == "Äpfel\nBrot 🍞", "\(state["area"] ?? "")")
        await call("press_key", ["key": "cmd+s"])
        check("press_key: ⌘S", state["saved"] as? Int == 1)
        await call("click", ["element": await number("Menu \"Test\"")])
        await call("click", ["element": await number("\"Sichern\"")])
        check("click: Menüeintrag", state["saved"] as? Int == 2)
        await call("run_action", ["element": await number("\"Stufe\""), "action": "Increment"])
        check("run_action: Stufe erhöhen", state["stepper"] as? Double == 1)
        let start = Date()
        await call("wait", ["seconds": 1])
        check("wait: wartet", Date().timeIntervalSince(start) >= 1)
        check("keine Funktion hat einen Fehler gemeldet", errors == 0, "\(errors)")
    }

    // MARK: - Protection

    private func passwords() async {
        report.append("\nPasswortfelder")
        let output = await call("read_app")
        check("wird als Passwortfeld erkannt, Inhalt fehlt", output.text.contains("\"Passwort\" password"), output.text)
        let field = await number("\"Passwort\"")
        await call("click", ["element": field])
        for (name, arguments) in [
            ("type_text", ["text": "x"]), ("press_key", ["key": "a"]), ("press_key", ["key": "cmd+v"]),
            ("press_key", ["key": "Delete"]), ("set_value", ["element": field, "value": "x"]),
        ] as [(String, [String: JSON])] {
            let output = await call(name, arguments)
            check("\(name) \(arguments["key"]?.string ?? "") wird abgelehnt", output.isError && output.text.contains("password field"), output.text)
        }
        check("Inhalt ist unverändert", state["passwordUntouched"] as? Bool == true)
        await call("press_key", ["key": "Tab"])
    }

    private func blockedApps() async {
        report.append("\nSperrliste")
        var output = await call("read_app", app: vault)
        await pause(1500)
        check("gesperrte App wird nicht geöffnet", output.isError && running("com.bitwarden.macactivitest") == nil, output.text)

        await open(vault)
        let names = [vault, "com.bitwarden.macactivitest", "Testtresor", " TESTTRESOR "]
        for name in names {
            let output = await call("read_app", app: name)
            check("laufende App gesperrt, angesprochen als „\(URL(filePath: name).lastPathComponent)“", output.text == "Password managers are blocked.", output.text)
        }
        let point = point("canvas")
        for tool in ToolSpec.all where tool.name != "list_apps" {
            let arguments = point.merging([
                "element": 1, "text": "x", "key": "a", "value": "x", "action": "Press", "direction": "down", "seconds": 1,
                "from_x": 1, "from_y": 1, "to_x": 2, "to_y": 2,
            ]) { old, _ in old }
            let output = await call(tool.name, arguments, app: vault)
            check("\(tool.name) an gesperrter App", output.text == "Password managers are blocked.", output.text)
        }

        // The blocked app covers the canvas of the allowed one.
        let clicks = state["clicks"] as? Int
        output = await call("read_app")
        let colors = colors(in: output.jpeg)
        check("Screenshot zeigt die gesperrte App nicht", colors.magenta == 0 && colors.green > 1000, "\(colors)")
        output = await call("click", point)
        check("Klick durch eine gesperrte App hindurch wird abgelehnt", output.text.contains("covers this point") && state["clicks"] as? Int == clicks, output.text)

        output = await call("read_app", app: Bundle.main.bundleIdentifier!)
        check("bedient sich nicht selbst", output.text == "MacActivi does not control itself.", output.text)

        let computer = Computer()
        func read() async -> ToolOutput {
            await computer.execute(ToolCall(id: "", name: "read_app", arguments: ["app": .string(terminal)]))
        }
        output = await read()
        check("Terminal ab Werk gesperrt", output.isError && running("org.tabby.macactivitest") == nil, output.text)
        await computer.configure(policy: Policy(allowTerminals: true))
        output = await read()
        check("Terminal nach Freigabe lesbar", !output.isError, output.text)
        await computer.configure(policy: Policy())
        output = await read()
        check("Terminal nach Entzug sofort wieder gesperrt, auch wenn es läuft", output.isError, output.text)
    }

    // MARK: - Emergency stop

    private func emergencyStop() async {
        report.append("\nNotausstopp")
        let old = Shortcut(code: kVK_F13, modifiers: controlKey | optionKey)
        let isRegistered = shortcuts.register(old, for: .stop)
        check("Tasten sind frei: \(Shortcut.standardStop.title)", shortcuts.register(.standardStop, for: .stop))
        Self.press(kVK_F13, [.maskControl, .maskAlternate])
        await pause(300)
        check("nach dem Ändern wirkt die alte Notaus-Taste nicht mehr", isRegistered && !model.isMCPPaused)
        await stopWhileTyping("Notaus-Taste") { Self.press(kVK_Escape, [.maskControl, .maskAlternate]) }
        check("Notaus-Taste sperrt MCP", model.isMCPPaused)
        let output = await call("press_key", ["key": "cmd+s"])
        check("danach wird nichts mehr angenommen", output.text.contains("Do not try again") && state["saved"] as? Int == 2, output.text)
        model.resumeMCP()

        await stopWhileTyping("Zweimal Escape") {
            Self.press(kVK_Escape, [])
            await self.pause(120)
            Self.press(kVK_Escape, [])
        }
        model.resumeMCP()

        // Three calls at once: one runs, two wait for their turn.
        let calls = (1...3).map { _ in Task { await self.call("wait", ["seconds": 5]) } }
        await pause(600)
        let start = Date()
        model.emergencyStop()
        var stopped = 0
        for call in calls where await call.value.isError { stopped += 1 }
        check("bricht auch wartende Aufträge ab", stopped == 3 && Date().timeIntervalSince(start) < 1.5, "\(stopped)")
        model.resumeMCP()

        // The stop arrives while the app is still opening. The key must not follow.
        running("io.activi.macactivi.testapp")?.forceTerminate()
        await pause(800)
        let opening = Task { await self.call("press_key", ["key": "cmd+s"]) }
        await pause(60)
        model.emergencyStop()
        let result = await opening.value
        await pause(2500)
        check("keine Aktion mehr, wenn die App beim Stopp noch öffnet", result.isError && state["saved"] as? Int == 0, "\(result.text) \(state["saved"] ?? "")")
        model.resumeMCP()
        await call("read_app")
    }

    private func stopWhileTyping(_ name: String, _ stop: () async -> Void) async {
        await call("click", ["element": await number("\"Textbereich\"")])
        await call("set_value", ["element": await number("\"Textbereich\""), "value": ""])
        let text = (1...400).map { "Zeile \($0)" }.joined(separator: "\n")
        let typing = Task { await self.call("type_text", ["text": .string(text)]) }
        await pause(1500)
        let before = (state["area"] as? String ?? "").count
        let start = Date()
        await stop()
        let output = await typing.value
        let duration = Date().timeIntervalSince(start)
        await pause(300)
        let after = (state["area"] as? String ?? "").count
        await pause(1000)
        let later = (state["area"] as? String ?? "").count
        check(
            "\(name) bricht das Schreiben ab (\(String(format: "%.2f", duration)) s, \(after) von \(text.count) Zeichen)",
            before > 0 && after < text.count && later == after && duration < 1 && output.text == "Stopped by the user.",
            "\(before) \(after) \(later) \(output.text.prefix(80))"
        )
    }

    /// Tells own key presses from those of the user. Not `Input.marker`, because the stop ignores that one.
    private static let marker = Input.marker + 1

    /// Real key press as the keyboard would send it, so it takes the same way through macOS.
    private static func press(_ code: Int, _ flags: CGEventFlags) {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: CGKeyCode(code), keyDown: down)
            event?.flags = flags
            event?.setIntegerValueField(.eventSourceUserData, value: marker)
            event?.post(tap: .cghidEventTap)
        }
    }

    // MARK: - Helpers

    /// About once a month macOS asks whether the app may really see the screen. The question appears with the
    /// first screenshot and stays in front until the user answers it.
    private func answerScreenRecordingQuestion() async {
        await call("read_app")
        await pause(1500)
        func isOpen() -> Bool { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.UserNotificationCenter" }
        guard isOpen() else { return }
        for _ in 0..<600 where isOpen() { await pause(500) }
        await waitForIdleUser()
    }

    private func waitForIdleUser() async {
        guard let any = CGEventType(rawValue: ~0) else { return }
        for _ in 0..<600 where CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: any) < 6 { await pause(500) }
    }

    @discardableResult
    private func call(_ name: String, _ arguments: [String: JSON] = [:], app: String? = nil) async -> ToolOutput {
        var arguments = arguments
        arguments["app"] = .string(app ?? self.app)
        let output = await model.runMCP(ToolCall(id: "", name: name, arguments: .object(arguments)), client: "selftest")
        transcript += output.text + "\n"
        if output.isError { errors += 1 }
        if let match = output.text.firstMatch(of: /Screenshot: (\d+) x/) { shotWidth = Double(match.1) ?? 0 }
        // The test app reports its state every 30 ms.
        await pause(80)
        return output
    }

    /// Element number from a fresh, complete state.
    private func number(_ label: String) async -> JSON {
        let computer = "\(UUID())"
        let output = await model.runMCP(ToolCall(id: "", name: "read_app", arguments: ["app": .string(app)]), client: computer)
        transcript += output.text + "\n"
        let line = output.text.split(separator: "\n").first { $0.contains(label) }
        guard let number = line?.split(separator: " ").first.flatMap({ Int($0) }) else {
            check("Element \(label) gefunden", false, output.text)
            return -1
        }
        return .int(number)
    }

    /// Screenshot coordinates of a point inside an area of the test app.
    private func point(_ area: String, _ x: Double = 0.5, _ y: Double = 0.5) -> [String: JSON] {
        guard let window = state["window"] as? [Double], let area = state[area] as? [Double] else { return [:] }
        let scale = shotWidth / window[2]
        let horizontal: Double = (area[0] + area[2] * x - window[0]) * scale
        let vertical: Double = (area[1] + area[3] * y - window[1]) * scale
        return ["x": .number(horizontal), "y": .number(vertical)]
    }

    private var state: [String: Any] {
        guard let data = try? Data(contentsOf: folder.appending(path: "Testfenster.json")) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    private func colors(in jpeg: Data?) -> (green: Int, magenta: Int) {
        guard let jpeg, let image = NSBitmapImageRep(data: jpeg) else { return (0, -1) }
        var green = 0, magenta = 0
        for y in stride(from: 0, to: image.pixelsHigh, by: 3) {
            for x in stride(from: 0, to: image.pixelsWide, by: 3) {
                guard let color = image.colorAt(x: x, y: y) else { continue }
                let (r, g, b) = (color.redComponent, color.greenComponent, color.blueComponent)
                if g > 0.6, r < 0.5, b < 0.5 { green += 1 }
                if r > 0.8, g < 0.4, b > 0.8 { magenta += 1 }
            }
        }
        return (green, magenta)
    }

    private func running(_ id: String) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: id).first { !$0.isTerminated }
    }

    private func open(_ path: String) async {
        _ = try? await NSWorkspace.shared.openApplication(at: URL(filePath: path), configuration: NSWorkspace.OpenConfiguration())
        await pause(1200)
    }

    private func pause(_ milliseconds: Int) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }

    private func check(_ name: String, _ passed: Bool, _ detail: String = "") {
        report.append((passed ? "✔ " : "✘ ") + name + (passed || detail.isEmpty ? "" : "\n    " + detail.prefix(600)))
        if !passed { failures += 1 }
    }
}
#endif
