import Foundation

/// MCP server for tools. Speaks the revision 2026-07-28 and the older ones that start with `initialize`.
public struct MCPServer: Sendable {
    private static let modern = "2026-07-28"
    private static let legacy = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
    private static let instructions =
        "Controls apps on this Mac. Call read_app before the first action in an app. "
        + "The user can stop everything by pressing Escape twice."

    private let execute: @Sendable (_ call: ToolCall, _ client: String) async -> ToolOutput

    public init(execute: @escaping @Sendable (_ call: ToolCall, _ client: String) async -> ToolOutput) {
        self.execute = execute
    }

    /// Returns `nil` for notifications, which get no answer.
    public func handle(_ message: JSON, client: String) async -> JSON? {
        guard let id = message["id"], id != .null else { return nil }
        guard let method = message["method"]?.string else { return Self.error(id, -32600, "Invalid request") }
        let params = message["params"] ?? [:]
        let meta = params["_meta"]
        let version = meta?["io.modelcontextprotocol/protocolVersion"]?.string

        if let version, version != Self.modern {
            let data: JSON = ["supported": [.string(Self.modern)], "requested": .string(version)]
            return Self.error(id, -32022, "Unsupported protocol version", data: data)
        }
        if version != nil || method == "server/discover" {
            guard version != nil, meta?["io.modelcontextprotocol/clientCapabilities"]?.object != nil else {
                return Self.error(id, -32602, "Missing protocol metadata")
            }
        }
        let isModern = version != nil

        switch method {
        case "initialize":
            let requested = params["protocolVersion"]?.string ?? ""
            return Self.result(id, [
                "protocolVersion": .string(Self.legacy.contains(requested) ? requested : Self.legacy[0]),
                "capabilities": ["tools": [:]],
                "serverInfo": Self.info,
                "instructions": .string(Self.instructions),
            ])
        case "server/discover":
            return Self.result(id, [
                "resultType": "complete", "supportedVersions": [.string(Self.modern)],
                "capabilities": ["tools": [:]], "instructions": .string(Self.instructions),
                "_meta": ["io.modelcontextprotocol/serverInfo": Self.info],
                "ttlMs": 3_600_000, "cacheScope": "public",
            ])
        case "ping":
            return Self.result(id, [:])
        case "tools/list":
            var result: [String: JSON] = ["tools": .array(ToolSpec.all.map {
                ["name": .string($0.name), "description": .string($0.description), "inputSchema": $0.schema]
            })]
            if isModern {
                result["resultType"] = "complete"
                result["ttlMs"] = 3_600_000
                result["cacheScope"] = "public"
            }
            return Self.result(id, .object(result))
        case "tools/call":
            guard let name = params["name"]?.string, ToolSpec.all.contains(where: { $0.name == name }) else {
                return Self.error(id, -32602, "Unknown tool")
            }
            let arguments = params["arguments"] ?? [:]
            let call = ToolCall(id: "mcp", name: name, arguments: arguments.object == nil ? nil : arguments)
            let output = await execute(call, client)
            var content: [JSON] = [["type": "text", "text": .string(output.text)]]
            if let jpeg = output.jpeg {
                content.append(["type": "image", "data": .string(jpeg.base64EncodedString()), "mimeType": "image/jpeg"])
            }
            var result: [String: JSON] = ["content": .array(content), "isError": .bool(output.isError)]
            if isModern { result["resultType"] = "complete" }
            return Self.result(id, .object(result))
        default:
            return Self.error(id, -32601, "Method not found")
        }
    }

    private static let info: JSON = ["name": "macactivi", "title": "MacActivi", "version": "1.1.0"]

    private static func result(_ id: JSON, _ result: JSON) -> JSON {
        ["jsonrpc": "2.0", "id": id, "result": result]
    }

    static func error(_ id: JSON, _ code: Int, _ message: String, data: JSON? = nil) -> JSON {
        var error: [String: JSON] = ["code": .int(code), "message": .string(message)]
        error["data"] = data
        return ["jsonrpc": "2.0", "id": id, "error": .object(error)]
    }
}
