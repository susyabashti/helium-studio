import Foundation
import Synchronization

/// How it goes with a sentence. The threads that hear something tell it, and the one that waits for the end asks it.
final class Hearing: Sendable {
    enum Mark: CaseIterable { case sound, words, end, all, sentence }

    private struct State {
        var silence = Silence()
        var words = ""
        /// When it got there, in milliseconds.
        var marks: [Mark: Int] = [:]
        var loudness: ClosedRange<Double>?
    }

    private let begin = ContinuousClock.now
    private let state = Mutex(State())

    /// `loudness` is in decibels below full scale.
    func hear(_ loudness: Double, for seconds: Double) {
        reach(.sound)
        state.withLock {
            $0.silence.hear(loudness, for: seconds)
            $0.loudness = $0.loudness.map { min($0.lowerBound, loudness)...max($0.upperBound, loudness) } ?? loudness...loudness
        }
    }

    /// All the words so far.
    func hear(_ words: String) {
        reach(.words)
        state.withLock {
            // “Drums” can become “drums” much later.
            if Draft.plain(words) != Draft.plain($0.words) { $0.silence.hearWords(isOpen: Phrases.isOpen(words)) }
            $0.words = words
        }
    }

    /// They have stopped talking.
    var isOver: Bool { state.withLock { $0.silence.isOver } }

    /// Only the first time counts.
    func reach(_ mark: Mark) { state.withLock { if $0.marks[mark] == nil { $0.marks[mark] = Int(begin.duration(to: .now) / .milliseconds(1)) } } }

    /// How long everything took, but never what was said.
    var story: String {
        state.withLock { state in
            let times = Mark.allCases.compactMap { mark in state.marks[mark].map { "\(mark) \($0) ms" } }
            let loudness = state.loudness.map { ["\(Int($0.lowerBound)) to \(Int($0.upperBound)) dB"] } ?? []
            return (times + ["\(state.words.split(separator: " ").count) words"] + loudness).joined(separator: ", ")
        }
    }
}
