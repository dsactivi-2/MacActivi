import AppKit
import AVFoundation
import Observation
import MacActiviCore

@Observable
final class AppModel {
    struct Entry: Identifiable {
        enum Kind { case user, assistant, step, problem }
        let id = UUID()
        let kind: Kind
        let text: String
    }

    enum Listening { case off, starting, on, finishing }
    enum SettingsTab { case model, usage, mcp, permissions }

    private(set) var entries: [Entry] = []
    private(set) var isWorking = false
    private(set) var listening = Listening.off
    private(set) var heard = ""
    /// Listens again after every answer until the user turns it off.
    private(set) var isConversing = false
    /// The user stopped an MCP client. It stays locked out until the user lets it continue.
    private(set) var isMCPPaused = false
    private(set) var mcpStep: String?
    /// Answered pictures while the chosen model is being tested.
    private(set) var testedPictures: Int?
    private(set) var testProblem: String?
    var draft = ""
    var settingsTab = SettingsTab.model
    /// The user is choosing new keys for this shortcut.
    var recordingShortcut: ShortcutAction? {
        didSet { if recordingShortcut != oldValue { onShortcutChange() } }
    }

    var preferences: Preferences {
        didSet {
            guard preferences != oldValue else { return }
            preferences.save()
            let old = oldValue[oldValue.provider]
            if preferences.provider != oldValue.provider || preferences[preferences.provider] != old {
                resetAgent()
                testNewModel()
            }
            if preferences.allowsTerminals != oldValue.allowsTerminals {
                let policy = Policy(allowTerminals: preferences.allowsTerminals)
                Task { await computer.configure(policy: policy) }
            }
            if ShortcutAction.allCases.contains(where: { preferences[$0] != oldValue[$0] }) { onShortcutChange() }
        }
    }

    /// Set by the app delegate.
    @ObservationIgnored var onShortcutChange: () -> Void = {}
    @ObservationIgnored var showOverlay: () -> Void = {}
    @ObservationIgnored var showSettings: () -> Void = {}
    @ObservationIgnored var releaseKeyboard: () -> Void = {}

    private let computer: Computer
    private let speaker = Speaker()
    @ObservationIgnored private var agent: Agent?
    /// Remarks for a task that still waits for the test of the model.
    @ObservationIgnored private var remarks: [String] = []
    @ObservationIgnored private var test: Task<Void, any Error>?
    @ObservationIgnored private var testDelay: Task<Void, Never>?
    @ObservationIgnored private var work: Task<Void, Never>?
    /// Counts tasks, so that a stopped one cannot write into the next.
    @ObservationIgnored private var run = 0
    @ObservationIgnored private var transcription: Transcription?
    @ObservationIgnored private var microphone: Microphone?
    @ObservationIgnored private var silence: Task<Void, Never>?
    @ObservationIgnored private var recording = 0
    @ObservationIgnored private var lastMCPCall = Date.distantPast
    @ObservationIgnored private var mcpCalls: Set<Task<ToolOutput, Never>> = []

    init(hooks: Computer.Hooks, preferences: Preferences = .load()) {
        self.preferences = preferences
        computer = Computer(policy: Policy(allowTerminals: preferences.allowsTerminals), hooks: hooks)
    }

    // MARK: - Conversation

    var modelTitle: String {
        let model = preferences[preferences.provider].model
        return model.isEmpty ? "Modell wählen" : model
    }

    func send(_ text: String, spoken: Bool = false) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        speaker.stop()
        if isWorking {
            add(.user, text)
            if let agent { Task { await agent.steer(text) } } else { remarks.append(text) }
            return
        }
        let choice = preferences[preferences.provider]
        guard !choice.model.isEmpty else {
            isConversing = false
            draft = text
            settingsTab = .model
            showSettings()
            return
        }
        guard AXIsProcessTrusted() else {
            isConversing = false
            draft = text
            settingsTab = .permissions
            showSettings()
            return
        }
        add(.user, text)
        if agent == nil, choice.sendsScreenshots, !CGPreflightScreenCaptureAccess() {
            add(.step, "Ohne die Freigabe „Bildschirmaufnahme“ arbeite ich ohne Screenshots.")
        }
        releaseKeyboard()
        isWorking = true

