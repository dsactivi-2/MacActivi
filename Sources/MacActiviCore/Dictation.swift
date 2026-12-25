import AVFoundation
import Speech

/// Turns the audio of one utterance into text. Everything happens on this Mac.
public final class Transcription: @unchecked Sendable {
    private let analyzer: SpeechAnalyzer
    private let input: AsyncStream<AnalyzerInput>.Continuation
    private let reader: Task<String, any Error>
    private let format: AVAudioFormat
    /// Only touched by `feed`, which is called from one audio thread.
    private var converter: AVAudioConverter?

    /// Loads the language model first if macOS does not have it yet.
    public init(locale: Locale, onText: @escaping @Sendable (String) -> Void) async throws {
        guard SpeechTranscriber.isAvailable,
            let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale)
        else { throw ModelError("Die Spracherkennung unterstützt diese Sprache auf diesem Mac nicht.") }

        // `fastResults` is left out on purpose, it drops and garbles words in German.
        let transcriber = SpeechTranscriber(
            locale: supported, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: []
        )
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw ModelError("Die Spracherkennung ist gerade nicht verfügbar.")
        }
        self.format = format

        let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        input = continuation
        reader = Task {
            var final = ""
            for try await result in transcriber.results {
                let text = String(result.text.characters)
                if result.isFinal { final += text }
                onText((result.isFinal ? final : final + text).trimmingCharacters(in: .whitespacesAndNewlines))
            }
            return final.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        analyzer = SpeechAnalyzer(modules: [transcriber])
        try await analyzer.start(inputSequence: stream)
    }

    public func feed(_ buffer: AVAudioPCMBuffer) {
        guard buffer.frameLength > 0 else { return }
        if converter?.inputFormat != buffer.format { converter = AVAudioConverter(from: buffer.format, to: format) }
        let capacity = Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate + 64
        guard let converter, let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(capacity))
        else { return }

        nonisolated(unsafe) var pending: AVAudioPCMBuffer? = buffer
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, state in
            state.pointee = pending == nil ? .noDataNow : .haveData
            defer { pending = nil }
            return pending
        }
        if status != .error, output.frameLength > 0 { input.yield(AnalyzerInput(buffer: output)) }
    }

    /// Waits for the last words and returns the whole text.
    public func finish() async throws -> String {
        input.finish()
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        return try await reader.value
    }

    public func cancel() async {
        input.finish()
        reader.cancel()
        await analyzer.cancelAndFinishNow()
    }
}

/// Records from the default microphone while it exists.
public final class Microphone {
    private let engine = AVAudioEngine()

    public init(_ transcription: Transcription) throws {
        let node = engine.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw ModelError("Kein Mikrofon gefunden.") }
        node.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in transcription.feed(buffer) }
        engine.prepare()
        try engine.start()
    }

    public func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }
}
