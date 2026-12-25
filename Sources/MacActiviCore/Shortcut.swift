import Carbon.HIToolbox
import Foundation

/// A key combination that works in every app.
public struct Shortcut: Equatable, Sendable {
    public let code: Int
    /// Carbon flags, such as `controlKey`.
    public let modifiers: Int

    private static let symbols = [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
    private static let functionKeys = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]
    private static let names = [
        kVK_Space: "Leertaste", kVK_Return: "Return", kVK_Tab: "Tab", kVK_Delete: "Löschen",
        kVK_ForwardDelete: "Entfernen", kVK_Escape: "Escape", kVK_ANSI_KeypadEnter: "Enter",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "Anfang", kVK_End: "Ende", kVK_PageUp: "Bild ↑", kVK_PageDown: "Bild ↓",
    ]

    public static let standard = Shortcut(code: kVK_Space, modifiers: controlKey | optionKey)
    public static let standardStop = Shortcut(code: kVK_Escape, modifiers: controlKey | optionKey)

    public init(code: Int, modifiers: Int) {
        self.code = code
        self.modifiers = Self.symbols.reduce(0) { $0 | (modifiers & $1.0) }
    }

    @MainActor public var title: String {
        let prefix = Self.symbols.filter { modifiers & $0.0 != 0 }.map(\.1).joined()
        if let name = Self.names[code] { return prefix.isEmpty ? name : prefix + " " + name }
        if let index = Self.functionKeys.firstIndex(of: code) { return prefix + "F\(index + 1)" }
        let key = Keys.currentLayout().first { Int($0.value.code) == code && $0.value.flags.isEmpty }?.key
        return prefix + (key.map { String($0).uppercased() } ?? "Taste \(code)")
    }

    /// Tells the user why these keys do not work as a shortcut for all apps.
    public var problem: String? {
        isUsedBySystem ? "Diese Tasten benutzt macOS selbst." : ruleViolation
    }

    /// Does not depend on the settings of this Mac.
    var ruleViolation: String? {
        if Self.functionKeys.contains(code) { return nil }
        if modifiers & (controlKey | optionKey | cmdKey) == 0 { return "Bitte zusammen mit ⌃, ⌥ oder ⌘ drücken." }
        if code == kVK_Space { return nil }
        if modifiers == optionKey | shiftKey { return "Mit ⌥⇧ schreibst du Sonderzeichen. Bitte ⌃ oder ⌘ dazunehmen." }
        if Self.symbols.count(where: { modifiers & $0.0 != 0 }) < 2 {
            return "Das brauchen andere Apps zum Arbeiten. Bitte zwei Zusatztasten nehmen, zum Beispiel ⌃⌥."
        }
        return nil
    }

    private var isUsedBySystem: Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let entries = list?.takeRetainedValue() as? [[String: Any]]
        else { return false }
        return entries.contains {
            $0[kHISymbolicHotKeyEnabled] as? Bool == true && $0[kHISymbolicHotKeyCode] as? Int == code
                && $0[kHISymbolicHotKeyModifiers] as? Int == modifiers
        }
    }
}

extension Shortcut: Codable {
    private enum CodingKeys: CodingKey { case code, modifiers }

    public init(from decoder: any Decoder) throws {
        // Version 1.0 offered four fixed shortcuts and stored their names.
        if let name = try? decoder.singleValueContainer().decode(String.self) {
            switch name {
            case "controlSpace": self.init(code: kVK_Space, modifiers: controlKey)
            case "commandShiftSpace": self.init(code: kVK_Space, modifiers: cmdKey | shiftKey)
            // The old default was option+space, which other AI apps claim as well.
            default: self = .standard
            }
            return
        }
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(code: try values.decode(Int.self, forKey: .code), modifiers: try values.decode(Int.self, forKey: .modifiers))
    }
}
