import Foundation
import HeliumSong
@testable import HeliumSound
import Testing

struct SoundTests {
    let song = Song.fold(DiscoSession.steps)

    private func loudness(_ samples: some Collection<Float>) -> Double {
        20 * log10(sqrt(samples.reduce(0) { $0 + Double($1 * $1) } / Double(samples.count)) + 1e-9)
    }

    @Test func theFullSongIsLoudButNeverClips() {
        let sound = SoundFile.render(Arrangement(always: song), beats: 16)
        #expect(sound.left.allSatisfy { $0.isFinite && abs($0) < 0.95 })
        #expect(sound.right.allSatisfy { $0.isFinite && abs($0) < 0.95 })
        #expect((-15 ... -9).contains(loudness(sound.left)))
    }

    @Test(arguments: Lane.allCases) func everyTrackCanBeHeard(lane: Lane) throws {
        let sound = SoundFile.render(Arrangement(always: [lane: try #require(song[lane])]), beats: 16)
        #expect(loudness(sound.left) > -36)
        #expect(loudness(sound.right) > -36)
    }

    @Test func nothingPlaysBeforeTheFirstStep() {
        let sound = SoundFile.render(Arrangement(steps: DiscoSession.steps, from: 0, spacing: 16), from: -2, beats: 3)
        let first = Int(2 * 60 / Song.tempo * 48_000)
        #expect(sound.left[..<(first - 64)].allSatisfy { abs($0) < 1e-4 })
        #expect(loudness(sound.left[first...]) > -30)
    }

    @Test func theKickLandsOnTheBeat() {
        let sound = SoundFile.render(Arrangement(always: [.drums: song[.drums]!]), beats: 4).left
        let beat = 60 / Song.tempo * 48_000
        for index in 1..<4 {
            let at = Int(Double(index) * beat)
            #expect(loudness(sound[at..<(at + 1200)]) > loudness(sound[(at - 1200)..<at]) + 6)
        }
    }

    @Test func theClockFollowsWhatWasRendered() {
        let synth = Synth(sampleRate: 48_000)
        var left = [Float](repeating: 0, count: 480), right = left
        synth.setTempo(120)
        synth.seek(to: 8)
        synth.play()
        for _ in 0..<100 { synth.render(left: &left, right: &right, frames: 480, hostTime: 1) }
        #expect(synth.clock.playing)
        #expect(abs(synth.clock.beat - (8 + 0.99 * 2)) < 0.001)
    }

    @Test func pausingFadesToSilence() {
        let synth = Synth(sampleRate: 48_000)
        var left = [Float](repeating: 0, count: 480), right = left
        synth.setArrangement(Arrangement(always: song))
        synth.play()
        for _ in 0..<100 { synth.render(left: &left, right: &right, frames: 480, hostTime: 1) }
        #expect(!synth.isSilent)
        synth.pause()
        for _ in 0..<50 { synth.render(left: &left, right: &right, frames: 480, hostTime: 1) }
        #expect(synth.isSilent)
        #expect(!synth.clock.playing)
        #expect(left.allSatisfy { $0 == 0 })
    }
}
