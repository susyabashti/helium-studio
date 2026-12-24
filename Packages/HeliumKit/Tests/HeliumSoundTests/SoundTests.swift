import Foundation
import HeliumSong
@testable import HeliumSound
import Testing

struct SoundTests {
    let song = DiscoSession.session.song

    private func loudness(_ samples: some Collection<Float>) -> Double {
        20 * log10(sqrt(samples.reduce(0) { $0 + Double($1 * $1) } / Double(samples.count)) + 1e-9)
    }

    @Test func theFullSongIsLoudButNeverClips() {
        let sound = SoundFile.render(Arrangement(always: song), beats: 16)
        #expect(sound.left.allSatisfy { $0.isFinite && abs($0) < 0.95 })
        #expect(sound.right.allSatisfy { $0.isFinite && abs($0) < 0.95 })
        #expect((-15 ... -9).contains(loudness(sound.left)))
    }

    /// A converter draws a smooth wave through the samples, and the wave can rise above them.
    @Test func theWaveBetweenTheSamplesStaysUnderFullScale() {
        var loud = song
        for lane in Lane.allCases { loud.tracks[lane]?.mix.level = 6 }
        for sound in [SoundFile.render(Arrangement(always: song), beats: 8), SoundFile.render(Arrangement(always: loud), beats: 8)] {
            for side in [sound.left, sound.right] {
                var peak = 0.0
                for i in 32..<(side.count - 32) where max(abs(side[i]), abs(side[i + 1])) > 0.6 {
                    for step in 1..<8 {
                        let at = Double(step) / 8
                        peak = max(peak, abs((-31...32).reduce(0.0) { sum, k in
                            let x = Double.pi * (Double(k) - at), window = cos(x / 66)
                            return sum + Double(side[i + k]) * sin(x) / x * window * window
                        }))
                    }
                }
                #expect((0.8 ..< 0.95).contains(peak))
            }
        }
    }

    private func only(_ lane: Lane, _ change: (inout Track) -> Void = { _ in }) -> Arrangement {
        var only = Song()
        only.tracks[lane] = song.tracks[lane]
        change(&only.tracks[lane]!)
        return Arrangement(always: only)
    }

    @Test(arguments: Lane.allCases) func everyTrackCanBeHeard(lane: Lane) {
        let sound = SoundFile.render(only(lane), beats: 16)
        #expect(loudness(sound.left) > -36)
        #expect(loudness(sound.right) > -36)
    }

    @Test(arguments: Instrument.allCases) func everyInstrumentPlaysOnAnyRing(instrument: Instrument) {
        for lane in [instrument.lanes[0], .piano] {
            let notes = instrument.isKit ? song.tracks[.drums]!.notes : song.tracks[.piano]!.notes
            var only = Song()
            only.tracks[lane] = Track(name: "Test", instrument: instrument, notes: notes)
            let sound = SoundFile.render(Arrangement(always: only), beats: 8)
            #expect(sound.left.allSatisfy { $0.isFinite && abs($0) < 0.95 })
            #expect(loudness(sound.left) > -38)
        }
    }

    @Test(arguments: Effect.allCases) func everyEffectChangesTheSound(effect: Effect) {
        let plain = SoundFile.render(only(.chords) { $0 = Track(name: "Test", instrument: .strings, notes: $0.notes) }, beats: 8).left
        let changed = SoundFile.render(only(.chords) {
            $0 = Track(name: "Test", instrument: .strings, notes: $0.notes)
            $0.effects[effect] = 1
        }, beats: 8).left
        #expect(changed.allSatisfy { $0.isFinite && abs($0) < 0.95 })
        if effect == .pump { return }                                         // there is no kick to duck under here
        #expect(loudness(zip(plain, changed).map { $0 - $1 }) > loudness(plain) - 20)
    }

    @Test func aMutedTrackIsSilentAndLevelIsInDecibels() {
        #expect(loudness(SoundFile.render(only(.bass) { $0.mix.isMuted = true }, beats: 4).left) < -100)
        let quiet = loudness(SoundFile.render(only(.lead) { $0.mix.level = -12 }, beats: 16).left)
        #expect(abs(quiet + 12 - loudness(SoundFile.render(only(.lead), beats: 16).left)) < 1)
    }

