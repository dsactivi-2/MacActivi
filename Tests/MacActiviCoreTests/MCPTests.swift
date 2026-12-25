import Foundation
import Testing
@testable import MacActiviCore

private let meta: JSON = [
    "io.modelcontextprotocol/protocolVersion": "2026-07-28",
    "io.modelcontextprotocol/clientInfo": ["name": "t", "version": "1"],
    "io.modelcontextprotocol/clientCapabilities": [:],
]

private func request(_ method: String, _ params: JSON = [:], id: Int = 1) -> JSON {
    ["jsonrpc": "2.0", "id": .int(id), "method": .string(method), "params": params]
}

@Suite struct MCPTests {
    private let server = MCPServer { call, client in
        if call.name == "wait" {
            do { try await Task.sleep(for: .seconds(20)) } catch { return .failure("cancelled") }
        }
        return ToolOutput(text: call.name + client, jpeg: Data([1, 2, 3]))
    }

    @Test func olderClients() async {
        let start = await server.handle(request("initialize", ["protocolVersion": "2025-06-18"]), client: "")
        #expect(start?["result"]?["protocolVersion"] == "2025-06-18")
        #expect(await server.handle(["jsonrpc": "2.0", "method": "notifications/initialized"], client: "") == nil)
        let list = await server.handle(request("tools/list"), client: "")
        #expect(list?["result"]?["tools"]?.array?.count == ToolSpec.all.count)
        #expect(list?["result"]?["resultType"] == nil)
    }

    @Test func currentClients() async {
        let discovered = await server.handle(request("server/discover", ["_meta": meta]), client: "")
        #expect(discovered?["result"]?["supportedVersions"] == ["2026-07-28"])
        let reply = await server.handle(
            request("tools/call", ["_meta": meta, "name": "read_app", "arguments": ["app": "A"]]), client: "!"
        )
        #expect(reply?["result"]?["resultType"] == "complete")
        #expect(reply?["result"]?["content"]?.array?[0]["text"] == "read_app!")
        #expect(reply?["result"]?["content"]?.array?[1]["mimeType"] == "image/jpeg")
    }

    @Test func rejectsWhatItDoesNotKnow() async {
        let old: JSON = ["_meta": ["io.modelcontextprotocol/protocolVersion": "1999-01-01"]]
        #expect(await server.handle(request("tools/list", old), client: "")?["error"]?["code"] == -32022)
        #expect(await server.handle(request("tools/call", ["name": "rm"]), client: "")?["error"]?["code"] == -32602)
        #expect(await server.handle(request("nope"), client: "")?["error"]?["code"] == -32601)
    }

    private func path() -> String { NSTemporaryDirectory() + "macactivi-\(UInt32.random(in: 0...UInt32.max))/s" }

    @Test func socketAnswersAndCancels() async throws {
        let path = path()
        try SocketServer(path: path, server: server, accepts: { _ in true }).start()
        #expect(throws: SocketServer.AlreadyRunning.self) {
            try SocketServer(path: path, server: server, accepts: { _ in true }).start()
        }
        let descriptor = try #require(Socket.connect(path))
        defer { close(descriptor) }

        var data = Data()
        for message in [
            request("tools/call", ["name": "wait"], id: 1),
            request("ping", id: 2),
            ["jsonrpc": "2.0", "method": "notifications/cancelled", "params": ["requestId": 1]],
        ] as [JSON] { data += try message.data() + [10] }
        #expect(Socket.write(data, to: descriptor))
        shutdown(descriptor, SHUT_WR)

        // The server closes the connection once every call has ended, so this returns quickly only if cancelling works.
        let began = Date()
        var received = Data()
        while let chunk = Socket.read(descriptor) { received += chunk }
        #expect(Date().timeIntervalSince(began) < 5)
        let replies = try received.split(separator: 10).map { try JSON.parse(Data($0)) }
        #expect(replies.map { $0["id"] } == [2])
    }

    @Test func socketRejectsForeignPrograms() throws {
        let path = path()
        try SocketServer(path: path, server: server, accepts: { _ in false }).start()
        let descriptor = try #require(Socket.connect(path))
        defer { close(descriptor) }
        #expect(Socket.read(descriptor) == nil)
    }
}
