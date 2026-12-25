import AppKit
import CoreGraphics

/// Synthetic mouse and keyboard events. All of them carry a marker, so the stop shortcut can ignore them.
public enum Input {
    public static let marker: Int64 = 0x4D41_4354

    private static func post(_ event: CGEvent?, pid: pid_t? = nil) {
        guard let event else { return }
        event.setIntegerValueField(.eventSourceUserData, value: marker)
        if let pid { event.postToPid(pid) } else { event.post(tap: .cghidEventTap) }
    }

    private static func mouse(_ type: CGEventType, _ point: CGPoint, _ button: CGMouseButton, clicks: Int = 1) {
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button)
        event?.setIntegerValueField(.mouseEventClickState, value: Int64(clicks))
        post(event)
    }

    /// Runs `body` with the real pointer and puts it back afterwards.
    private static func borrowingPointer(_ body: () async throws -> Void) async rethrows {
        let origin = CGEvent(source: nil)?.location
        defer { if let origin { CGWarpMouseCursorPosition(origin) } }
        try await body()
    }

    static func click(at point: CGPoint, right: Bool, count: Int) async throws {
        let button: CGMouseButton = right ? .right : .left
        try await borrowingPointer {
            mouse(.mouseMoved, point, button)
            try await Task.sleep(for: .milliseconds(40))
            for click in 1...max(1, min(count, 3)) {
                mouse(right ? .rightMouseDown : .leftMouseDown, point, button, clicks: click)
                try? await Task.sleep(for: .milliseconds(30))
                mouse(right ? .rightMouseUp : .leftMouseUp, point, button, clicks: click)
                try? await Task.sleep(for: .milliseconds(40))
            }
        }
    }

    static func drag(from start: CGPoint, to end: CGPoint) async throws {
        try await borrowingPointer {
            mouse(.mouseMoved, start, .left)
            try await Task.sleep(for: .milliseconds(60))
            mouse(.leftMouseDown, start, .left)
            // From here on the button must be released again, so waiting ignores cancellation.
            try? await Task.sleep(for: .milliseconds(120))
            let steps = 24
            for step in 1...steps {
                let part = CGFloat(step) / CGFloat(steps)
                let point = CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part)
                mouse(.leftMouseDragged, point, .left)
                try? await Task.sleep(for: .milliseconds(12))
            }
            try? await Task.sleep(for: .milliseconds(120))
            mouse(.leftMouseUp, end, .left)
        }
    }

    static func scroll(at point: CGPoint, dx: Double, dy: Double) async throws {
        try await borrowingPointer {
            mouse(.mouseMoved, point, .left)
            try await Task.sleep(for: .milliseconds(40))
            let steps = max(1, Int((max(abs(dx), abs(dy)) / 100).rounded(.up)))
            var sent = (x: Int32(0), y: Int32(0))
            for step in 1...steps {
                // Rounding every step on its own would lose a few pixels.
                let part = Double(step) / Double(steps)
                let total = (x: Int32((dx * part).rounded()), y: Int32((dy * part).rounded()))
                let event = CGEvent(
                    scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                    wheel1: total.y - sent.y, wheel2: total.x - sent.x, wheel3: 0
                )
                sent = total
                event?.location = point
                post(event)
                try await Task.sleep(for: .milliseconds(15))
            }
        }
    }

    /// Keys go to one process only, so nothing leaks into another app when the focus changes.
    static func press(_ key: KeyPress, pid: pid_t) async {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: key.code, keyDown: down)
            event?.flags = key.flags
            post(event, pid: pid)
            try? await Task.sleep(for: .milliseconds(15))
        }
    }

    static func type(_ text: String, pid: pid_t) async throws {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        for character in normalized {
            try Task.checkCancellation()
            switch character {
            case "\n", "\r": await press(KeyPress(code: 36, flags: []), pid: pid)
            case "\t": await press(KeyPress(code: 48, flags: []), pid: pid)
            default:
                let units = Array(String(character).utf16)
                for down in [true, false] {
                    let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
                    event?.flags = []
                    event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                    post(event, pid: pid)
                }
                try await Task.sleep(for: .milliseconds(4))
            }
        }
    }
}