        remarks = []
        let readsAloud = spoken && preferences.readsAloud
        run += 1
        let current = run
        work = Task {
            let result = await Result {
                if agent == nil, preferences.calibration == nil { try await testModel().value }
                try Task.checkCancellation()
                let agent = agent ?? makeAgent(choice)
                self.agent = agent
                let task = ([text] + remarks).joined(separator: "\n\n")
                return try await agent.run(task) { event in await self.handle(event, run: current) }
            }
            guard current == run else { return }
            isWorking = false
            work = nil
            if case .failure = result { isConversing = false }
            switch result {
            case .success(let answer):
                if !answer.isEmpty { add(.assistant, answer) }
                // Do not talk over the user, who may already be speaking again.
                guard listening == .off else { return }
                if readsAloud {
                    speaker.say(answer, language: preferences.language) { self.continueConversation() }
                } else {
                    continueConversation()
                }
            case .failure(is TestFailed):
                // Nothing was sent yet, so the user does not have to type it again.
                if draft.isEmpty { draft = ([text] + remarks).joined(separator: "\n") }
            case .failure(let error):
                if Self.isStop(error) { add(.step, "Angehalten") } else { add(.problem, Self.describe(error)) }
            }
        }
    }

    private var config: ModelConfig {
        let provider = preferences.provider, choice = preferences[provider]
        return ModelConfig(
            provider: provider, model: choice.model, baseURL: choice.baseURL, key: Keychain.read(provider.rawValue)
        )
    }

    private func makeAgent(_ choice: Preferences.Choice) -> Agent {
        let calibration = preferences.calibration
        let options = Computer.Options(
            screenshots: choice.sendsScreenshots && calibration?.readsImages != false,
            fullState: preferences.provider.needsFullState, client: UUID().uuidString, scale: calibration?.scale
        )
        let session = ModelSession(config: config, system: Agent.prompt, tools: calibration?.tools ?? ToolSpec.all)
        return Agent(conversation: session) { [computer] call in await computer.execute(call, options: options) }
    }

    // MARK: - Test of the model

    /// The user has already been told why.
    private struct TestFailed: Error {}

    /// Every model is tested once, right after it was chosen. Without a key that happens before the first task.
    private func testNewModel() {
        cancelTest()
        testProblem = nil
        testDelay = Task {
            // The name of a model can also be typed.
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, preferences.calibration == nil, !preferences[preferences.provider].model.isEmpty,
                !preferences.provider.needsKey || !config.key.isEmpty
            else { return }
            testModel()
        }
    }

    /// Replaces the saved result. The tools depend on it, so the conversation starts again.
    func testAgain() {
        guard !isWorking else { return }
        resetAgent()
        cancelTest()
        testModel()
    }

    @discardableResult
    private func testModel() -> Task<Void, any Error> {
        testDelay?.cancel()
        if let test { return test }
        testProblem = nil
        testedPictures = 0
        let config = config, images = preferences[preferences.provider].sendsScreenshots
        let test = Task {
            let result = await Result {
                try await Calibration.run(images: images) { count in
                    await self.showTested(count)
                } conversation: { tools in
                    ModelSession(config: config, system: Agent.prompt, tools: tools)
                }
            }
            // Another model may have been chosen in the meantime.
            try Task.checkCancellation()
            self.test = nil
            testedPictures = nil
            switch result {
            case .success(let calibration):
                preferences.calibration = calibration
                add(calibration.isComplete ? .step : .problem, "\(modelTitle) \(calibration.summary)")
            case .failure(let error):
                testProblem = Self.describe(error)
                add(.problem, Self.describe(error))
                throw TestFailed()
            }
        }
        self.test = test
        return test
    }

    func testNote(_ count: Int) -> String {
        "Modell wird getestet" + (count == 0 ? " …" : ": Bild \(count) von \(Calibration.pictures)")
    }

    private func showTested(_ count: Int) {
        if !Task.isCancelled { testedPictures = count }
    }

    private func cancelTest() {
        testDelay?.cancel()
        test?.cancel()
        test = nil
        testedPictures = nil
    }

    private func handle(_ event: AgentEvent, run: Int) {
        guard run == self.run else { return }
        switch event {
        case .text(let text): add(.assistant, text)
        case .action(let call): add(.step, Self.describe(call))
        case .actionFailed(let notice):
            if let notice { add(.problem, notice) } else { add(.step, "Das hat nicht geklappt") }
        }
    }

    private func add(_ kind: Entry.Kind, _ text: String) {
        entries.append(Entry(kind: kind, text: text))
        if entries.count > 300 { entries.removeFirst(entries.count - 300) }
    }

    /// History is stored in the format of one model, so another model starts fresh.
    private func resetAgent() {
        abandonWork()
        if !entries.isEmpty { add(.step, "Neue Unterhaltung mit \(modelTitle)") }
    }

    func newConversation() {
        speaker.stop()
        cancelListening()
        abandonWork()
        entries = []
        draft = ""
    }

    private func abandonWork() {
        work?.cancel()
        work = nil
        run += 1
        isWorking = false
        isConversing = false
        agent = nil
    }

    /// Stops the task, speech and MCP clients.
    func stop() {
        speaker.stop()
        cancelListening()
        cancelTest()
        work?.cancel()
        if Date().timeIntervalSince(lastMCPCall) < 120 { isMCPPaused = true }
        mcpStep = nil
        for call in mcpCalls { call.cancel() }
    }

    /// Also keeps MCP clients out until the user lets them continue, and shows that it worked.
    func emergencyStop() {
        stop()
        isMCPPaused = preferences.allowsMCP
        add(.step, "Notausstopp: Alles ist angehalten")
        showOverlay()
    }

    // MARK: - MCP

    func runMCP(_ call: ToolCall, client: String) async -> ToolOutput {
        guard preferences.allowsMCP else {
            return .failure("MCP access is turned off. The user has to turn it on in the MacActivi settings.")
        }
        guard !isMCPPaused else {
            return .failure("The user stopped MacActivi. Do not try again. Ask the user how to continue.")
        }
        lastMCPCall = Date()
        let step = Self.describe(call)
        mcpStep = step
        showOverlay()
        let work = Task { await computer.execute(call, options: Computer.Options(client: client)) }
        mcpCalls.insert(work)
        let output = await work.value
        mcpCalls.remove(work)
        lastMCPCall = Date()
        Task {
            try? await Task.sleep(for: .seconds(8))
            if mcpStep == step, Date().timeIntervalSince(lastMCPCall) >= 7.5 { mcpStep = nil }
        }
        return output
    }

    func resumeMCP() {
        isMCPPaused = false
        lastMCPCall = .distantPast
    }

    // MARK: - Voice

    /// Turning it off still sends what the user has just said.
    func toggleConversation() {
        if isConversing {
            isConversing = false
            speaker.stop()
            finishListening()
        } else {
            isConversing = true
            startListening(held: false)
        }
    }

    private func continueConversation() {
        if isConversing { startListening(held: false) }
    }

    /// `held`: the user keeps the shortcut pressed and ends the recording by releasing it.
    func startListening(held: Bool) {
        guard listening == .off else { return }
        speaker.stop()
        heard = ""
        listening = .starting
        recording += 1
        let current = recording
        showOverlay()
        Task {
            do {
                guard await AVCaptureDevice.requestAccess(for: .audio) else {
                    throw ModelError("MacActivi darf das Mikrofon nicht benutzen. Bitte in den Systemeinstellungen erlauben.")
                }
                let language = Locale(identifier: preferences.language)
                let transcription = try await Transcription(locale: language) { text in
                    Task { @MainActor in self.hear(text, recording: current, held: held) }
                }
                guard recording == current, listening == .starting else {
                    await transcription.cancel()
                    return
                }
                do {
                    microphone = try Microphone(transcription)
                } catch {
                    await transcription.cancel()
                    throw error
                }
                self.transcription = transcription
                listening = .on
                // A forgotten conversation must not keep the microphone on.
                if !held { waitForSilence(seconds: isConversing ? 120 : 8) }
            } catch {
                guard recording == current else { return }
                listening = .off
                isConversing = false
                add(.problem, error.localizedDescription)
            }
        }
    }

    private func hear(_ text: String, recording: Int, held: Bool) {
        guard recording == self.recording, listening == .on, text != heard else { return }
        heard = text
        if !held { waitForSilence(seconds: 1.8) }
    }

    private func waitForSilence(seconds: Double) {
        silence?.cancel()
        silence = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { finishListening() }
        }
    }

    func finishListening() {
        if listening == .starting { return cancelListening() }
        guard listening == .on, let transcription else { return }
        silence?.cancel()
        microphone?.stop()
        microphone = nil
        self.transcription = nil
        listening = .finishing
        let current = recording
        Task {
            let text = (try? await transcription.finish()) ?? heard
            guard recording == current else { return }
            let isSilent = heard.isEmpty && text.isEmpty
            listening = .off
            heard = ""
            if isConversing, isSilent {
                isConversing = false
                add(.step, "Gespräch beendet, weil nichts zu hören war")
                return
            }
            send(text, spoken: true)
            if !isWorking { continueConversation() }
        }
    }

    func cancelListening() {
        isConversing = false
        guard listening != .off else { return }
        recording += 1
        silence?.cancel()
        microphone?.stop()
        microphone = nil
        let transcription = transcription
        self.transcription = nil
        listening = .off
        heard = ""
        Task { await transcription?.cancel() }
    }

    // MARK: - Texts

    private static func isStop(_ error: any Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    private static func describe(_ error: any Error) -> String {
        (error as? URLError)?.code == .cannotConnectToHost
            ? "Der Modell-Server antwortet nicht. Läuft er?" : error.localizedDescription
    }

    static func describe(_ call: ToolCall) -> String {
        let app = call.arguments?["app"]?.string ?? "einer App"
        switch call.name {
        case "list_apps": return "Sieht nach, welche Apps es gibt"
        case "read_app": return "Sieht sich \(app) an"
        case "click": return "Klickt in \(app)"
        case "drag": return "Zieht in \(app)"
        case "scroll": return "Scrollt in \(app)"
        case "type_text": return "Schreibt in \(app)"
        case "press_key": return "Drückt \(call.arguments?["key"]?.string ?? "eine Taste") in \(app)"
        case "set_value": return "Ändert einen Wert in \(app)"
        case "select_text": return "Markiert Text in \(app)"
        case "run_action": return "Führt eine Aktion in \(app) aus"
        case "wait": return "Wartet auf \(app)"
        default: return call.name
        }
    }
}

extension Result where Failure == any Error {
    init(_ body: () async throws -> Success) async {
        do { self = .success(try await body()) } catch { self = .failure(error) }
    }
}

/// Reads answers aloud with a voice of this Mac.
@MainActor final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var current: (utterance: ObjectIdentifier, onEnd: () -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// `onEnd` is not called when `stop` cuts the text short.
    func say(_ text: String, language: String, onEnd: @escaping () -> Void) {
        let plain = text.replacing(/[*_`#]/, with: "")
        guard !plain.isEmpty else { return onEnd() }
        let utterance = AVSpeechUtterance(string: plain)
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == language }
        let best = voices.max { $0.quality.rawValue < $1.quality.rawValue }
        utterance.voice = best.flatMap { $0.quality == .default ? nil : $0 } ?? AVSpeechSynthesisVoice(language: language)
        current = (ObjectIdentifier(utterance), onEnd)
        synthesizer.speak(utterance)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            guard let current, current.utterance == id else { return }
            self.current = nil
            current.onEnd()
        }
    }

    func stop() {
        current = nil
        synthesizer.stopSpeaking(at: .immediate)
    }
}
