import AppKit
import Carbon.HIToolbox
import SkyREACore

/// Global shortcut that reports both pressing and releasing.
final class GlobalShortcut {
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let onChange: (_ isDown: Bool) -> Void

    init(onChange: @escaping (_ isDown: Bool) -> Void) {
        self.onChange = onChange
        var events = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                let isDown = GetEventKind(event) == UInt32(kEventHotKeyPressed)
                let shortcut = Unmanaged<GlobalShortcut>.fromOpaque(context).takeUnretainedValue()
                MainActor.assumeIsolated { shortcut.onChange(isDown) }
                return noErr
            },
            events.count, &events, Unmanaged.passUnretained(self).toOpaque(), &handler
        )
    }

    /// Returns `false` when another app owns the shortcut.
    func register(_ shortcut: Preferences.Shortcut) -> Bool {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        let id = EventHotKeyID(signature: 0x5352_4541, id: 1)
        return RegisterEventHotKey(
            UInt32(kVK_Space), UInt32(shortcut.modifiers), id, GetApplicationEventTarget(), 0, &hotKey
        ) == noErr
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
