import Dispatch
import Foundation
import HeliumSong

// Agents start the helper, and the helper hands each call to the app through a socket in the person's own Library.
// A connection carries one call and its answer, one line of JSON each way. So the app can be closed and opened again
// while the agent keeps running.

public enum Bridge {
    /// Where the app listens.
    public static var path: String { Songbook.home.appending(path: "agent.sock").path }

    public enum Failure: LocalizedError {
        case system(String, Int32)
        case isTaken
        case unanswered

        public var errorDescription: String? {
            switch self {
            case .system(let what, let code): "\(what): \(String(cString: strerror(code)))"
            case .isTaken: "Another copy of Helium Studio is open."
            case .unanswered: "Helium Studio closed before it answered."
            }
        }
    }

    public static var isAnswered: Bool {
        guard let socket = try? Socket(connectingTo: path) else { return false }
        socket.close()
        return true
    }

    /// Hands a call to the app and waits for the answer. Fails at once when the app isn't open.
    public static func send(_ call: ToolCall, to path: String = path) async throws -> ToolAnswer {
        // A thread of its own, because an answer may take as long as a person needs to say something.
        try await withCheckedThrowingContinuation { done in
            Thread.detachNewThread {
                done.resume(with: Result {
                    let socket = try Socket(connectingTo: path)
                    defer { socket.close() }
                    try socket.write(line: JSONEncoder().encode(call))
                    guard let line = socket.readLine() else { throw Failure.unanswered }
                    return try JSONDecoder().decode(ToolAnswer.self, from: line)
                })
            }
        }
    }
}

/// The app's end. Nothing in it changes once it is made, and a dispatch source may be cancelled from any thread.
public final class BridgeServer: @unchecked Sendable {
    private let socket: Socket
    private let path: String
    private let source: any DispatchSourceRead

    public init(path: String = Bridge.path, answer: @escaping @Sendable (ToolCall) async -> ToolAnswer) throws {
        // A socket that nobody answers was left behind by a crash.
        if let other = try? Socket(connectingTo: path) {
            other.close()
            throw Bridge.Failure.isTaken
        }
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        unlink(path)

        let socket = try Socket(listeningAt: path)
        self.socket = socket
        self.path = path
        source = DispatchSource.makeReadSource(fileDescriptor: socket.descriptor, queue: DispatchQueue(label: "Helium agents"))
        source.setEventHandler {
            while let caller = socket.accept() {
                Thread.detachNewThread {
                    guard caller.isSameUser, let line = caller.readLine(), let call = try? JSONDecoder().decode(ToolCall.self, from: line) else { return caller.close() }
                    Task {
                        let answer = await answer(call)
                        if let data = try? JSONEncoder().encode(answer) { try? caller.write(line: data) }
                        caller.close()
                    }
                }
            }
        }
        source.setCancelHandler { socket.close() }
        source.resume()
    }

    deinit { stop() }

    public func stop() {
        guard !source.isCancelled else { return }
        unlink(path)
        source.cancel()
    }
}

private struct Socket: Sendable {
    let descriptor: Int32

    private init(_ descriptor: Int32) {
        self.descriptor = descriptor
        // Without these, writing to someone who left would end the whole app, and children would inherit the socket.
        #if canImport(Darwin)
        var on: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        #endif
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
    }

    init(connectingTo path: String) throws {
        self = try Self.make()
        guard try Self.withAddress(path, { connect(descriptor, $0, $1) }) == 0 else { throw failure("Helium Studio can’t be reached") }
    }

    init(listeningAt path: String) throws {
        self = try Self.make()
        // macOS turns callers away once the queue is full, so it is as long as the system allows.
        guard try Self.withAddress(path, { bind(descriptor, $0, $1) }) == 0, chmod(path, 0o600) == 0, listen(descriptor, SOMAXCONN) == 0 else {
            throw failure("Agents can’t reach Helium Studio")
        }
        _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
    }

    private static func make() throws -> Socket {
        #if canImport(Darwin)
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        #else
        let descriptor = socket(AF_UNIX, Int32(SOCK_STREAM.rawValue), 0)
        #endif
        guard descriptor >= 0 else { throw Bridge.Failure.system("No socket", errno) }
        return Socket(descriptor)
    }

    private func failure(_ what: String) -> Bridge.Failure {
        let code = errno
        close()
        return .system(what, code)
    }

    private static func withAddress(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32) throws -> Int32 {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let room = MemoryLayout.size(ofValue: address.sun_path), bytes = Array(path.utf8)
        guard bytes.count < room else { throw Bridge.Failure.system(path, ENAMETOOLONG) }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }

    func accept() -> Socket? {
        #if canImport(Darwin)
        let caller = Darwin.accept(descriptor, nil, nil)
        #else
        let caller = Glibc.accept(descriptor, nil, nil)
        #endif
        guard caller >= 0 else { return nil }
        // The caller speaks at once. One that doesn't may not keep a thread waiting.
        _ = fcntl(caller, F_SETFL, fcntl(caller, F_GETFL) & ~O_NONBLOCK)
        var patience = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(caller, SOL_SOCKET, SO_RCVTIMEO, &patience, socklen_t(MemoryLayout<timeval>.size))
        return Socket(caller)
    }

    var isSameUser: Bool {
        #if canImport(Darwin)
        var user = uid_t(), group = gid_t()
        return getpeereid(descriptor, &user, &group) == 0 && user == getuid()
        #else
        return true
        #endif
    }

    func write(line: Data) throws {
        var rest = line + [UInt8(ascii: "\n")]
        while !rest.isEmpty {
            let count = rest.withUnsafeBytes { bytes in
                #if canImport(Darwin)
                Darwin.write(descriptor, bytes.baseAddress, bytes.count)
                #else
                send(descriptor, bytes.baseAddress, bytes.count, Int32(MSG_NOSIGNAL))
                #endif
            }
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { throw Bridge.Failure.unanswered }
            rest = Data(rest.dropFirst(count))
        }
    }

    /// Up to the first line break. A megabyte is far more than any call needs.
    func readLine() -> Data? {
        var line = Data(), buffer = [UInt8](repeating: 0, count: 16_384)
        while line.count < 1 << 20 {
            let count = read(descriptor, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { return nil }
            if let end = buffer[..<count].firstIndex(of: UInt8(ascii: "\n")) { return line + buffer[..<end] }
            line.append(contentsOf: buffer[..<count])
        }
        return nil
    }

    func close() {
        #if canImport(Darwin)
        _ = Darwin.close(descriptor)
        #else
        _ = Glibc.close(descriptor)
        #endif
    }
}
