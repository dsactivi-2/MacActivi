import Foundation

public enum Provider: String, CaseIterable, Codable, Sendable, Identifiable {
    case anthropic, openai, gemini, openrouter, local

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .anthropic: "Anthropic Claude"
        case .openai: "OpenAI"
        case .gemini: "Google Gemini"
        case .openrouter: "OpenRouter"
        case .local: "Lokal (Ollama, LM Studio)"
        }
    }

    public var defaultBaseURL: String {
        switch self {
        case .anthropic: "https://api.anthropic.com/v1"
        case .openai: "https://api.openai.com/v1"
        case .gemini: "https://generativelanguage.googleapis.com/v1beta/openai"
        case .openrouter: "https://openrouter.ai/api/v1"
        case .local: "http://localhost:11434/v1"
        }
    }

    public var needsKey: Bool { self != .local }

    /// Older states are removed for local models, so each new one has to be complete.
    public var needsFullState: Bool { self == .local }

    var wire: any WireFormat {
        switch self {
        case .anthropic: AnthropicWire()
        case .openai: ResponsesWire()
        case .gemini, .openrouter: ChatWire()
        case .local: ChatWire(compact: true)
        }
    }
}

public struct ModelInfo: Sendable, Hashable, Identifiable {
    public let id: String
    /// `nil` when the provider does not say whether the model accepts images.
    public let vision: Bool?
}

public struct ModelConfig: Sendable {
    public var provider: Provider
    public var model: String
    public var baseURL: String
    public var key: String

    public init(provider: Provider, model: String, baseURL: String? = nil, key: String = "") {
        self.provider = provider
        self.model = model
        let trimmed = baseURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.baseURL = trimmed.isEmpty ? provider.defaultBaseURL : trimmed
        self.key = key.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func request(_ path: String, query: [URLQueryItem] = [], root: Bool = false) throws -> URLRequest {
        var base = baseURL
        while base.hasSuffix("/") { base.removeLast() }
        if root, base.hasSuffix("/v1") { base.removeLast(3) }
        guard var parts = URLComponents(string: base + "/" + path), let host = parts.host, !host.isEmpty else {
            throw ModelError("Die Server-Adresse ist ungültig.")
        }
        let loopback = ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host)
        guard parts.scheme == "https" || (parts.scheme == "http" && (loopback || key.isEmpty)) else {
            throw ModelError("Ein API-Key wird nur über https oder an diesen Mac gesendet.")
        }
        if provider.needsKey, key.isEmpty { throw ModelError("Für \(provider.title) fehlt der API-Key.") }
        if !query.isEmpty { parts.queryItems = query }

        var request = URLRequest(url: parts.url!)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !key.isEmpty { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        if provider == .anthropic { request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version") }
        return request
    }

    /// Lists models of the provider, limited to tool-capable ones where the provider reports that.
    public func models() async throws -> [ModelInfo] {
        if provider == .local, let list = try? await ollamaModels() { return list }

        var query: [URLQueryItem] = []
        if provider == .anthropic { query = [URLQueryItem(name: "limit", value: "1000")] }
        if provider == .openrouter { query = [URLQueryItem(name: "supported_parameters", value: "tools")] }
        let response = try await HTTP.send(request("models", query: query))
        return (response["data"]?.array ?? []).compactMap { item in
            guard var id = item["id"]?.string else { return nil }
            if provider == .gemini, id.hasPrefix("models/") { id.removeFirst("models/".count) }
            let inputs = item["architecture"]?["input_modalities"]?.array
            let vision = item["capabilities"]?["image_input"]?["supported"]?.bool ?? inputs?.contains("image")
            return ModelInfo(id: id, vision: vision)
        }.sorted { $0.id < $1.id }
    }

    private func ollamaModels() async throws -> [ModelInfo] {
        let response = try await HTTP.send(request("api/tags", root: true), attempts: 1)
        guard let models = response["models"]?.array else { throw ModelError("Kein Ollama-Server.") }
        return models.compactMap { item in
            guard let id = item["name"]?.string else { return nil }
            let capabilities = item["capabilities"]?.array
            if let capabilities, !capabilities.contains("tools") || !capabilities.contains("completion") { return nil }
            return ModelInfo(id: id, vision: capabilities?.contains("vision"))
        }.sorted { $0.id < $1.id }
    }
}

enum HTTP {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        // Local models can think for minutes before the first byte arrives.
        configuration.timeoutIntervalForRequest = 600
        return URLSession(configuration: configuration)
    }()

    static func send(_ request: URLRequest, attempts: Int = 3) async throws -> JSON {
        for attempt in 1... {
            let (data, response) = try await session.data(for: request)
            let http = response as? HTTPURLResponse
            let status = http?.statusCode ?? 0
            if (200..<300).contains(status) {
                guard let json = try? JSON.parse(data) else { throw ModelError("Der Server hat kein JSON geliefert.") }
                return json
            }
            if attempt < attempts, status == 429 || status >= 500 {
                let hint = http?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
                try await Task.sleep(for: .seconds(min(max(hint ?? pow(2, Double(attempt)), 0.5), 30)))
                continue
            }
            throw ModelError(describe(status: status, data: data), status: status)
        }
        throw ModelError("Keine Antwort vom Server.")
    }

    static func describe(status: Int, data: Data) -> String {
        var body = try? JSON.parse(data)
        if let first = body?.array?.first { body = first }
        let detail = body?["error"]?["message"]?.string ?? body?["error"]?.string
        let hint = switch status {
        case 401, 403: "Zugriff verweigert. API-Key prüfen."
        case 404: "Modell oder Adresse nicht gefunden."
        case 410: "Dieses Modell gibt es beim Anbieter nicht mehr. Bitte ein anderes wählen."
        case 429: "Limit erreicht oder Guthaben aufgebraucht."
        default: "Der Server meldet Fehler \(status)."
        }
        return detail.map { "\(hint) (\($0.prefix(400)))" } ?? hint
    }
}

/// One conversation with one model.
public actor ModelSession {
    private let config: ModelConfig
    private let system: String
    private let tools: [ToolSpec]
    private let wire: any WireFormat
    private var history: [JSON] = []

    public init(config: ModelConfig, system: String, tools: [ToolSpec] = ToolSpec.all) {
        self.config = config
        self.system = system
        self.tools = tools
        wire = config.provider.wire
    }

    public func addUser(_ text: String) {
        history += wire.user(text)
    }

    public func addResults(_ results: [(call: ToolCall, output: ToolOutput)]) {
        history += wire.results(results)
    }

    public func next() async throws -> ModelReply {
        if let textBlock = wire.textBlock { history = ImageLimit.apply(to: history, textBlock: textBlock) }
        var request = try config.request(wire.path)
        request.httpMethod = "POST"
        request.httpBody = try wire.body(model: config.model, system: system, tools: tools, history: history).data()
        let reply = try wire.parse(try await HTTP.send(request))
        history += reply.history
        return reply
    }
}
