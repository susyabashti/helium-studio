import Foundation
import Synchronization

extension Command {
    struct Outcome: Sendable {
        var status: Int32
        /// What it printed, and then what it complained about.
        var output: Data
        var errors: String
    }

    struct TookTooLong: LocalizedError {
        var program: String
        var errorDescription: String? { "\(program) did not answer." }
    }

    private final class Mark: Sendable {
        let value = Atomic(false)
    }

    /// Runs the program to its end.
    func run(within limit: Duration) async throws -> Outcome {
        let process = Process(), output = Pipe(), errors = Pipe()
        process.executableURL = URL(filePath: program)
        process.arguments = arguments
        if !environment.isEmpty { process.environment = environment }
        process.currentDirectoryURL = folder
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = errors
        let isLate = Mark()

        let outcome: Outcome = try await withCheckedThrowingContinuation { done in
            do { try process.run() } catch { return done.resume(throwing: error) }
            // Something it started may keep the pipes open after it is gone, so the clock decides and not the pipes.
            let alarm = Task {
                try await Task.sleep(for: limit)
                isLate.value.store(true, ordering: .relaxed)
                process.terminate()
                try? output.fileHandleForReading.close()
                try? errors.fileHandleForReading.close()
            }
            Thread.detachNewThread {
                let complaints = Mutex(Data()), read = DispatchSemaphore(value: 0)
                Thread.detachNewThread {
                    let data = (try? errors.fileHandleForReading.readToEnd()) ?? Data()
                    complaints.withLock { $0 = data }
                    read.signal()
                }
                let printed = (try? output.fileHandleForReading.readToEnd()) ?? Data()
                read.wait()
                process.waitUntilExit()
                alarm.cancel()
                done.resume(returning: Outcome(status: process.terminationStatus, output: printed, errors: complaints.withLock { String(decoding: $0, as: UTF8.self) }))
            }
        }
        if isLate.value.load(ordering: .relaxed) { throw TookTooLong(program: URL(filePath: program).lastPathComponent) }
        return outcome
    }
}
