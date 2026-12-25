import AppKit
import ApplicationServices

struct ToolError: Error {
    let message: String
    let notice: String?

    init(_ message: String, notice: String? = nil) {
        self.message = message
        self.notice = notice
    }

    init(_ block: Policy.Block) { self.init(block.message, notice: block.notice) }
}

/// Runs the tools against real apps. Calls are handled strictly one after another.
public actor Computer {
    public struct Hooks: Sendable {
        /// The agent is about to act at this point (origin top left).
        public var willAct: @Sendable (CGPoint) async -> Void
        /// `true` while the real pointer is in use. Own windows have to let clicks through.
        public var pointerInUse: @Sendable (Bool) async -> Void

        public init(
            willAct: @escaping @Sendable (CGPoint) async -> Void = { _ in },
            pointerInUse: @escaping @Sendable (Bool) async -> Void = { _ in }
        ) {
            self.willAct = willAct
            self.pointerInUse = pointerInUse
        }
    }

    /// What a client of the tools needs in return.
    public struct Options: Sendable {
        /// `false` for models that cannot read images.
        public var screenshots: Bool
        /// Always return the complete state instead of the changes.
        public var fullState: Bool
        /// Changes are tracked per client, because each one has seen different states.
        public var client: String
        /// How the client names points in a screenshot. `nil` turns off clicks by position.
        public var scale: PointScale?

        public init(
            screenshots: Bool = true, fullState: Bool = false, client: String = "app", scale: PointScale? = .pixels
        ) {
            self.screenshots = screenshots
            self.fullState = fullState
            self.client = client
            self.scale = scale
        }
    }

    private final class Target {
        let app: NSRunningApplication
        let pid: pid_t
        let name: String
        let root: Element
        var reader = TreeReader()
        /// Last state per client.
        var seen: [String: [TreeLine]] = [:]
        var shot: Shot?

        init(app: NSRunningApplication) {
            self.app = app
            pid = app.processIdentifier
            name = app.localizedName ?? app.bundleIdentifier ?? "\(app.processIdentifier)"
            root = Element.app(app.processIdentifier)
        }

        var window: Element? {
            for attribute in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
                if let window = root.element(attribute) { return window }
            }
            return root.elements(kAXWindowsAttribute).first
        }
    }

    private var policy: Policy
    private let hooks: Hooks
    private var targets: [pid_t: Target] = [:]
    private var hasJustOpened = false
    private var last: Task<Void, Never>?

    public init(policy: Policy = Policy(), hooks: Hooks = Hooks()) {
        self.policy = policy
        self.hooks = hooks
        // On the system-wide element this sets the default for all accessibility calls of this process.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 2)
    }

    public func configure(policy: Policy) {
        self.policy = policy
    }

    /// Drops what a client has seen, so its next state is complete again.
    public func forgetStates(client: String) {
        for target in targets.values { target.seen[client] = nil }
    }

    /// Cancelling the calling task stops the tool. If it still waits for its turn, it does nothing when the turn comes.
    public func execute(_ call: ToolCall, options: Options = Options()) async -> ToolOutput {
        let previous = last
        let task = Task { () -> ToolOutput in
            await previous?.value
            return await self.run(call, options)
        }
        last = Task { _ = await task.value }
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    private func run(_ call: ToolCall, _ options: Options) async -> ToolOutput {
        do {
            try Task.checkCancellation()
            guard let arguments = call.arguments else { throw ToolError("The arguments are not a valid JSON object.") }
            guard AXIsProcessTrusted() else {
                throw ToolError(
                    "MacActivi has no Accessibility permission. The user has to allow it in System Settings.",
                    notice: "Die Freigabe für die Bedienungshilfen fehlt."
                )
            }
            if Self.isScreenLocked { throw ToolError("The Mac is locked.", notice: "Der Mac ist gesperrt.") }
            if call.name == "list_apps" { return ToolOutput(text: listApps()) }
            guard ToolSpec.all.contains(where: { $0.name == call.name }) else {
                throw ToolError("Unknown tool \(call.name).")
            }

            hasJustOpened = false
            let target = try await target(named: try text("app", arguments))
            if hasJustOpened { await settle(target) }
            if call.name == "read_app" { return await state(of: target, options, full: true) }
            // Waiting for the app swallows a stop. Without this check the action would still happen.
            try Task.checkCancellation()
            try await perform(call.name, arguments, on: target, options.scale)
            await settle(target)
            return await state(of: target, options, full: options.fullState)
        } catch let error as ToolError {
            return .failure(error.message, notice: error.notice)
        } catch is CancellationError {
            return .failure("Stopped by the user.")
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    // MARK: - Actions

    private func perform(_ name: String, _ arguments: JSON, on target: Target, _ scale: PointScale?) async throws {
        switch name {
        case "click":
            try await click(arguments, on: target, scale)
        case "drag":
            let start = try point("from_x", "from_y", arguments, in: target, scale)
            let end = try point("to_x", "to_y", arguments, in: target, scale)
            try await withPointer(on: target, at: [start, end]) { try await Input.drag(from: start, to: end) }
        case "scroll":
            try await scroll(arguments, on: target)
        case "type_text":
            try await type(try text("text", arguments), on: target)
        case "press_key":
            let key = try text("key", arguments)
            guard let press = Keys.parse(key, layout: await Keys.currentLayout()) else {
                throw ToolError("Unknown key \(key).")
            }
            try await bringToFront(target)
            try refusePassword(target.root.element(kAXFocusedUIElementAttribute), unless: press)
            await Input.press(press, pid: target.pid)
        case "set_value":
            try setValue(arguments, on: target)
        case "select_text":
            try selectText(arguments, on: target)
        case "run_action":
            let element = try element(arguments, in: target)
            let wanted = try text("action", arguments).lowercased()
            guard let action = element.actions.first(where: { $0.lowercased() == wanted || $0.lowercased() == "ax" + wanted })
            else { throw ToolError("This element has no such action. Available: \(element.actions.joined(separator: ", "))") }
            try await announce(element)
            try check(element.perform(action), mayBlock: true)
        case "wait":
            let seconds = arguments["seconds"]?.double ?? 1
            try await Task.sleep(for: .seconds(min(max(seconds, 0.2), 30)))
        default:
            throw ToolError("Unknown tool \(name).")
        }
    }

    private static let pressable: Set<String> = [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXMenuItem", "AXMenuBarItem", "AXMenuButton",
        "AXPopUpButton", "AXDisclosureTriangle", "AXTab", "AXIncrementor", "AXSwitch",
    ]
    private static let textRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]

    private func click(_ arguments: JSON, on target: Target, _ scale: PointScale?) async throws {
        let right = arguments["button"]?.string == "right"
        let count = arguments["count"]?.int ?? 1
        let point: CGPoint
        var element: Element?

        if arguments["element"] != nil, arguments["element"] != .null {
            let chosen = try self.element(arguments, in: target)
            element = chosen
            let role = chosen.role
            if role == "AXMenuBarItem" || (role == "AXMenuItem" && !chosen.elements(kAXChildrenAttribute).isEmpty) {
                if role == "AXMenuBarItem" { target.reader.openMenus = [] }
                target.reader.openMenus.insert(chosen)
                return
            }
            target.reader.openMenus = []
            if role == "AXMenuItem", !chosen.bool(kAXEnabledAttribute) {
                try await bringToFront(target)
                guard chosen.bool(kAXEnabledAttribute) else {
                    throw ToolError("This menu entry is not available right now.")
                }
            }
            guard let frame = chosen.frame, frame.width > 0, frame.height > 0 else {
                // Closed menu entries have no position but can still be pressed.
                try check(chosen.perform(kAXPressAction), mayBlock: true)
                return
            }
            point = CGPoint(x: frame.midX, y: frame.midY)
        } else {
            point = try self.point("x", "y", arguments, in: target, scale)
            var hit: AXUIElement?
            if AXUIElementCopyElementAtPosition(target.root.ref, Float(point.x), Float(point.y), &hit) == .success {
                element = hit.map(Element.init)
            }
        }
        try await announce(at: point)

        // Without the pointer the app can stay in the background and the user keeps working.
        if let element, count == 1 {
            let role = element.role
            if right, element.actions.contains(kAXShowMenuAction), element.perform(kAXShowMenuAction) == .success {
                return
            }
            if !right, Self.pressable.contains(role), element.actions.contains(kAXPressAction) {
                let result = element.perform(kAXPressAction)
                // Menus and dialogs block the call until they close. That is a success.
                if result == .success || result == .cannotComplete { return }
            }
            if !right, arguments["x"] == nil, Self.textRoles.contains(role),
                element.set(kAXFocusedAttribute, kCFBooleanTrue) == .success, element.bool(kAXFocusedAttribute)
            { return }
        }
        try await withPointer(on: target, at: [point]) {
            try await Input.click(at: point, right: right, count: count)
        }
    }

    /// Scrolls in the background. Returns `false` when the scroll wheel has to do it, because the area has no
    /// scroll bar or ignores it. At the end of the list there is nothing left to do, which counts as done.
    /// AXScrollDownByPage is no option: AppKit scrolls some lists the wrong way and reports an error.
    private func scrollBar(
        of area: Element, in window: CGRect?, _ direction: String, _ pages: Double
    ) async throws -> Bool {
        let isVertical = ["up", "down"].contains(direction)
        guard isVertical || ["left", "right"].contains(direction),
            let bar = area.element(isVertical ? kAXVerticalScrollBarAttribute : kAXHorizontalScrollBarAttribute),
            let old = bar.value(kAXValueAttribute) as? Double,
            let content = area.elements(kAXContentsAttribute).first,
            let frame = area.frame, let full = content.frame
        else { return false }
        let hidden = isVertical ? full.height - frame.height : full.width - frame.width
        guard hidden > 0 else { return false }
        // A page is what the user sees of the area, which can reach beyond the window.
        let shown = window.map(frame.intersection) ?? frame
        let visible = shown.isEmpty ? frame : shown
        let page = isVertical ? visible.height : visible.width
        let distance = Double(page) * 0.9 * pages / Double(hidden)
        let new = min(max(old + (["down", "right"].contains(direction) ? distance : -distance), 0), 1)
        if new == old { return true }
        guard bar.set(kAXValueAttribute, new as CFNumber) == .success else { return false }
        // Slow lists follow later. Giving up too early would scroll them twice.
        for _ in 1...10 {
            try await Task.sleep(for: .milliseconds(100))
            if content.frame?.origin != full.origin { return true }
        }
        return false
    }

    private func scroll(_ arguments: JSON, on target: Target) async throws {
        let direction = try text("direction", arguments).lowercased()
        let pages = min(max(arguments["pages"]?.double ?? 1, 0.1), 20)
        let start = (arguments["element"] ?? .null) == .null ? target.window : try element(arguments, in: target)
        guard let start else { throw ToolError("The app has no open window.") }
        let area = start.ancestor(role: "AXScrollArea") ?? start

        if try await scrollBar(of: area, in: target.window?.frame, direction, pages) { return }
        guard var frame = area.frame else { throw ToolError("This element has no position.") }
        if let window = target.window?.frame { frame = frame.intersection(window) }
        guard !frame.isEmpty else { throw ToolError("This element is not visible.") }
        let point = CGPoint(x: frame.midX, y: frame.midY)
        let vertical = Double(frame.height) * 0.9 * pages
        let horizontal = Double(frame.width) * 0.9 * pages
        let delta: (Double, Double)
        switch direction {
        case "up": delta = (0, vertical)
        case "down": delta = (0, -vertical)
        case "left": delta = (horizontal, 0)
        case "right": delta = (-horizontal, 0)
        default: throw ToolError("Unknown direction \(direction).")
        }
        try await announce(at: point)
        try await withPointer(on: target, at: [point]) {
            try await Input.scroll(at: point, dx: delta.0, dy: delta.1)
        }
    }

    private func type(_ text: String, on target: Target) async throws {
        let field = target.root.element(kAXFocusedUIElementAttribute)
        try refusePassword(field)
        if let field {
            try await announce(field)
            // Native text fields accept text directly, even in the background. Verify it, web views only pretend to.
            if Self.textRoles.contains(field.role), !text.contains("\n"), field.isSettable(kAXSelectedTextAttribute) {
                let before = field.string(kAXValueAttribute)
                if field.set(kAXSelectedTextAttribute, text as CFString) == .success {
                    try await Task.sleep(for: .milliseconds(60))
                    if let after = field.string(kAXValueAttribute), after != before { return }
                }
            }
        }
        try await bringToFront(target)
        try refusePassword(target.root.element(kAXFocusedUIElementAttribute))
        try await Input.type(text, pid: target.pid)
    }

    private func setValue(_ arguments: JSON, on target: Target) throws {
        let element = try element(arguments, in: target)
        try refusePassword(element)
        guard element.isSettable(kAXValueAttribute) else { throw ToolError("The value of this element is read-only.") }
        let text = arguments["value"]?.string ?? arguments["value"]?.double.map { "\($0)" }
        guard let text else { throw ToolError("The argument value is missing.") }

        if let current = element.value(kAXValueAttribute), !(current is String), current is NSNumber {
            let flags = ["true": 1.0, "on": 1.0, "false": 0.0, "off": 0.0]
            guard let number = Double(text) ?? flags[text.lowercased()] else {
                throw ToolError("This element needs a number.")
            }
            try check(element.set(kAXValueAttribute, number as CFNumber))
        } else {
            try check(element.set(kAXValueAttribute, text as CFString))
        }
    }

    private func selectText(_ arguments: JSON, on target: Target) throws {
        let element = try element(arguments, in: target)
        guard let content = element.string(kAXValueAttribute), element.isSettable(kAXSelectedTextRangeAttribute) else {
            throw ToolError("Text cannot be selected in this element.")
        }
        let range = try Self.range(
            of: try text("text", arguments), before: arguments["before"]?.string ?? "",
            after: arguments["after"]?.string ?? "", in: content
        )
        var value = CFRange(location: range.location, length: range.length)
        guard let boxed = AXValueCreate(.cfRange, &value) else { throw ToolError("Text cannot be selected.") }
        element.set(kAXFocusedAttribute, kCFBooleanTrue)
        try check(element.set(kAXSelectedTextRangeAttribute, boxed))
    }

    /// Finds one unambiguous occurrence.
    static func range(of text: String, before: String, after: String, in content: String) throws -> NSRange {
        let source = content as NSString
        let needle = before + text + after
        let first = source.range(of: needle)
        guard first.location != NSNotFound else { throw ToolError("The text was not found in this element.") }
        let rest = NSRange(location: first.location + 1, length: source.length - first.location - 1)
        if source.range(of: needle, range: rest).location != NSNotFound {
            throw ToolError("The text occurs more than once. Add before or after.")
        }
        return NSRange(location: first.location + (before as NSString).length, length: (text as NSString).length)
    }

    // MARK: - Focus and pointer

    private func bringToFront(_ target: Target) async throws {
        try Task.checkCancellation()
        if target.root.bool(kAXFrontmostAttribute) { return }
        target.root.set(kAXFrontmostAttribute, kCFBooleanTrue)
        if let window = target.window { _ = window.perform(kAXRaiseAction) }
        for _ in 0..<20 {
            if target.root.bool(kAXFrontmostAttribute) {
                try await Task.sleep(for: .milliseconds(120))
                return
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        // Often a dialog of macOS that waits for an answer, such as the monthly question about screen recording.
        let front = NSWorkspace.shared.frontmostApplication
        let isDialog = front?.bundleIdentifier == "com.apple.UserNotificationCenter"
        let blocker = isDialog ? "a macOS dialog" : front?.localizedName ?? "another app"
        throw ToolError(
            "\(target.name) could not be brought to the front, \(blocker) stays there. Nothing was done.",
            notice: isDialog
                ? "macOS zeigt gerade einen Hinweis und wartet auf deine Antwort."
                : "\(target.name) kommt nicht nach vorn, weil \(front?.localizedName ?? "eine andere App") davor bleibt."
        )
    }

    private func withPointer(on target: Target, at points: [CGPoint], _ body: () async throws -> Void) async throws {
        try await bringToFront(target)
        for point in points {
            if let owner = Self.owner(at: point), owner != target.pid {
                let name = NSRunningApplication(processIdentifier: owner)?.localizedName ?? "another app"
                throw ToolError("\(name) covers this point, so nothing was clicked.")
            }
        }
        await hooks.pointerInUse(true)
        do {
            try await body()
        } catch {
            await hooks.pointerInUse(false)
            throw error
        }
        await hooks.pointerInUse(false)
    }

    /// Process of the topmost window at a point. System overlays that span the whole screen are ignored.
    private static func owner(at point: CGPoint) -> pid_t? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        let overlays: Set<String> = [
            "com.apple.dock", "com.apple.notificationcenterui", "com.apple.controlcenter", "com.apple.WindowManager",
        ]
        for window in windows {
            guard let pid = window[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
                (window[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                let frame = CGRect(dictionaryRepresentation: bounds), frame.contains(point)
            else { continue }
            guard let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier else { continue }
            if overlays.contains(bundleID) { continue }
            return pid
        }
        return nil
    }

    private func announce(_ element: Element) async throws {
        if let frame = element.frame, !frame.isEmpty { try await announce(at: CGPoint(x: frame.midX, y: frame.midY)) }
    }

    private func announce(at point: CGPoint) async throws {
        await hooks.willAct(point)
        try Task.checkCancellation()
    }

    // MARK: - State

    private func settle(_ target: Target) async {
        try? await Task.sleep(for: .milliseconds(200))
        var previous = target.reader.read(app: target.root, window: target.window).lines
        for _ in 0..<6 {
            try? await Task.sleep(for: .milliseconds(150))
            let current = target.reader.read(app: target.root, window: target.window).lines
            if current == previous { return }
            previous = current
        }
    }

    private func state(of target: Target, _ options: Options, full: Bool) async -> ToolOutput {
        guard !target.app.isTerminated else {
            targets[target.pid] = nil
            return ToolOutput(text: "\(target.name) has quit.")
        }
        let window = target.window
        let (lines, cut) = target.reader.read(app: target.root, window: window)

        var parts: [String] = []
        if let window {
            parts.append("\(target.name), window \"\(TreeReader.shorten(window.string(kAXTitleAttribute) ?? "", 200))\"")
        } else {
            parts.append("\(target.name) has no open window.")
        }
        var jpeg: Data?
        target.shot = nil
        if options.screenshots, let frame = window?.frame {
            if CGPreflightScreenCaptureAccess() {
                var capture = try? await Screenshot.capture(pid: target.pid, frame: frame)
                if capture == nil {
                    // The window may still be moving or opening.
                    try? await Task.sleep(for: .milliseconds(400))
                    capture = try? await Screenshot.capture(pid: target.pid, frame: target.window?.frame ?? frame)
                }
                if let capture {
                    target.shot = capture.shot
                    jpeg = capture.jpeg
                    parts.append("Screenshot: \(capture.shot.width) x \(capture.shot.height) pixels")
                } else {
                    parts.append("No screenshot available. Use element numbers.")
                }
            } else {
                parts.append("No screenshot: MacActivi has no Screen Recording permission. Use element numbers.")
            }
        }
        if !full, let difference = Tree.difference(from: target.seen[options.client] ?? [], to: lines) {
            parts.append("Changes since the last state:\n" + difference)
        } else {
            parts.append(Tree.render(lines))
        }
        if cut { parts.append("(The list is incomplete because the window has too many elements.)") }
        target.seen[options.client] = lines
        return ToolOutput(text: parts.joined(separator: "\n"), jpeg: jpeg)
    }

    private static var isScreenLocked: Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    // MARK: - Apps

    private func listApps() -> String {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        let open = running.compactMap(\.localizedName).sorted()
        let installed = Set(Self.installedApps().map { FileManager.default.displayName(atPath: $0.path) })
        let closed = installed.map { $0.replacingOccurrences(of: ".app", with: "") }.filter { !open.contains($0) }
        return "Running: \(open.joined(separator: ", "))\nInstalled: \(closed.sorted().joined(separator: ", "))"
    }

    private static func installedApps() -> [URL] {
        let folders = [
            "/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
            NSHomeDirectory() + "/Applications",
        ]
        return folders.flatMap { folder in
            (try? FileManager.default.contentsOfDirectory(
                at: URL(filePath: folder), includingPropertiesForKeys: nil)) ?? []
        }.filter { $0.pathExtension == "app" }
    }

    private func target(named name: String) async throws -> Target {
        let app = try await runningApp(named: name)
        if let block = policy.block(bundleID: app.bundleIdentifier) { throw ToolError(block) }
        targets = targets.filter { !$0.value.app.isTerminated }
        if let known = targets[app.processIdentifier] { return known }

        let target = Target(app: app)
        targets[target.pid] = target
        // Electron and Chromium build their accessibility tree only on request.
        let isChromium = app.bundleURL.flatMap(Bundle.init(url:))?
            .object(forInfoDictionaryKey: "NSPrincipalClass") as? String == "BrowserCrApplication"
        let request = isChromium ? "AXEnhancedUserInterface" : "AXManualAccessibility"
        if target.root.set(request, kCFBooleanTrue) == .success { try await Task.sleep(for: .milliseconds(600)) }
        return target
    }

    private func runningApp(named name: String) async throws -> NSRunningApplication {
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { throw ToolError("The argument app is missing.") }
        func matches(_ candidate: String?) -> Bool { candidate?.caseInsensitiveCompare(wanted) == .orderedSame }

        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy != .prohibited }
        let found = running.first { app in
            matches(app.localizedName) || matches(app.bundleIdentifier) || matches(app.bundleURL?.path)
                || matches(app.bundleURL?.deletingPathExtension().lastPathComponent)
        }
        if let block = policy.block(bundleID: found?.bundleIdentifier) { throw ToolError(block) }
        let url: URL
        if let found {
            if let window = Element.app(found.processIdentifier).elements(kAXWindowsAttribute).first {
                if window.bool(kAXMinimizedAttribute) { window.set(kAXMinimizedAttribute, kCFBooleanFalse) }
                return found
            }
            // Running without a window: opening it again usually shows one.
            guard let location = found.bundleURL, found.activationPolicy == .regular else { return found }
            url = location
        } else if wanted.hasPrefix("/"), wanted.hasSuffix(".app"), FileManager.default.fileExists(atPath: wanted) {
            url = URL(filePath: wanted)
        } else if let location = NSWorkspace.shared.urlForApplication(withBundleIdentifier: wanted) {
            url = location
        } else if let location = Self.installedApps().first(where: {
            matches($0.deletingPathExtension().lastPathComponent)
                || matches(FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: ""))
        }) {
            url = location
        } else {
            throw ToolError("No app named \(wanted). Use list_apps.")
        }

        if let block = policy.block(bundleID: Bundle(url: url)?.bundleIdentifier) { throw ToolError(block) }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        let app = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        hasJustOpened = true
        let root = Element.app(app.processIdentifier)
        for _ in 0..<40 {
            if !root.elements(kAXWindowsAttribute).isEmpty { break }
            try await Task.sleep(for: .milliseconds(150))
        }
        return app
    }

    // MARK: - Arguments

    private func text(_ name: String, _ arguments: JSON) throws -> String {
        guard let value = arguments[name]?.string else { throw ToolError("The argument \(name) is missing.") }
        return value
    }

    private func element(_ arguments: JSON, in target: Target) throws -> Element {
        guard let number = arguments["element"]?.int else { throw ToolError("The argument element is missing.") }
        guard let element = target.reader.elements[number] else {
            throw ToolError("Element \(number) does not exist any more. Call read_app.")
        }
        return element
    }

    private func point(
        _ x: String, _ y: String, _ arguments: JSON, in target: Target, _ scale: PointScale?
    ) throws -> CGPoint {
        guard let horizontal = arguments[x]?.double, let vertical = arguments[y]?.double else {
            throw ToolError("Give either element or both \(x) and \(y).")
        }
        guard let scale else {
            throw ToolError(
                "Positions in screenshots are turned off, because you do not hit them well enough. Use element numbers.",
                notice: "Dieses Modell trifft Stellen im Bild nicht genau genug. Es darf nur erkannte Elemente anklicken."
            )
        }
        guard let shot = target.shot else { throw ToolError("There is no screenshot yet. Call read_app first.") }
        guard let frame = target.window?.frame, abs(frame.minX - shot.frame.minX) < 2,
            abs(frame.minY - shot.frame.minY) < 2, abs(frame.width - shot.frame.width) < 2,
            abs(frame.height - shot.frame.height) < 2
        else { throw ToolError("The window has moved since the last screenshot. Call read_app.") }
        let pixel = scale.pixel(CGPoint(x: horizontal, y: vertical), width: shot.width, height: shot.height)
        guard let point = shot.screenPoint(x: pixel.x, y: pixel.y) else {
            throw ToolError("The point is outside the screenshot (\(shot.width) x \(shot.height)).")
        }
        return point
    }

    private func refusePassword(_ element: Element?, unless press: KeyPress? = nil) throws {
        guard let element, element.isSecure else { return }
        // Leaving a password field with Tab, Return or Escape is fine.
        if let press, [36, 48, 53].contains(press.code) { return }
        throw ToolError(
            "This is a password field. The user has to fill it in.",
            notice: "Passwortfelder fülle ich nicht aus. Bitte selbst eingeben."
        )
    }

    /// `mayBlock`: menus and dialogs keep an action waiting until they close. That is a success.
    private func check(_ result: AXError, mayBlock: Bool = false) throws {
        switch result {
        case .success: return
        case .cannotComplete where mayBlock: return
        case .cannotComplete: throw ToolError("The app did not answer in time. Call read_app and check the result.")
        case .invalidUIElement: throw ToolError("The element does not exist any more. Call read_app.")
        case .actionUnsupported, .attributeUnsupported: throw ToolError("The element does not support this.")
        default: throw ToolError("macOS refused the action (code \(result.rawValue)).")
        }
    }
}
