import Carbon.HIToolbox
import CoreGraphics
import Foundation

struct KeyPress: Equatable {
    var code: CGKeyCode
    var flags: CGEventFlags
}

enum Keys {
    private static let modifiers: [String: CGEventFlags] = [
        "cmd": .maskCommand, "command": .maskCommand, "super": .maskCommand, "meta": .maskCommand,
        "ctrl": .maskControl, "control": .maskControl,
        "alt": .maskAlternate, "option": .maskAlternate, "opt": .maskAlternate,
        "shift": .maskShift, "fn": .maskSecondaryFn,
    ]

    private static let named: [String: Int] = [
        "return": kVK_Return, "enter": kVK_Return, "tab": kVK_Tab, "space": kVK_Space,
        "delete": kVK_Delete, "backspace": kVK_Delete, "forwarddelete": kVK_ForwardDelete,
        "escape": kVK_Escape, "esc": kVK_Escape,
        "up": kVK_UpArrow, "down": kVK_DownArrow, "left": kVK_LeftArrow, "right": kVK_RightArrow,
        "home": kVK_Home, "end": kVK_End, "pageup": kVK_PageUp, "pagedown": kVK_PageDown,
        "f1": kVK_F1, "f2": kVK_F2, "f3": kVK_F3, "f4": kVK_F4, "f5": kVK_F5, "f6": kVK_F6,
        "f7": kVK_F7, "f8": kVK_F8, "f9": kVK_F9, "f10": kVK_F10, "f11": kVK_F11, "f12": kVK_F12,
    ]

    /// Parses "cmd+shift+s". `layout` maps characters to keys of the current keyboard layout.
    static func parse(_ text: String, layout: [Character: KeyPress]) -> KeyPress? {
        var parts = text.trimmingCharacters(in: .whitespaces)
            .split(separator: "+", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        // "cmd++" and "+" mean the plus key itself.
        if parts.count >= 2, parts.suffix(2).allSatisfy(\.isEmpty) { parts = parts.dropLast(2) + ["+"] }
        guard let key = parts.popLast(), !key.isEmpty else { return nil }

        var flags: CGEventFlags = []
        for part in parts {
            guard let flag = modifiers[part.lowercased()] else { return nil }
            flags.insert(flag)
        }
        let name = key.lowercased().replacingOccurrences(of: "_", with: "").replacingOccurrences(of: "arrow", with: "")
        if key.count > 1 {
            return named[name].map { KeyPress(code: CGKeyCode($0), flags: flags) }
        }
        let character = flags.isEmpty ? Character(key) : Character(key.lowercased())
        guard var press = layout[character] else { return nil }
        press.flags.formUnion(flags)
        return press
    }

    /// Reads the active layout, so that shortcuts also work on a German keyboard.
    @MainActor static func currentLayout() -> [Character: KeyPress] {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
            let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return [:] }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data

        var map: [Character: KeyPress] = [:]
        let states: [(UInt32, CGEventFlags)] = [
            (0, []), (UInt32(shiftKey >> 8), .maskShift), (UInt32(optionKey >> 8), .maskAlternate),
        ]
        data.withUnsafeBytes { raw in
            guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return }
            for (state, flags) in states {
                for code in UInt16(0)..<UInt16(51) {
                    var dead: UInt32 = 0
                    var length = 0
                    var buffer = [UniChar](repeating: 0, count: 4)
                    let status = UCKeyTranslate(
                        layout, code, UInt16(kUCKeyActionDown), state, UInt32(LMGetKbdType()),
                        OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, buffer.count, &length, &buffer
                    )
                    guard status == noErr, length == 1 else { continue }
                    let text = String(utf16CodeUnits: buffer, count: length)
                    if let character = text.first, map[character] == nil {
                        map[character] = KeyPress(code: code, flags: flags)
                    }
                }
            }
        }
        return map
    }
}
