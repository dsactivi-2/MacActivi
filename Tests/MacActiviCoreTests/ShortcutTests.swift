import Carbon.HIToolbox
import Foundation
import Testing
@testable import MacActivi
@testable import MacActiviCore

@Suite @MainActor struct ShortcutTests {
    @Test func titlesAreReadable() {
        #expect(Shortcut.standard.title == "⌃⌥ Leertaste")
        #expect(Shortcut(code: kVK_F5, modifiers: 0).title == "F5")
        #expect(Shortcut(code: kVK_ANSI_K, modifiers: cmdKey | shiftKey).title == "⇧⌘K")
    }

    @Test(arguments: [
        (kVK_ANSI_K, 0), (kVK_ANSI_K, shiftKey), (kVK_ANSI_C, cmdKey), (kVK_ANSI_L, optionKey),
        (kVK_ANSI_L, optionKey | shiftKey), (kVK_Space, 0), (kVK_Space, shiftKey),
    ])
    func refusesKeysThatOtherAppsNeed(code: Int, modifiers: Int) {
        #expect(Shortcut(code: code, modifiers: modifiers).ruleViolation != nil)
    }

    @Test(arguments: [
        (kVK_Space, controlKey | optionKey), (kVK_ANSI_K, controlKey | optionKey), (kVK_F13, 0), (kVK_F6, cmdKey | optionKey),
    ])
    func acceptsOtherKeys(code: Int, modifiers: Int) {
        #expect(Shortcut(code: code, modifiers: modifiers).ruleViolation == nil)
    }

    @Test func settingsOfVersion1Survive() throws {
        let old = #"""
            {"provider":"local","choices":{"local":{"model":"m","baseURL":"","sendsScreenshots":false}},
            "shortcut":"optionSpace","language":"en-US","readsAloud":false,"allowsTerminals":true,"allowsMCP":true}
            """#
        let read = try JSONDecoder().decode(Preferences.self, from: Data(old.utf8))
        #expect(read[.local].model == "m" && !read[.local].sendsScreenshots)
        #expect(read.shortcut == .standard && read.conversationShortcut == nil && read.stopShortcut == .standardStop)
        #expect(read.language == "en-US" && !read.readsAloud && read.allowsTerminals && read.allowsMCP)
    }

    @Test func settingsSurviveSaving() throws {
        var preferences = Preferences()
        preferences.shortcut = Shortcut(code: kVK_F5, modifiers: cmdKey)
        preferences.conversationShortcut = Shortcut(code: kVK_ANSI_K, modifiers: controlKey | optionKey)
        preferences.stopShortcut = Shortcut(code: kVK_F13, modifiers: 0)
        let data = try JSONEncoder().encode(preferences)
        #expect(try JSONDecoder().decode(Preferences.self, from: data) == preferences)
    }

    @Test func settingsOfTheOldAppAreTakenOverOnce() throws {
        // A path keeps the files out of the settings folder of the user.
        let folder = NSTemporaryDirectory() + "macactivi-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let old = try #require(UserDefaults(suiteName: folder + "/old"))
        let own = try #require(UserDefaults(suiteName: folder + "/own"))
        Preferences.takeOver(from: old, to: own, keys: folder)
        #expect(own.data(forKey: "preferences") == nil)
        old.set(Data("old".utf8), forKey: "preferences")
        Preferences.takeOver(from: old, to: own, keys: folder)
        #expect(own.data(forKey: "preferences") == Data("old".utf8))
        own.set(Data("new".utf8), forKey: "preferences")
        Preferences.takeOver(from: old, to: own, keys: folder)
        #expect(own.data(forKey: "preferences") == Data("new".utf8))
    }

    @Test func everyShortcutReachesItsAction() throws {
        var calls: [String] = []
        let shortcuts = GlobalShortcuts { action, isDown in calls.append("\(action) \(isDown)") }
        for (id, kind) in [(1, kEventHotKeyPressed), (1, kEventHotKeyReleased), (2, kEventHotKeyPressed), (3, kEventHotKeyPressed)] {
            var event: EventRef?
            CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kind), 0, 0, &event)
            var hotKey = EventHotKeyID(signature: 0x4D41_4354, id: UInt32(id))
            SetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                MemoryLayout<EventHotKeyID>.size, &hotKey
            )
            #expect(SendEventToEventTarget(event, GetApplicationEventTarget()) == noErr)
        }
        withExtendedLifetime(shortcuts) {
            #expect(calls == ["window true", "window false", "conversation true", "stop true"])
        }
    }

    @Test func emergencyStopLocksMCPUntilTheUserAllowsItAgain() async {
        var preferences = Preferences()
        preferences.allowsMCP = true
        let model = AppModel(hooks: Computer.Hooks(), preferences: preferences)
        let call = ToolCall(id: "1", name: "unknown", arguments: .object([:]))
        #expect(await !model.runMCP(call, client: "test").text.contains("stopped"))
        model.emergencyStop()
        #expect(model.isMCPPaused)
        #expect(await model.runMCP(call, client: "test").text.contains("stopped"))
        model.resumeMCP()
        #expect(await !model.runMCP(call, client: "test").text.contains("stopped"))
    }
}
