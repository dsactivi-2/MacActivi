import Foundation

public struct ModelError: LocalizedError, Sendable {
    public let message: String
    /// HTTP status, if the server answered with an error.
    let status: Int?

    public init(_ message: String) { self.init(message, status: nil) }
    init(_ message: String, status: Int?) {
        self.message = message
        self.status = status
    }

    public var errorDescription: String? { message }

    /// The server understood and refused what was sent. Not a matter of access, limits or the connection.
    var isAboutTheRequest: Bool {
        guard let status else { return false }
        return (400..<500).contains(status) && ![401, 402, 403, 408, 410, 429].contains(status)
    }
}

public struct ModelReply: Sendable {
    public let text: String
    public let calls: [ToolCall]
    /// Native history items, appended exactly as received.
    public let history: [JSON]
}

/// Translates between the app and one model API. History is only ever appended to:
/// both Anthropic and OpenAI discard reasoning when earlier items change.
public protocol WireFormat: Sendable {
    var path: String { get }
    func user(_ text: String) -> [JSON]
    func results(_ results: [(call: ToolCall, output: ToolOutput)]) -> [JSON]
    func body(model: String, system: String, tools: [ToolSpec], history: [JSON]) -> JSON
    func parse(_ response: JSON) throws -> ModelReply
    /// Type of a plain text block in tool results, `nil` when the format limits images itself.
    var textBlock: String? { get }
}

/// Requests are limited in size and number of images. Old screenshots are removed rarely and many at a time,
/// because every change to earlier items costs the prompt cache and the reasoning so far.
enum ImageLimit {
    static let highest = 60
    static let kept = 20
    private static let kinds: Set<String> = ["image", "input_image"]

    static func apply(to history: [JSON], textBlock: String) -> [JSON] {
        var surplus = history.reduce(0) { $0 + count($1) }
        guard surplus > highest else { return history }
        surplus -= kept
        return history.map { strip($0, &surplus, textBlock) }
    }

    private static func count(_ value: JSON) -> Int {
        switch value {
        case .array(let items): items.reduce(0) { $0 + count($1) }
        case .object(let object):
            kinds.contains(object["type"]?.string ?? "") ? 1 : object.values.reduce(0) { $0 + count($1) }
        default: 0
        }
    }

    private static func strip(_ value: JSON, _ surplus: inout Int, _ textBlock: String) -> JSON {
        guard surplus > 0 else { return value }
        switch value {
        case .array(let items):
            return .array(items.map { strip($0, &surplus, textBlock) })
        case .object(var object):
            if kinds.contains(object["type"]?.string ?? "") {
                surplus -= 1
                return ["type": .string(textBlock), "text": "(older screenshot removed)"]
            }
            for (key, item) in object where count(item) > 0 { object[key] = strip(item, &surplus, textBlock) }
            return .object(object)
        default:
            return value
        }
    }
}

private let truncated = ModelError("Die Antwort des Modells wurde abgeschnitten. Bitte die Aufgabe kleiner stellen.")

private func dataURL(_ jpeg: Data) -> JSON {
    .string("data:image/jpeg;base64," + jpeg.base64EncodedString())
}

private func nonEmpty(_ text: String) -> JSON {
    .string(text.isEmpty ? "(no output)" : text)
}

private func parseArguments(_ value: JSON?) -> JSON? {
    if case .object = value { return value }
    guard let text = value?.string else { return nil }
    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [:] }
    guard let parsed = try? JSON.parse(Data(text.utf8)), parsed.object != nil else { return nil }
    return parsed
}

// MARK: - Anthropic Messages API

public struct AnthropicWire: WireFormat {
    public init() {}
    public let path = "messages"
    public let textBlock: String? = "text"

    public func user(_ text: String) -> [JSON] {
        [["role": "user", "content": [["type": "text", "text": .string(text)]]]]
    }

