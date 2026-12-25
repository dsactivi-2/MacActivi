import Foundation
import Security
import Synchronization

/// The MCP client starts a small bridge process, but only the app holds the macOS permissions.
/// Both talk over a Unix socket that accepts nothing except this very program.
public enum Socket {
    public static var defaultPath: String {
        NSHomeDirectory() + "/Library/Application Support/MacActivi/mcp.sock"
    }

    static func address(_ path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            throw ModelError("Der Socket-Pfad ist zu lang.")
        }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return address
    }

    /// Returns a connected descriptor or `nil`.
    static func connect(_ path: String) -> Int32? {
        guard var address = try? address(path) else { return nil }
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return nil }
        noSignal(descriptor)
        let status = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        if status == 0 { return descriptor }
        close(descriptor)
        return nil
    }

    static func noSignal(_ descriptor: Int32) {
        var on: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    static func write(_ data: Data, to descriptor: Int32) -> Bool {
        data.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                let count = Darwin.write(descriptor, raw.baseAddress! + offset, raw.count - offset)
                if count < 0, errno == EINTR { continue }
                if count <= 0 { return false }
                offset += count
            }
            return true
        }
    }

    static func read(_ descriptor: Int32) -> Data? {
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let count = Darwin.read(descriptor, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            return count > 0 ? Data(buffer[0..<count]) : nil
        }
    }

    /// True when the process on the other end is signed like this one.
    static func isOwnProgram(_ descriptor: Int32) -> Bool {
        var token = audit_token_t()
        var size = socklen_t(MemoryLayout<audit_token_t>.size)
        guard getsockopt(descriptor, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &size) == 0 else { return false }
        let attributes = [kSecGuestAttributeAudit: Data(bytes: &token, count: Int(size))] as CFDictionary

        var peer: SecCode?
        var own: SecCode?
        var file: SecStaticCode?
        var requirement: SecRequirement?
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &peer) == errSecSuccess, let peer,
            SecCodeCopySelf([], &own) == errSecSuccess, let own,
            SecCodeCopyStaticCode(own, [], &file) == errSecSuccess, let file,
            SecCodeCopyDesignatedRequirement(file, [], &requirement) == errSecSuccess, let requirement
        else { return false }
        return SecCodeCheckValidity(peer, [], requirement) == errSecSuccess
    }
}

public final class SocketServer: Sendable {
    public struct AlreadyRunning: Error {}

    private let path: String
    private let server: MCPServer
    private let accepts: @Sendable (Int32) -> Bool

    public convenience init(path: String = Socket.defaultPath, server: MCPServer) {
        self.init(path: path, server: server, accepts: Socket.isOwnProgram)
    }

    init(path: String, server: MCPServer, accepts: @escaping @Sendable (Int32) -> Bool) {
        self.path = path
        self.server = server
        self.accepts = accepts
    }

    public func start() throws {
        let folder = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(
            atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        if let other = Socket.connect(path) {
            close(other)
            throw AlreadyRunning()
        }
        unlink(path)

        var address = try Socket.address(path)
        let listener = socket(AF_UNIX, SOCK_STREAM, 0)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(listener, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard listener >= 0, bound == 0, chmod(path, 0o600) == 0, listen(listener, 8) == 0 else {
            let reason = String(cString: strerror(errno))
            if listener >= 0 { close(listener) }
            throw ModelError("Der MCP-Socket konnte nicht geöffnet werden: \(reason)")
        }
        Thread.detachNewThread { [self] in
            while true {
                let client = accept(listener, nil, nil)
                if client < 0 {
                    if errno == EINTR || errno == ECONNABORTED { continue }
                    return
                }
                Socket.noSignal(client)
                guard accepts(client) else {
                    close(client)
                    continue
                }
                Thread.detachNewThread { self.serve(client) }
            }
        }
    }

    private func serve(_ client: Int32) {
        let connection = Connection()
        let pending = DispatchGroup()
        let name = UUID().uuidString
        @Sendable func send(_ message: JSON) {
            guard var data = try? message.data() else { return }
            data.append(10)
            connection.output.withLock { _ in _ = Socket.write(data, to: client) }
        }

        var buffer = Data()
        while let chunk = Socket.read(client) {
            buffer.append(chunk)
            while let end = buffer.firstIndex(of: 10) {
                let line = buffer[buffer.startIndex..<end]
                buffer = Data(buffer[buffer.index(after: end)...])
                if line.allSatisfy({ $0 == 13 || $0 == 32 }) { continue }
                guard let message = try? JSON.parse(Data(line)) else {
                    send(MCPServer.error(.null, -32700, "Parse error"))
                    continue
                }
                if message["method"]?.string == "notifications/cancelled" {
                    if let id = message["params"]?["requestId"] { connection.cancel(id) }
                    continue
                }
                guard let id = message["id"], id != .null else { continue }
                pending.enter()
                connection.start(id) { [server] in
                    let reply = await server.handle(message, client: name)
                    if !Task.isCancelled, let reply { send(reply) }
                    connection.finish(id)
                    pending.leave()
                }
            }
        }
        pending.wait()
        close(client)
    }

    private final class Connection: Sendable {
        /// Keeps two replies from mixing on the wire.
        let output = Mutex(())
        private let tasks = Mutex<[JSON: Task<Void, Never>]>([:])

        func start(_ id: JSON, _ work: @escaping @Sendable () async -> Void) {
            tasks.withLock { $0[id] = Task { await work() } }
        }
        func finish(_ id: JSON) { tasks.withLock { $0[id] = nil } }
        func cancel(_ id: JSON) { tasks.withLock { $0[id] }?.cancel() }
    }
}

/// Copies between stdin/stdout of the MCP client and the socket of the app.
public enum Bridge {
    public static func run(path: String = Socket.defaultPath, launchApp: () -> Void) -> Int32 {
        var descriptor = Socket.connect(path)
        if descriptor == nil {
            launchApp()
            for _ in 0..<100 where descriptor == nil {
                usleep(100_000)
                descriptor = Socket.connect(path)
            }
        }
        guard let descriptor else {
            FileHandle.standardError.write(Data("MacActivi konnte nicht gestartet werden.\n".utf8))
            return 1
        }
        Thread.detachNewThread {
            while let data = Socket.read(STDIN_FILENO) {
                if !Socket.write(data, to: descriptor) { break }
            }
            shutdown(descriptor, SHUT_WR)
        }
        while let data = Socket.read(descriptor) {
            if !Socket.write(data, to: STDOUT_FILENO) { break }
        }
        return 0
    }
}
