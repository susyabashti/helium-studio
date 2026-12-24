@testable import HeliumTalk
import Testing

struct SilenceTests {
    /// Goes through a list of (loudness, seconds, words understood meanwhile) and returns when the sentence was over.
    private func end(_ parts: [(Double, Double, Bool)]) -> Double? {
        var silence = Silence(), time = 0.0
        for (loudness, seconds, hasWords) in parts {
            for step in 0..<Int((seconds / 0.02).rounded()) {
                // A drum on every beat, 6 decibels louder than what is between.
                silence.hear(loudness + (step % 25 < 5 ? 0 : -6), for: 0.02)
                if hasWords, step % 20 == 0 { silence.hearWords() }
                time += 0.02
                if silence.isOver { return time }
            }
        }
        return nil
    }

    @Test func aPauseEndsTheSentence() throws {
        let over = try #require(end([(-60, 0.4, false), (-22, 1.5, true), (-60, 3, false)]))
        #expect(abs(over - 3.2) < 0.2)
    }

    @Test func musicInTheRoomDoesNotKeepItOpen() throws {
        let over = try #require(end([(-40, 0.4, false), (-22, 1.5, true), (-40, 3, false)]))
        #expect(abs(over - 3.2) < 0.2)
    }

    @Test func loudMusicOnlyTakesLonger() throws {
        let over = try #require(end([(-28, 0.4, false), (-22, 1.5, true), (-28, 6, false)]))
        #expect(over < 5)
    }

    @Test func thinkingForAMomentDoesNotEndIt() {
        #expect(end([(-22, 1.5, true), (-60, 0.9, false), (-24, 1.5, true)]) == nil)
        #expect(end([(-60, 5, false)]) == nil)
    }

    @Test func aSentenceThatCannotBeOverGetsMoreTime() {
        var silence = Silence()
        for _ in 0..<50 { silence.hear(-22, for: 0.02) }
        silence.hearWords(isOpen: true)
        for _ in 0..<115 { silence.hear(-60, for: 0.02) }
        #expect(!silence.isOver)
        for _ in 0..<35 { silence.hear(-60, for: 0.02) }
        #expect(silence.isOver)
    }

    @Test func theLogSaysNothingThatWasSaid() {
        let hearing = Hearing()
        hearing.hear(-20, for: 0.02)
        hearing.hear(-50, for: 0.02)
        hearing.hear("mute the drums")
        #expect(hearing.story.wholeMatch(of: /sound \d+ ms, words \d+ ms, 3 words, -50 to -20 dB/) != nil)
    }

    @Test func sayingNothingEndsItToo() throws {
        let over = try #require(end([(-60, 20, false)]))
        #expect(abs(over - Silence.wait) < 0.1)
    }
}