    public func results(_ results: [(call: ToolCall, output: ToolOutput)]) -> [JSON] {
        let blocks: [JSON] = results.map { call, output in
            var content: [JSON] = [["type": "text", "text": nonEmpty(output.text)]]
            if let jpeg = output.jpeg {
                content.append([
                    "type": "image",
                    "source": [
                        "type": "base64", "media_type": "image/jpeg", "data": .string(jpeg.base64EncodedString()),
                    ],
                ])
            }
            return [
                "type": "tool_result", "tool_use_id": .string(call.id),
                "content": .array(content), "is_error": .bool(output.isError),
            ]
        }
        return [["role": "user", "content": .array(blocks)]]
    }

    public func body(model: String, system: String, tools: [ToolSpec], history: [JSON]) -> JSON {
        [
            "model": .string(model),
            "max_tokens": 16000,
            "cache_control": ["type": "ephemeral"],
            "system": .string(system),
            "tools": .array(tools.map {
                ["name": .string($0.name), "description": .string($0.description), "input_schema": $0.schema]
            }),
            "messages": .array(history),
        ]
    }

    public func parse(_ response: JSON) throws -> ModelReply {
        guard let content = response["content"]?.array else { throw ModelError("Unerwartete Antwort von Anthropic.") }
        switch response["stop_reason"]?.string {
        case "max_tokens", "model_context_window_exceeded": throw truncated
        case "refusal": throw ModelError("Das Modell hat die Aufgabe abgelehnt.")
        default: break
        }
        let text = content.filter { $0["type"]?.string == "text" }.compactMap { $0["text"]?.string }
        let calls = content.filter { $0["type"]?.string == "tool_use" }.map {
            ToolCall(id: $0["id"]?.string ?? "", name: $0["name"]?.string ?? "", arguments: parseArguments($0["input"]))
        }
        return ModelReply(
            text: text.joined(separator: "\n"), calls: calls,
            history: content.isEmpty ? [] : [["role": "assistant", "content": .array(content)]]
        )
    }
}

// MARK: - OpenAI Responses API

public struct ResponsesWire: WireFormat {
    public init() {}
    public let path = "responses"
    public let textBlock: String? = "input_text"

    private func message(_ role: String, _ text: String) -> JSON {
        [
            "type": "message", "role": .string(role),
            "content": [["type": "input_text", "text": .string(text)]],
        ]
    }

    public func user(_ text: String) -> [JSON] { [message("user", text)] }

    public func results(_ results: [(call: ToolCall, output: ToolOutput)]) -> [JSON] {
        results.map { call, output in
            let text = output.isError ? "Error: " + output.text : output.text
            var parts: [JSON] = [["type": "input_text", "text": nonEmpty(text)]]
            if let jpeg = output.jpeg {
                parts.append(["type": "input_image", "image_url": dataURL(jpeg), "detail": "high"])
            }
            return ["type": "function_call_output", "call_id": .string(call.id), "output": .array(parts)]
        }
    }

    public func body(model: String, system: String, tools: [ToolSpec], history: [JSON]) -> JSON {
        [
            "model": .string(model),
            "store": false,
            // The system prompt is the first input item. From GPT-6.2 on, `instructions` would be moved to the end.
            "input": .array([message("developer", system)] + history),
            "tools": .array(tools.map {
                [
                    "type": "function", "name": .string($0.name), "description": .string($0.description),
                    "parameters": $0.schema, "strict": false,
                ]
            }),
        ]
    }

    public func parse(_ response: JSON) throws -> ModelReply {
        if let message = response["error"]?["message"]?.string { throw ModelError("OpenAI: \(message)") }
        guard let output = response["output"]?.array else { throw ModelError("Unerwartete Antwort von OpenAI.") }
        if response["status"]?.string == "incomplete" { throw truncated }
        let text = output.filter { $0["type"]?.string == "message" }
            .flatMap { $0["content"]?.array ?? [] }
            .compactMap { $0["text"]?.string ?? $0["refusal"]?.string }
        let calls = output.filter { $0["type"]?.string == "function_call" }.map {
            ToolCall(
                id: $0["call_id"]?.string ?? "", name: $0["name"]?.string ?? "",
                arguments: parseArguments($0["arguments"])
            )
        }
        return ModelReply(text: text.joined(separator: "\n"), calls: calls, history: output)
    }
}