    @Test func theSpeedChangesOnTheBar() {
        let synth = Synth(sampleRate: 48_000)
        var left = [Float](repeating: 0, count: 480), right = left
        var arrangement = Arrangement(always: song), faster = song
        faster.tempo = 180
        arrangement.change(to: faster, at: 4)
        synth.setArrangement(arrangement)
        synth.seek(to: 0)
        synth.play()
        for _ in 0..<190 { synth.render(left: &left, right: &right, frames: 480, hostTime: 1) }
        #expect(abs(synth.clock.beatsPerSecond - Song.defaultTempo / 60) < 0.001)
        for _ in 0..<20 { synth.render(left: &left, right: &right, frames: 480, hostTime: 1) }
        #expect(synth.clock.beatsPerSecond == 3)
    }

    @Test func nothingPlaysBeforeTheFirstStep() {
        let sound = SoundFile.render(Arrangement(DiscoSession.session, from: 0, spacing: 16), from: -2, beats: 3)
        let first = Int(2 * 60 / Song.defaultTempo * 48_000)
        #expect(sound.left[..<(first - 64)].allSatisfy { abs($0) < 1e-4 })
        #expect(loudness(sound.left[first...]) > -30)
    }

    @Test func theKickLandsOnTheBeat() {
        let sound = SoundFile.render(only(.drums), beats: 4).left
        let beat = 60 / Song.defaultTempo * 48_000
        for index in 1..<4 {
            let at = Int(Double(index) * beat)
            #expect(loudness(sound[at..<(at + 1200)]) > loudness(sound[(at - 1200)..<at]) + 6)
        }
    }

    @Test func theClockFollowsWhatWasRendered() {
        let synth = Synth(sampleRate: 48_000)
        var left = [Float](repeating: 0, count: 480), right = left
        var arrangement = Arrangement(), song = Song()
        song.tempo = 120
        arrangement.change(to: song, at: 0)
        synth.setArrangement(arrangement)
        synth.seek(to: 8)
        #expect(synth.clock.beat == 8)
        synth.play()
        for _ in 0..<100 { synth.render(left: &left, right: &right, frames: 480, hostTime: 1) }
        #expect(synth.clock.playing)
        #expect(abs(synth.clock.beat - (8 + 0.99 * 2)) < 0.001)
    }

    @Test func jumpingElsewhereDoesNotClick() {
        let synth = Synth(sampleRate: 48_000)
        var left = [Float](repeating: 0, count: 480), right = left, sound: [Float] = []
        synth.setArrangement(Arrangement(always: song))
        synth.play()
        for _ in 0..<60 { synth.render(left: &left, right: &right, frames: 480, hostTime: 1) }
        synth.setArrangement(Arrangement())
        synth.seek(to: -2)
        for _ in 0..<20 {
            synth.render(left: &left, right: &right, frames: 480, hostTime: 1)
            sound += left
        }
        #expect(synth.clock.beat > -2 && synth.clock.beat < -1.5)
        #expect(loudness(sound.suffix(480)) < -80)
        #expect(sound[4800...].allSatisfy { abs($0) < 0.01 })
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

    @Test func theMusicStepsBackWhileSomebodyTalks() {
        let synth = Synth(sampleRate: 48_000)
        synth.setArrangement(Arrangement(always: song))
        synth.play()
        func render(seconds: Double) -> [Float] {
            var left = [Float](repeating: 0, count: 480), right = left, sound: [Float] = []
            for _ in 0..<Int(seconds * 100) {
                synth.render(left: &left, right: &right, frames: 480, hostTime: 1)
                sound += left
            }
            return sound
        }
        /// How much of the sound changes from one sample to the next, which is what makes speech hard to follow.
        func edge(_ sound: [Float]) -> Double { loudness(zip(sound, sound.dropFirst()).map { $1 - $0 }) }

        let before = render(seconds: 2)
        synth.setAway(true)
        let onTheWay = render(seconds: 0.3), away = render(seconds: 2)
        synth.setAway(false)
        _ = render(seconds: 1)
        let after = render(seconds: 2)
        #expect(loudness(before) - loudness(away) > 10)
        #expect(edge(before) - edge(away) > 20)
        #expect(loudness(away) > -45)                                         // still there
        #expect(abs(loudness(before) - loudness(after)) < 3)
        let step = zip(onTheWay, onTheWay.dropFirst()).map { abs($1 - $0) }.max() ?? 0
        #expect(step <= (zip(before, before.dropFirst()).map { abs($1 - $0) }.max() ?? 0) * 1.1)
    }
}
