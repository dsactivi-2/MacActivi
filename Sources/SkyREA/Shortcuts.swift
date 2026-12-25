import AppKit
import Carbon.HIToolbox
import SkyREACore

enum ShortcutAction: UInt32, CaseIterable {
    case window = 1, conversation, stop
}

/// Global shortcuts that report both pressing and releasing.
final class GlobalShortcuts {
    private var hotKeys: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private let onChange: (_ action: ShortcutAction, _ isDown: Bool) -> Void

    init(onChange: @escaping (_ action: ShortcutAction, _ isDown: Bool) -> Void) {
        self.onChange = onChange
        var events = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, context in
                var id = EventHotKeyID()
                guard let event, let context,
                    GetEventParameter(
                        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                        MemoryLayout<EventHotKeyID>.size, nil, &id
                    ) == noErr,
                    let action = ShortcutAction(rawValue: id.id)
                else { return OSStatus(eventNotHandledErr) }
                let isDown = GetEventKind(event) == UInt32(kEventHotKeyPressed)
                let shortcuts = Unmanaged<GlobalShortcuts>.fromOpaque(context).takeUnretainedValue()
                MainActor.assumeIsolated { shortcuts.onChange(action, isDown) }
                return noErr
            },
            events.count, &events, Unmanaged.passUnretained(self).toOpaque(), &handler
        )
    }

    /// Returns `false` when macOS refuses the shortcut.
    func register(_ shortcut: Shortcut, for action: ShortcutAction) -> Bool {
        guard let hotKey = Self.hotKey(shortcut, id: action.rawValue) else { return false }
        hotKeys.append(hotKey)
        return true
    }

    func unregisterAll() {
        for hotKey in hotKeys { UnregisterEventHotKey(hotKey) }
        hotKeys = []
    }

    /// Only finds apps that claim the shortcut for themselves. macOS does not report the others.
    static func isClaimed(_ shortcut: Shortcut) -> Bool {
        guard let hotKey = hotKey(shortcut, id: 0, options: kEventHotKeyExclusive) else { return true }
        UnregisterEventHotKey(hotKey)
        return false
    }

    private static func hotKey(_ shortcut: Shortcut, id: UInt32, options: Int = kEventHotKeyNoOptions) -> EventHotKeyRef? {
        var hotKey: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(shortcut.code), UInt32(shortcut.modifiers), EventHotKeyID(signature: 0x5352_4541, id: id),
            GetApplicationEventTarget(), OptionBits(options), &hotKey
        )
        return status == noErr ? hotKey : nil
    }
}

extension Shortcut {
    init(_ event: NSEvent) {
        let flags: [(NSEvent.ModifierFlags, Int)] = [
            (.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey),
        ]
        let modifiers = flags.reduce(0) { event.modifierFlags.contains($1.0) ? $0 | $1.1 : $0 }
        self.init(code: Int(event.keyCode), modifiers: modifiers)
    }
}

/// Calls back when the user presses Escape twice, in any app. Keys sent by the agent do not count.
final class DoubleEscape {
    private var monitors: [Any] = []
    private var last: TimeInterval = 0
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
        let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in self?.check(event) }
        let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.check(event)
            return event
        }
        monitors = [global, local].compactMap(\.self)
    }

    private func check(_ event: NSEvent) {
        if event.cgEvent?.getIntegerValueField(.eventSourceUserData) == Input.marker { return }
        guard event.keyCode == UInt16(kVK_Escape), !event.isARepeat else {
            last = 0
            return
        }
        if event.timestamp - last < 0.5 {
            last = 0
            action()
        } else {
            last = event.timestamp
        }
    }
}
