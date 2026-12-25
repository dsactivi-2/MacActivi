import Foundation
import Testing
@testable import MacActiviCore

private let call = ToolCall(id: "c1", name: "read_app", arguments: ["app": "Notizen"])
private let shot = ToolOutput(text: "Notizen, window \"A\"\n1 Button", jpeg: Data([1, 2, 3]))

private func json(_ text: String) throws -> JSON { try JSON.parse(Data(text.utf8)) }

@Suite struct WireTests {
    @Test func jsonKeepsTypes() throws {
        let value = try json(#"{"a":1,"b":1.5,"c":true,"d":null,"e":["x"],"f":{"g":"h/i"}}"#)
        #expect(value["a"] == .int(1))
        #expect(value["c"] == .bool(true))
        #expect(value["d"] == .null)
        #expect(try JSON.parse(value.data()) == value)
    }

    @Test func anthropicReplaysThinkingUnchanged() throws {
        let response = try json("""
            {"stop_reason":"tool_use","content":[
              {"type":"thinking","thinking":"","signature":"abc"},
              {"type":"text","text":"Ich sehe nach."},
              {"type":"tool_use","id":"t1","name":"read_app","input":{"app":"Notizen"}}]}
            """)
        let reply = try AnthropicWire().parse(response)
        #expect(reply.text == "Ich sehe nach.")
        #expect(reply.calls == [ToolCall(id: "t1", name: "read_app", arguments: ["app": "Notizen"])])
        #expect(reply.history == [["role": "assistant", "content": response["content"]!]])

        let result = AnthropicWire().results([(call, shot)])[0]
        #expect(result["role"] == "user")
        #expect(result["content"]?.array?[0]["tool_use_id"] == "c1")
        #expect(result["content"]?.array?[0]["content"]?.array?[1]["source"]?["data"] == "AQID")
    }

    @Test func anthropicBodyHasNoSamplingParameters() {
        let body = AnthropicWire().body(model: "m", system: "s", tools: ToolSpec.all, history: [])
        #expect(body["temperature"] == nil)
        #expect(body["cache_control"]?["type"] == "ephemeral")
        #expect(body["tools"]?.array?.count == ToolSpec.all.count)
    }

    @Test func responsesReplaysEveryOutputItem() throws {
        let response = try json("""
            {"status":"completed","error":null,"output":[
              {"type":"reasoning","id":"r1","encrypted_content":"xyz","summary":[]},
              {"type":"function_call","id":"f1","call_id":"c9","name":"click","arguments":"{\\"app\\":\\"A\\",\\"element\\":3}"}]}
            """)
        let reply = try ResponsesWire().parse(response)
        #expect(reply.calls == [ToolCall(id: "c9", name: "click", arguments: ["app": "A", "element": 3])])
        #expect(reply.history == response["output"]?.array)

        let body = ResponsesWire().body(model: "m", system: "s", tools: [], history: reply.history)
        #expect(body["store"] == false)
        #expect(body["input"]?.array?.first?["role"] == "developer")
        let result = ResponsesWire().results([(call, shot)])[0]
        #expect(result["output"]?.array?[1]["image_url"] == "data:image/jpeg;base64,AQID")
    }

    @Test func chatKeepsUnknownFieldsAndAddsMissingIDs() throws {
        let response = try json("""
            {"choices":[{"finish_reason":"tool_calls","message":{"role":"assistant","content":null,
              "reasoning_details":[{"data":"k"}],
              "tool_calls":[{"type":"function","function":{"name":"list_apps","arguments":""},
                "extra_content":{"google":{"thought_signature":"sig"}}}]}}]}
            """)
        let reply = try ChatWire().parse(response)
        let sent = try #require(reply.history.first)
        #expect(reply.calls.first?.arguments == [:])
        #expect(reply.calls.first?.id.isEmpty == false)
        #expect(sent["tool_calls"]?.array?[0]["id"]?.string == reply.calls.first?.id)
        #expect(sent["tool_calls"]?.array?[0]["extra_content"]?["google"]?["thought_signature"] == "sig")
        #expect(sent["reasoning_details"] != nil)
    }

    @Test func brokenArgumentsBecomeNil() throws {
        let response = try json("""
            {"choices":[{"message":{"content":"","tool_calls":[{"id":"a","function":{"name":"click","arguments":"{\\"app\\":"}}]}}]}
            """)
        #expect(try ChatWire().parse(response).calls.first?.arguments == nil)
    }

    @Test func truncatedRepliesFail() throws {
        #expect(throws: ModelError.self) { try AnthropicWire().parse(["stop_reason": "max_tokens", "content": []]) }
        #expect(throws: ModelError.self) { try ResponsesWire().parse(["status": "incomplete", "output": []]) }
        #expect(throws: ModelError.self) {
            try ChatWire().parse(["choices": [["finish_reason": "length", "message": ["content": "x"]]]])
        }
    }

    @Test func oldScreenshotsAreRemovedInOneGo() {
        for wire in [AnthropicWire(), ResponsesWire()] as [any WireFormat] {
            func images(_ history: [JSON]) -> [Bool] {
                history.map { String(decoding: (try? $0.data()) ?? Data(), as: UTF8.self).contains("AQID") }
            }
            let short = (0..<60).flatMap { _ in wire.results([(call, shot)]) }
            #expect(ImageLimit.apply(to: short, textBlock: wire.textBlock!) == short)
            let trimmed = ImageLimit.apply(to: short + wire.results([(call, shot)]), textBlock: wire.textBlock!)
            #expect(trimmed.count == 61)
            #expect(images(trimmed) == (0..<61).map { $0 >= 41 })
        }
    }

    @Test func compactChatShortensOldStates() {
        let wire = ChatWire(compact: true)
        let history = (0..<5).flatMap { _ in wire.results([(call, shot)]) }
        let messages = wire.body(model: "m", system: "s", tools: [], history: history)["messages"]!.array!
        let states = messages.filter { $0["role"] == "tool" }.compactMap { $0["content"]?.string }
        #expect(states.count == 5)
        #expect(states[0] == "Notizen, window \"A\"\n(older state removed)")
        #expect(states[2...].allSatisfy { $0 == shot.text })
        #expect(messages.filter { $0["content"]?.array != nil }.count == 2)
    }
}

@Suite struct ProviderTests {
    @Test func keyIsNeverSentUnencrypted() {
        let remote = ModelConfig(provider: .local, model: "m", baseURL: "http://192.168.1.5:11434/v1", key: "k")
        #expect(throws: ModelError.self) { try remote.request("models") }
        let local = ModelConfig(provider: .local, model: "m", baseURL: "http://localhost:1234/v1", key: "k")
        #expect(throws: Never.self) { try local.request("models") }
    }

    @Test func requestsCarryTheRightHeaders() throws {
        #expect(throws: ModelError.self) { try ModelConfig(provider: .openai, model: "m").request("responses") }
        let request = try ModelConfig(provider: .anthropic, model: "m", key: " k\n").request("messages")
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer k")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
        let tags = try ModelConfig(provider: .local, model: "m").request("api/tags", root: true)
        #expect(tags.url?.absoluteString == "http://localhost:11434/api/tags")
    }

    @Test func errorsAreReadable() {
        let gemini = Data(#"[{"error":{"message":"bad key"}}]"#.utf8)
        #expect(HTTP.describe(status: 401, data: gemini) == "Zugriff verweigert. API-Key prüfen. (bad key)")
        #expect(HTTP.describe(status: 500, data: Data()) == "Der Server meldet Fehler 500.")
    }
}
