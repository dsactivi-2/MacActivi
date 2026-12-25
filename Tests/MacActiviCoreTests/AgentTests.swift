import Foundation
import Testing
@testable import MacActiviCore

private actor Script: Conversation {
    var replies: [ModelReply]
    var users: [String] = []
    var results: [[(call: ToolCall, output: ToolOutput)]] = []

    init(_ replies: [ModelReply]) { self.replies = replies }
    func addUser(_ text: String) { users.append(text) }
    func addResults(_ results: [(call: ToolCall, output: ToolOutput)]) { self.results.append(results) }
    func next() throws -> ModelReply { replies.count > 1 ? replies.removeFirst() : replies[0] }
}

private func step(_ ids: String...) -> ModelReply {
    ModelReply(text: "", calls: ids.map { ToolCall(id: $0, name: "click", arguments: [:]) }, history: [])
}
private let done = ModelReply(text: "Fertig.", calls: [], history: [])

@Suite struct AgentTests {
    @Test func runsToolsUntilTheModelIsDone() async throws {
        let script = Script([step("a", "b"), step("c"), done])
        let agent = Agent(conversation: script) { ToolOutput(text: $0.id) }
        #expect(try await agent.run("Los") { _ in } == "Fertig.")
        #expect(await script.results.map { $0.map(\.output.text) } == [["a", "b"], ["c"]])
    }

    @Test func remarksReachTheModel() async throws {
        let script = Script([step("a"), done])
        let box = Box()
        let agent = Agent(conversation: script) { _ in
            await box.agent?.steer("Nimm die andere Notiz")
            return ToolOutput(text: "ok")
        }
        await box.set(agent)
        _ = try await agent.run("Los") { _ in }
        #expect(await script.users == ["Los", "Nimm die andere Notiz"])
    }

    @Test func stopAnswersEveryCall() async throws {
        let script = Script([step("a", "b", "c")])
        let agent = Agent(conversation: script) { call in
            withUnsafeCurrentTask { $0?.cancel() }
            return ToolOutput(text: call.id)
        }
        let run = Task { try await agent.run("Los") { _ in } }
        await #expect(throws: CancellationError.self) { try await run.value }
        #expect(await script.results.first?.map(\.output.isError) == [false, true, true])
    }

    @Test func endlessLoopsEnd() async {
        let agent = Agent(conversation: Script([step("a")]), maxSteps: 3) { _ in ToolOutput(text: "ok") }
        await #expect(throws: ModelError.self) { try await agent.run("Los") { _ in } }
    }

    private actor Box {
        var agent: Agent?
        func set(_ agent: Agent) { self.agent = agent }
    }
}
