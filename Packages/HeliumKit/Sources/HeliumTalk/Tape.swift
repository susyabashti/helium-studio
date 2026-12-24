import Foundation
import HeliumSong
import Synchronization

/// What the microphone hears, with the time it heard it. The microphone adds to it while others read.
public final class Tape: Sendable {
    public static let rate = 48_000.0

    private struct State {
        var samples: [Float] = []
        /// When the first sample was heard, on the clock of `CACurrentMediaTime`.
        var start: Double?
        var thirds = Thirds()
    }

    private let state = Mutex(State())

    public init() {}

    /// Adds the next piece, which ended at this time. Answers with the same at the rate that `PitchFinder` wants.
    func record(_ sound: [Float], until end: Double) -> [Float] {
        state.withLock { state in
            let start = state.start ?? end - Double(sound.count) / Self.rate
            state.start = start
            // Pieces follow each other without a gap, unless the Mac was too busy for one.
            let missing = Int(((end - start) * Self.rate).rounded()) - state.samples.count - sound.count
            if missing > Int(0.02 * Self.rate) { state.samples += [Float](repeating: 0, count: missing) }
            state.samples += sound
            return state.thirds.take(sound)
        }
    }

    /// Everything between two moments, with silence for what is not there.
    public func samples(from time: Double, to end: Double) -> [Float] {
        state.withLock { state in
            let count = Int(((end - time) * Self.rate).rounded()), first = Int(((time - (state.start ?? time)) * Self.rate).rounded())
            let from = max(first, 0), to = min(first + count, state.samples.count)
            guard from < to else { return [Float](repeating: 0, count: max(count, 0)) }
            return [Float](repeating: 0, count: from - first) + state.samples[from..<to] + [Float](repeating: 0, count: first + count - to)
        }
    }

    /// What a voice does in samples of this rate. The first of them is from `beat`.
    public static func readings(of samples: [Float], from beat: Double, tempo: Double) -> [Hum.Reading] {
        var finder = PitchFinder(rate: PitchFinder.rate), thirds = Thirds()
        return finder.hear(thirds.take(samples)).map { Hum.Reading(beat: beat + $0.seconds * tempo / 60, pitch: $0.pitch, loudness: $0.loudness) }
    }

    /// Makes one sample out of three.
    private struct Thirds {
        private var rest: [Float] = []

        mutating func take(_ samples: [Float]) -> [Float] {
            let all = rest + samples, count = all.count / 3
            rest = Array(all[(count * 3)...])
            return (0..<count).map { (all[$0 * 3] + all[$0 * 3 + 1] + all[$0 * 3 + 2]) / 3 }
        }
    }
}
