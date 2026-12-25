import ApplicationServices
import AVFoundation
import Carbon.HIToolbox
import MacActiviCore
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        TabView(selection: $model.settingsTab) {
            Tab("Modell", systemImage: "cpu", value: .model) { ModelSettings(model: model) }
            Tab("Bedienung", systemImage: "keyboard", value: .usage) { UsageSettings(model: model) }
            Tab("MCP", systemImage: "point.3.connected.trianglepath.dotted", value: .mcp) { MCPSettings(model: model) }
            Tab("Freigaben", systemImage: "lock.shield", value: .permissions) { PermissionSettings() }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 440)
    }
}

private struct ModelSettings: View {
    @Bindable var model: AppModel
    @State private var key = ""
    @State private var models: [ModelInfo] = []
    @State private var filter = ""
    @State private var problem: String?
    @State private var isLoading = false

    private var provider: Provider { model.preferences.provider }
    private var matches: [ModelInfo] {
        filter.isEmpty ? models : models.filter { $0.id.localizedCaseInsensitiveContains(filter) }
    }

    var body: some View {
        Form {
            Section {
                Picker("Anbieter", selection: $model.preferences.provider) {
                    ForEach(Provider.allCases) { Text($0.title).tag($0) }
                }
                if provider.needsKey {
                    SecureField("API-Key", text: $key).onSubmit(load)
                } else {
                    TextField(
                        "Server", text: $model.preferences[provider].baseURL, prompt: Text(provider.defaultBaseURL)
                    ).onSubmit(load)
                }
                TextField("Modell", text: $model.preferences[provider].model, prompt: Text("Name oder Auswahl unten"))
                Toggle("Modell kann Screenshots lesen", isOn: $model.preferences[provider].sendsScreenshots)
            } footer: {
                if provider == .local {
                    Text("Ollama-Modelle mit „cloud“ im Namen laufen nicht auf diesem Mac, sondern bei Ollama.")
                }
            }
            if !model.preferences[provider].model.isEmpty { test }
            Section {
                if let problem { Text(problem).foregroundStyle(.orange) }
                if models.count > 12 { TextField("Suchen", text: $filter) }
                ForEach(matches.prefix(60)) { info in
                    Button { choose(info) } label: {
                        HStack {
                            Text(info.id)
                            Spacer()
                            if info.vision == false { Text("nur Text").foregroundStyle(.secondary) }
                            if info.id == model.preferences[provider].model { Image(systemName: "checkmark") }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                if matches.count > 60 { Text("\(matches.count - 60) weitere, bitte suchen").foregroundStyle(.secondary) }
            } header: {
                HStack {
                    Text("Verfügbare Modelle")
                    Spacer()
                    if isLoading { ProgressView().controlSize(.small) }
                    Button("Laden", action: load).disabled(isLoading || (provider.needsKey && key.isEmpty))
                }
            }
        }
        .task(id: provider) {
            key = Keychain.read(provider.rawValue)
            models = []
            filter = ""
            problem = nil
            isLoading = false
            if !provider.needsKey || !key.isEmpty { load() }
        }
        .onDisappear(perform: saveKey)
    }

    private var test: some View {
        Section {
            HStack {
                if let count = model.testedPictures {
                    ProgressView().controlSize(.small)
                    Text(model.testNote(count))
                } else if let problem = model.testProblem {
                    Text(problem).foregroundStyle(.orange)
                } else if let result = model.preferences.calibration {
                    Image(systemName: result.isComplete ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(result.isComplete ? .green : .orange)
                    VStack(alignment: .leading) {
                        Text("Das Modell \(result.summary)")
                        Text("Getestet am \(result.date.formatted(date: .numeric, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text("Noch nicht getestet. Das passiert spätestens vor der ersten Aufgabe.")
                }
                Spacer()
                Button(model.preferences.calibration == nil ? "Jetzt testen" : "Neu kalibrieren") {
                    saveKey()
                    model.testAgain()
                }
                .disabled(model.isWorking || model.testedPictures != nil)
            }
        } header: {
            Text("Test und Kalibrierung")
        } footer: {
            Text("Läuft bei jedem neuen Modell von selbst. Es bekommt nur gemalte Bilder, nie deinen Bildschirm.")
        }
    }

    private func saveKey() {
        guard provider.needsKey, key != Keychain.read(provider.rawValue) else { return }
        do { try Keychain.write(key, account: provider.rawValue) } catch { problem = error.localizedDescription }
    }

    private func load() {
        saveKey()
        let provider = provider
        let config = ModelConfig(
            provider: provider, model: "", baseURL: model.preferences[provider].baseURL, key: key
        )
        isLoading = true
        problem = nil
        Task {
            let result = await Result { try await config.models() }
            // Another provider chosen in the meantime has its own list.
            guard provider == self.provider else { return }
            do {
                models = try result.get()
                if models.isEmpty { problem = "Keine passenden Modelle gefunden." }
            } catch let error as URLError where error.code == .cannotConnectToHost {
                problem = "Der Server antwortet nicht. Läuft er?"
            } catch {
                problem = error.localizedDescription
            }
            isLoading = false
        }
    }

    private func choose(_ info: ModelInfo) {
        var choice = model.preferences[provider]
        choice.model = info.id
        choice.sendsScreenshots = info.vision ?? true
        model.preferences[provider] = choice
    }
}

private struct UsageSettings: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section {
                ShortcutField(model: model, action: .window)
                ShortcutField(model: model, action: .conversation)
                ShortcutField(model: model, action: .stop)
            } header: {
                Text("Kurzbefehle")
            } footer: {
                Text("Klicke auf ein Feld und drücke die gewünschten Tasten. Zweimal Escape hält immer alles an.")
            }
            Section("Sprache") {
                Picker("Gesprochene Sprache", selection: $model.preferences.language) {
                    Text("Deutsch").tag("de-DE")
                    Text("Englisch").tag("en-US")
                }
                Toggle("Antwort vorlesen, wenn ich gesprochen habe", isOn: $model.preferences.readsAloud)
            }
            Section {
                Toggle("Terminal-Apps steuern", isOn: $model.preferences.allowsTerminals)
            } header: {
                Text("Gesperrte Ziele")
            } footer: {
                Text("Passwort-Manager, Passwortfelder und Sicherheitsdialoge von macOS sind immer gesperrt.")
            }
        }
    }
}

/// Shows a shortcut. After a click, the next keys the user presses replace it.
private struct ShortcutField: View {
    @Bindable var model: AppModel
    let action: ShortcutAction
    @State private var monitor: Any?
    @State private var note: String?

    private var isRecording: Bool { model.recordingShortcut == action }
    private var shortcut: Shortcut? { model.preferences[action] }
    private var texts: (title: String, hint: String) {
        switch action {
        case .window: ("Fenster", "Kurz drücken: öffnen. Halten: sprechen")
        case .conversation: ("Gespräch", "Einmal drücken: an. Noch einmal: aus")
        case .stop: ("Notausstopp", "Bricht sofort alles ab und sperrt MCP")
        }
    }

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                Button(isRecording ? "Tasten drücken …" : shortcut?.title ?? "Festlegen …") {
                    if isRecording { stop() } else { start() }
                }
                .foregroundStyle(isRecording ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                if action == .conversation, shortcut != nil, !isRecording {
                    Button("Kurzbefehl entfernen", systemImage: "xmark.circle.fill") {
                        model.preferences.conversationShortcut = nil
                        note = nil
                    }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                    .help("Kurzbefehl entfernen")
                }
            }
        } label: {
            Text(texts.title)
            Text(texts.hint)
            if let note { Text(note).foregroundStyle(.orange) }
        }
        .onChange(of: isRecording) { if !isRecording { removeMonitor() } }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            guard isRecording else { return }
            // Keep the reason when keys did arrive but were refused.
            note = note ?? "Es kamen keine Tasten an. Vermutlich benutzt sie schon eine andere App."
            stop()
        }
        .onDisappear { if isRecording { stop() } }
    }

