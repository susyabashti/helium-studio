import Foundation
import Synchronization

/// Something that was said, or typed.
public struct Sentence: Equatable, Sendable, ExpressibleByStringLiteral {
    /// What they mean, as far as this Mac can tell.
    public var text: String
    /// What it heard word for word, if that is something else.
    public var heard: String?
    /// Their voice, for an agent that can listen to it as well.
    public var voice: Recording?

    public init(_ text: String, heard: String? = nil, voice: Recording? = nil) {
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        self.heard = heard.flatMap { Draft.plain($0) == Draft.plain(text) ? nil : $0 }
        self.voice = voice
    }

    public init(stringLiteral text: String) { self.init(text) }
}

/// A voice, in one channel. This is all that speech needs, and what agents bring a recording down to anyway.
public struct Recording: Equatable, Sendable {
    var samples: [Int16]
    var rate: Int

    /// Nobody talks to a studio for longer, and agents only take so much.
    static let longest = 120.0

    /// It as a WAV file.
    var file: Data {
        var file = Data()
        func add(_ text: String) { file += Data(text.utf8) }
        func add<Number: FixedWidthInteger>(_ number: Number) { withUnsafeBytes(of: number.littleEndian) { file += Data($0) } }
        let bytes = samples.count * 2
        add("RIFF"); add(UInt32(36 + bytes)); add("WAVE")
        add("fmt "); add(UInt32(16)); add(UInt16(1)); add(UInt16(1)); add(UInt32(rate)); add(UInt32(rate * 2)); add(UInt16(2)); add(UInt16(16))
        add("data"); add(UInt32(bytes))
        file += samples.map(\.littleEndian).withUnsafeBytes { Data($0) }
        return file
    }
}

/// Keeps what the microphone hears of one sentence. The microphone adds to it, on a thread of its own.
final class Memo: Sendable {
    private let state = Mutex((samples: [Int16](), rate: 0))

    func add(_ samples: some Collection<Int16>, rate: Double) {
        state.withLock { state in
            state.rate = Int(rate)
            state.samples += samples.prefix(max(Int(Recording.longest * rate) - state.samples.count, 0))
        }
    }

    /// All of it so far. Nil if there is nothing.
    var recording: Recording? { state.withLock { $0.samples.isEmpty ? nil : Recording(samples: $0.samples, rate: $0.rate) } }
}
