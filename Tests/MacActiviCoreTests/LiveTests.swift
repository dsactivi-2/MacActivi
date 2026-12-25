import AVFoundation
import Foundation
import Testing
@testable import MacActiviCore

/// Need a local model server or the speech model of macOS. Enabled by scripts/test.sh.
@Suite(.serialized) struct LiveTests {
    private static let environment = ProcessInfo.processInfo.environment

    @Test(.enabled(if: environment["MACACTIVI_AUDIO"] != nil), .timeLimit(.minutes(1)))
    func recognizesGermanSpeech() async throws {
        let file = try AVAudioFile(forReading: URL(filePath: Self.environment["MACACTIVI_AUDIO"]!))
        let transcription = try await Transcription(locale: Locale(identifier: "de-DE")) { _ in }
        while file.framePosition < file.length {
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096)!
            try file.read(into: buffer, frameCount: 4096)
            transcription.feed(buffer)
        }
        let text = try await transcription.finish()
        print("Erkannt: \(text)")
        #expect(text.localizedCaseInsensitiveContains("Notizen"))
        #expect(text.localizedCaseInsensitiveContains("Einkaufsliste"))
    }

    /// A pretend app with one text field and one button, so no real app is touched.
    private actor FakeApp {
        var text = ""
        var saved: String?

        func execute(_ call: ToolCall) -> ToolOutput {
            print("Tool: \(call.name) \((try? call.arguments?.data()).map { String(decoding: $0, as: UTF8.self) } ?? "-")")
            let element = call.arguments?["element"]?.int
            switch call.name {
            case "list_apps": return ToolOutput(text: "Running: Notizen")
            case "type_text": text += call.arguments?["text"]?.string ?? ""
            case "set_value" where element == 2: text = call.arguments?["value"]?.string ?? ""
            case "click" where element == 3: saved = text
            default: break
            }
            let status = saved.map { "\n4 StaticText \"Gespeichert: \($0)\"" } ?? ""
            return ToolOutput(text: """
                Notizen, window "Neue Notiz"
                1 Window "Neue Notiz"
                2 TextField "Text" value="\(text)"
                3 Button "Sichern"\(status)
                """)
        }
    }

    @Test(.enabled(if: environment["MACACTIVI_OLLAMA_MODEL"] != nil), .timeLimit(.minutes(5)))
    func modelIsCalibrated() async throws {
        let config = ModelConfig(provider: .local, model: Self.environment["MACACTIVI_OLLAMA_MODEL"]!)
        let result = try await Calibration.run(images: true) {
            ModelSession(config: config, system: Agent.prompt, tools: $0)
        }
        print("Kalibrierung: \(result)")
        #expect(result.callsTools && result.readsImages == true)
        #expect(result.hits >= Calibration.pictures - 1)
    }

    @Test(.enabled(if: environment["MACACTIVI_OLLAMA_MODEL"] != nil), .timeLimit(.minutes(5)))
    func localModelFinishesATask() async throws {
        let config = ModelConfig(provider: .local, model: Self.environment["MACACTIVI_OLLAMA_MODEL"]!)
        #expect(try await config.models().contains { $0.id == config.model })
        let app = FakeApp()
        let agent = Agent(conversation: ModelSession(config: config, system: Agent.prompt), maxSteps: 15) {
            await app.execute($0)
        }
        let answer = try await agent.run("Schreibe in der App Notizen den Text „Milch kaufen“ in das Textfeld und klicke auf Sichern.") { _ in }
        print("Antwort: \(answer)")
        #expect(await app.saved?.trimmingCharacters(in: .whitespacesAndNewlines) == "Milch kaufen")
    }
}
