import Foundation
import HeliumSong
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

/// Keeps what the microphone hears of one sentence. The microphone adds to it, on a thread of its own.
final class Memo: Sendable {
    /// Nobody talks to a studio for longer, and agents only take so much.
    static let longest = 120.0

    private let state = Mutex((samples: [Int16](), rate: 0))

    func add(_ samples: some Collection<Int16>, rate: Double) {
        state.withLock { state in
            state.rate = Int(rate)
            state.samples += samples.prefix(max(Int(Self.longest * rate) - state.samples.count, 0))
        }
    }

    /// All of it so far. Nil if there is nothing.
    var recording: Recording? { state.withLock { $0.samples.isEmpty ? nil : Recording(samples: $0.samples, rate: $0.rate) } }
}