    private func start() {
        note = nil
        model.recordingShortcut = action
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if !event.isARepeat { take(Shortcut(event)) }
            return nil
        }
    }

    private func stop() {
        removeMonitor()
        model.recordingShortcut = nil
    }

    private func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func take(_ new: Shortcut) {
        if new == Shortcut(code: kVK_Escape, modifiers: 0) { return stop() }
        let isTaken = ShortcutAction.allCases.contains { $0 != action && model.preferences[$0] == new }
        note = isTaken ? "Diese Tasten hast du schon vergeben." : new.problem
        guard note == nil else { return }
        if GlobalShortcuts.isClaimed(new) {
            note = "Eine andere App benutzt diese Tasten auch. Reagiert die falsche, nimm andere."
        }
        model.preferences[action] = new
        stop()
    }
}

private struct MCPSettings: View {
    @Bindable var model: AppModel

    private var command: String { Bundle.main.executablePath ?? "MacActivi" }
    private var configuration: String {
        let entry: JSON = ["mcpServers": ["macactivi": ["command": .string(command), "args": ["mcp"]]]]
        return (try? entry.data()).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    var body: some View {
        Form {
            Section {
                Toggle("Anderen Programmen erlauben, den Mac über MCP zu steuern", isOn: $model.preferences.allowsMCP)
            } footer: {
                Text("Solange das an ist, kann jedes Programm deines Benutzerkontos den Mac über MacActivi bedienen.")
            }
            Section("Einrichtung") {
                LabeledContent("Befehl") { Text(command + " mcp").textSelection(.enabled) }
                Button("Konfiguration kopieren") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(configuration, forType: .string)
                }
            }
        }
    }
}

private struct PermissionSettings: View {
    @State private var canControl = false
    @State private var canCapture = false
    @State private var microphone = AVAuthorizationStatus.notDetermined

    var body: some View {
        Form {
            row("Bedienungshilfen", "Zum Lesen und Bedienen von Apps", canControl) {
                let prompt = "AXTrustedCheckOptionPrompt" as CFString
                _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
            }
            row("Bildschirmaufnahme", "Für Screenshots. Danach MacActivi neu starten.", canCapture) {
                if !CGRequestScreenCaptureAccess() { open("Privacy_ScreenCapture") }
            }
            row("Mikrofon", "Für die Sprachsteuerung", microphone == .authorized) {
                if microphone == .notDetermined {
                    Task { _ = await AVCaptureDevice.requestAccess(for: .audio) }
                } else {
                    open("Privacy_Microphone")
                }
            }
        }
        .task {
            while !Task.isCancelled {
                canControl = AXIsProcessTrusted()
                canCapture = CGPreflightScreenCaptureAccess()
                microphone = AVCaptureDevice.authorizationStatus(for: .audio)
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func row(_ title: String, _ detail: String, _ granted: Bool, _ action: @escaping () -> Void) -> some View {
        LabeledContent {
            if granted {
                Label("Erlaubt", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button("Erlauben …", action: action)
            }
        } label: {
            Text(title)
            Text(detail)
        }
    }

    private func open(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}
