import Foundation
import MCP

/// Hands calls to the server one after another. An agent can ask for several changes at once, and they become steps in
/// the order it wrote them.
actor InOrder: TransportWrapper {
    nonisolated let wrapped: any Transport
    private var turn = 0
    private var waiting: CheckedContinuation<Void, Never>?

    init(_ wrapped: any Transport) { self.wrapped = wrapped }

    func receive() async -> AsyncThrowingStream<Data, any Error> {
        let messages = await wrapped.receive()
        return AsyncThrowingStream { stream in
            let reading = Task {
                do {
                    for try await message in messages {
                        stream.yield(message)
                        if message.range(of: Data("tools/call".utf8)) != nil { await answered() }
                    }
                    stream.finish()
                } catch {
                    stream.finish(throwing: error)
                }
            }
            stream.onTermination = { _ in reading.cancel() }
        }
    }

    func send(_ data: Data, options: TransportSendOptions) async throws {
        try await wrapped.send(data, options: options)
        proceed()
    }

    /// Waits for the next answer. A call that takes long, because the app is still opening, doesn't hold up the rest.
    private func answered() async {
        turn += 1
        let this = turn
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            if turn == this { proceed() }
        }
        await withCheckedContinuation { waiting = $0 }
    }

    private func proceed() {
        waiting?.resume()
        waiting = nil
    }
}
