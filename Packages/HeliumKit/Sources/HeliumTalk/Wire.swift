import Foundation
import HeliumAgent

/// A program that is spoken to in JSON-RPC 2.0: one message a line, over its standard input and output. Both sides
/// may ask the other something.
actor Wire {
    /// What the program asks or tells us. The answer goes back only if it asked.
    typealias Handler = @Sendable (_ method: String, _ params: JSON) async throws -> JSON

    struct Refused: LocalizedError, Equatable {
        var code: Int
        var message: String
        var data: JSON?

        var errorDescription: String? { message }

        static func unknown(_ method: String) -> Refused { Refused(code: -32601, message: "Method not found: \(method)") }
    }

    /// The program ended. What it said last on standard error is usually the reason.
    struct Ended: LocalizedError, Equatable {
        var lastWords: String
        var errorDescription: String? { lastWords.isEmpty ? "It stopped by itself." : lastWords }
    }

    private let process = Process()
    private let input = Pipe(), output = Pipe(), errors = Pipe()
    private let handler: Handler
    private var waiting: [Int: CheckedContinuation<JSON, any Error>] = [:]
    private var lastID = 0
    private var lastWords: [String] = []
    private var ending: Ended?
    private var isStopping = false

    init(_ command: Command, handler: @escaping Handler) throws {
        self.handler = handler
        process.executableURL = URL(filePath: command.program)
        process.arguments = command.arguments
        process.environment = command.environment
        process.currentDirectoryURL = command.folder
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        #if canImport(Darwin)
        // Writing to a program that has just ended would otherwise end this app too.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        #endif

        try process.run()

        // Messages must be handled in the order they arrive, so one task takes them from one stream.
        let (lines, line) = AsyncStream.makeStream(of: Data.self)
        Self.read(output.fileHandleForReading) { line.yield($0) } whenDone: { line.finish() }
        let (complaints, complaint) = AsyncStream.makeStream(of: Data.self)
        Self.read(errors.fileHandleForReading) { complaint.yield($0) } whenDone: { complaint.finish() }
        Task { [weak self] in
            for await data in complaints { await self?.remember(String(decoding: data, as: UTF8.self)) }
        }
        Task { [weak self] in
            for await data in lines { await self?.take(data) }
            // Its last words may still be on their way.
            try? await Task.sleep(for: .milliseconds(50))
            await self?.end()
        }
    }

    deinit { if process.isRunning { process.terminate() } }

    /// Asks the program something and waits for the answer.
    func ask(_ method: String, _ params: JSON) async throws -> JSON {
        if let ending { throw ending }
        lastID += 1
        let id = lastID
        return try await withCheckedThrowingContinuation { answer in
            waiting[id] = answer
            send(["jsonrpc": "2.0", "id": .number(Double(id)), "method": .text(method), "params": params])
        }
    }

    func tell(_ method: String, _ params: JSON) {
        send(["jsonrpc": "2.0", "method": .text(method), "params": params])
    }

    /// Closing its input asks the program to leave. One that doesn't is ended.
    func stop() {
        guard !isStopping else { return }
        isStopping = true
        try? input.fileHandleForWriting.close()
        Task {
            try? await Task.sleep(for: .seconds(1))
            if process.isRunning { process.terminate() }
        }
    }

    private func send(_ message: JSON) {
        guard ending == nil, !isStopping, let data = try? JSONEncoder().encode(message) else { return }
        // A program that is gone shows up as the end of its output, which wakes everybody who waits.
        try? input.fileHandleForWriting.write(contentsOf: data + [UInt8(ascii: "\n")])
    }

    private func take(_ data: Data) {
        guard let message = try? JSONDecoder().decode(JSON.self, from: data) else { return }      // some print a greeting first
        if let method = message["method"]?.text {
            let params = message["params"] ?? [:]
            guard let id = message["id"] else {
                let handler = handler
                order = Task { [order] in
                    await order?.value
                    _ = try? await handler(method, params)
                }
                return
            }
            // Whatever it told us before it asked comes first: it may ask about something that it has just announced.
            Task { [handler, order] in
                await order?.value
                do {
                    reply(["jsonrpc": "2.0", "id": id, "result": try await handler(method, params)])
                } catch {
                    let refused = error as? Refused ?? Refused(code: -32603, message: error.localizedDescription)
                    reply(["jsonrpc": "2.0", "id": id, "error": ["code": .number(Double(refused.code)), "message": .text(refused.message)]])
                }
            }
        } else if let id = message["id"]?.number, let answer = waiting.removeValue(forKey: Int(id)) {
            // Whatever it told us before the answer comes first.
            Task { [order] in
                await order?.value
                if let error = message["error"] {
                    answer.resume(throwing: Refused(code: Int(error["code"]?.number ?? 0), message: error["message"]?.text ?? "It refused.", data: error["data"]))
                } else {
                    answer.resume(returning: message["result"] ?? [:])
                }
            }
        }
    }

    /// The last thing the program told us that is still being handled.
    private var order: Task<Void, Never>?

    private func reply(_ message: JSON) { send(message) }

    private func remember(_ line: String) {
        lastWords = lastWords.suffix(7) + [line]
    }

    private func end() {
        let ended = Ended(lastWords: lastWords.joined(separator: "\n"))
        ending = ended
        for answer in waiting.values { answer.resume(throwing: ended) }
        waiting = [:]
        if process.isRunning { process.terminate() }
    }

    /// Reads lines on a thread of its own until the other side closes.
    private static func read(_ file: FileHandle, line: @escaping @Sendable (Data) -> Void, whenDone: @escaping @Sendable () -> Void) {
        Thread.detachNewThread {
            var rest = Data(), buffer = [UInt8](repeating: 0, count: 65_536)
            while true {
                let count = Foundation.read(file.fileDescriptor, &buffer, buffer.count)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { break }
                rest += buffer[..<count]
                while let end = rest.firstIndex(of: UInt8(ascii: "\n")) {
                    if end > rest.startIndex { line(Data(rest[rest.startIndex..<end])) }
                    rest = Data(rest[(end + 1)...])
                }
            }
            if !rest.isEmpty { line(rest) }
            whenDone()
        }
    }
}

/// A program and everything it is started with.
public struct Command: Equatable, Sendable {
    public var program: String
    public var arguments: [String]
    public var environment: [String: String]
    public var folder: URL?

    public init(_ program: String, _ arguments: [String] = [], environment: [String: String] = [:], in folder: URL? = nil) {
        self.program = program
        self.arguments = arguments
        self.environment = environment
        self.folder = folder
    }
}
