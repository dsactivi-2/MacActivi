import ApplicationServices
import AVFoundation
import SkyREACore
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
            if !provider.needsKey || !key.isEmpty { load() }
        }
        .onDisappear(perform: saveKey)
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
            do {
                let list = try await config.models()
                guard provider == self.provider else { return }
                models = list
                if list.isEmpty { problem = "Keine passenden Modelle gefunden." }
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
                Picker("Kurzbefehl", selection: $model.preferences.shortcut) {
                    ForEach(Preferences.Shortcut.allCases) { Text($0.title).tag($0) }
                }
            } footer: {
                Text("Kurz drücken öffnet das Fenster. Gedrückt halten nimmt Sprache auf. Zweimal Escape hält alles an.")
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

private struct MCPSettings: View {
    @Bindable var model: AppModel

    private var command: String { Bundle.main.executablePath ?? "SkyREA" }
    private var configuration: String {
        let entry: JSON = ["mcpServers": ["sky-rea": ["command": .string(command), "args": ["mcp"]]]]
        return (try? entry.data()).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    var body: some View {
        Form {
            Section {
                Toggle("Anderen Programmen erlauben, den Mac über MCP zu steuern", isOn: $model.preferences.allowsMCP)
            } footer: {
                Text("Solange das an ist, kann jedes Programm deines Benutzerkontos den Mac über SkY-REA bedienen.")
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
            row("Bildschirmaufnahme", "Für Screenshots. Danach SkY-REA neu starten.", canCapture) {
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
