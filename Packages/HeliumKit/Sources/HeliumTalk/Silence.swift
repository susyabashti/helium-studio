import Foundation
import Synchronization

/// Notices that somebody has stopped talking, also while music plays in the room.
///
/// A voice close to the Mac is louder than the music, which steps back meanwhile. So a pause is measured against how
/// loud the voice was, and not against silence.
struct Silence {
    /// How long a pause has to be. Shorter ones happen in the middle of a sentence, and the last word before one comes up to a second late.
    static let pause = 1.2
    /// The ear understands about a second at a time. After this long without a new word, what is still loud can't be speech.
    static let patience = 2.2
    /// How much longer it waits for the rest of a sentence that can't be over yet.
    static let thinking = 1.6
    /// Somebody who says nothing at all has changed their mind.
    static let wait = 8.0

    private var smooth = -100.0, loudest = -100.0, quietFor = 0.0, sinceWords = 0.0, hasWords = false, isOpen = false

    /// `loudness` is in decibels below full scale.
    mutating func hear(_ loudness: Double, for seconds: Double) {
        smooth += (loudness - smooth) * (1 - exp(-seconds / 0.06))            // a click is no voice
        loudest = max(smooth, loudest - 1.5 * seconds)                        // people end more softly than they start
        quietFor = smooth < loudest - 14 ? quietFor + seconds : 0
        sinceWords += seconds
    }

    /// `isOpen` after a word such as “a” or “with”: whoever stops there is thinking.
    mutating func hearWords(isOpen: Bool = false) {
        self.isOpen = isOpen
        hasWords = true
        sinceWords = 0
    }

    var isOver: Bool {
        let more = isOpen ? Self.thinking : 0
        return hasWords ? quietFor >= Self.pause + more && sinceWords >= 0.4 || sinceWords >= Self.patience + more : sinceWords >= Self.wait
    }
}

/// How loud the person is right now, from 0 to 1. Any thread may read it.
public final class Level: Sendable {
    private let bits = Atomic<UInt64>(0)

    public internal(set) var value: Double {
        get { Double(bitPattern: bits.load(ordering: .relaxed)) }
        set { bits.store(newValue.bitPattern, ordering: .relaxed) }
    }

    /// From a whisper across the room to a loud voice at the desk.
    func hear(_ loudness: Double) { value = min(max((loudness + 52) / 38, 0), 1) }
}