// MARK: - Chat Completions (Gemini, OpenRouter, Ollama, LM Studio)

public struct ChatWire: WireFormat {
    /// For local models with small context windows: older states are cut down to their first line.
    let compact: Bool
    static let keptImages = 2
    static let keptStates = 3

    public init(compact: Bool = false) { self.compact = compact }
    public let path = "chat/completions"
    public let textBlock: String? = nil

    public func user(_ text: String) -> [JSON] { [["role": "user", "content": .string(text)]] }

    public func results(_ results: [(call: ToolCall, output: ToolOutput)]) -> [JSON] {
        var items: [JSON] = results.map { call, output in
            let text = output.isError ? "Error: " + output.text : output.text
            return ["role": "tool", "tool_call_id": .string(call.id), "content": nonEmpty(text)]
        }
        // Tool messages carry text only, so the screenshot follows as a user message.
        if let jpeg = results.last(where: { $0.output.jpeg != nil })?.output.jpeg {
            items.append([
                "role": "user",
                "content": [
                    ["type": "text", "text": "Screenshot after the last action:"],
                    ["type": "image_url", "image_url": ["url": dataURL(jpeg)]],
                ],
            ])
        }
        return items
    }

    public func body(model: String, system: String, tools: [ToolSpec], history: [JSON]) -> JSON {
        let images = history.indices.filter { Self.hasImage(history[$0]) }
        let dropped = Set(images.dropLast(Self.keptImages))
        let states = compact ? history.indices.filter { history[$0]["role"]?.string == "tool" } : []
        let shortened = Set(states.dropLast(Self.keptStates))
        let messages = history.indices.map { index -> JSON in
            if dropped.contains(index) { return ["role": "user", "content": "(older screenshot removed)"] }
            guard shortened.contains(index), var item = history[index].object,
                let text = item["content"]?.string, let end = text.firstIndex(of: "\n")
            else { return history[index] }
            item["content"] = .string(text[..<end].prefix(300) + "\n(older state removed)")
            return .object(item)
        }
        return [
            "model": .string(model),
            "messages": .array([["role": "system", "content": .string(system)]] + messages),
            "tools": .array(tools.map {
                [
                    "type": "function",
                    "function": [
                        "name": .string($0.name), "description": .string($0.description), "parameters": $0.schema,
                    ],
                ]
            }),
        ]
    }

    private static func hasImage(_ item: JSON) -> Bool {
        item["content"]?.array?.contains { $0["type"]?.string == "image_url" } ?? false
    }

    public func parse(_ response: JSON) throws -> ModelReply {
        if let message = response["error"]?["message"]?.string { throw ModelError(message) }
        guard let choice = response["choices"]?.array?.first, var message = choice["message"]?.object else {
            throw ModelError("Unerwartete Antwort des Modell-Servers.")
        }
        if choice["finish_reason"]?.string == "length" { throw truncated }

        var calls: [ToolCall] = []
        if let raw = message["tool_calls"]?.array, !raw.isEmpty {
            // Some local servers omit call ids. The same id must appear in the replayed message.
            let patched = raw.map { item -> JSON in
                guard var object = item.object, (object["id"]?.string ?? "").isEmpty else { return item }
                object["id"] = .string("call_" + UUID().uuidString.lowercased())
                return .object(object)
            }
            message["tool_calls"] = .array(patched)
            calls = patched.map {
                ToolCall(
                    id: $0["id"]?.string ?? "", name: $0["function"]?["name"]?.string ?? "",
                    arguments: parseArguments($0["function"]?["arguments"])
                )
            }
        }
        return ModelReply(text: message["content"]?.string ?? "", calls: calls, history: [.object(message)])
    }
}
