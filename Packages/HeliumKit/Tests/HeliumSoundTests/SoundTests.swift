import Foundation
import HeliumDSP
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

    @Test(arguments: Lane.played) func everyTrackCanBeHeard(lane: Lane) {
        let sound = SoundFile.render(only(lane), beats: 16)
        #expect(loudness(sound.left) > -36)
        #expect(loudness(sound.right) > -36)
    }

    @Test(arguments: Instrument.played) func everyInstrumentPlaysOnAnyRing(instrument: Instrument) {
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
        synth.setAway(1)
        let onTheWay = render(seconds: 0.3), away = render(seconds: 2)
        synth.setAway(0)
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

struct SingingTests {
    private let rate = 48_000.0, song = DiscoSession.session.song

    /// Somebody who sings an A below middle C, and an E after 8 beats, with a breath between any two bars.
    private var singer: (take: Take, samples: [Float]) {
        let lead = 0.25, second = Song.defaultTempo / 60, count = Int((2 * lead + Song.beats / second) * rate)
        func pitch(_ beat: Double) -> Double? { (0..<Song.beats).contains(beat) && beat.truncatingRemainder(dividingBy: 4) < 3.5 ? (beat < 8 ? 57.2 : 63.8) : nil }
        var phase = 0.0
        let samples = (0..<count).map { index -> Float in
            let beat = (Double(index) / rate - lead) * second, since = beat.truncatingRemainder(dividingBy: 4)
            guard let pitch = pitch(beat) else { return 0 }
            phase += 440 * pow(2, (pitch - 69) / 12) / rate
            return Float((1...12).reduce(0.0) { $0 + sin(2 * .pi * phase * Double($1)) / Double($1) } * 0.1 * min(since * 20, (3.5 - since) * 20, 1))
        }
        let line = stride(from: -lead * second, to: Song.beats, by: 0.02).map { Hum.Reading(beat: $0, pitch: pitch($0), loudness: pitch($0) == nil ? -80 : -18) }
        return (Take(id: "test", tempo: Song.defaultTempo, lead: lead, line: Hum(line), sound: Data()), samples)
    }

    private func sound(_ voice: Voice, tempo: Double = Song.defaultTempo) -> Sound {
        singer.take.sing(Recipe(Vocal(take: "test", voice: voice), tempo: tempo, harmony: song.harmony), samples: singer.samples, rate: rate)
    }

    private func loudness(_ samples: some Collection<Float>) -> Double {
        20 * log10(sqrt(samples.reduce(0) { $0 + Double($1 * $1) } / Double(samples.count)) + 1e-9)
    }

    /// How many semitones above A 4 the sound repeats itself at, looked for around where it should.
    private func pitch(_ samples: ArraySlice<Float>, near pitch: Double) -> Double {
        let start = samples.startIndex, size = 6000
        let best = stride(from: -0.8, through: 0.8, by: 0.05).map { off -> (Double, Float) in
            let lag = rate / (440 * pow(2, (pitch + off - 69) / 12)), whole = Int(lag), rest = Float(lag - Double(whole))
            return (pitch + off, (0..<size).reduce(0) { sum, i in
                sum + samples[start + i] * (samples[start + i + whole] * (1 - rest) + samples[start + i + whole + 1] * rest)
            })
        }
        return best.max { $0.1 < $1.1 }!.0
    }

    @Test(arguments: Voice.allCases) func everyVoiceFillsTheLoop(voice: Voice) {
        let (left, right) = sound(voice).samples
        #expect(abs(Double(left.count) - Song.beats * 60 / Song.defaultTempo * rate) <= 1)
        for side in [left, right] {
            #expect(side.allSatisfy { $0.isFinite && abs($0) < 1.5 })
            #expect((-30 ... -10).contains(loudness(side)), "\(loudness(side))")
        }
        if voice == .natural { #expect(loudness(left) > loudness(left[Int(3.7 * 60 / 122 * rate)..<Int(3.9 * 60 / 122 * rate)]) + 25) }
    }

    @Test func aTunedVoiceIsOnTheNote() {
        let beat = 60 / Song.defaultTempo * rate, natural = sound(.natural).samples.left, tuned = sound(.tuned).samples.left
        for (at, sung, meant) in [(5.0, 57.2, 57.0), (13, 63.8, 64)] {
            #expect(abs(pitch(natural[Int(at * beat)...], near: sung) - sung) < 0.08)
            #expect(abs(pitch(tuned[Int(at * beat)...], near: sung) - meant) < 0.08)
        }
    }

    @Test func aVoiceKeepsItsPitchInASlowerSong() {
        let slow = sound(.natural, tempo: 90).samples.left, beat = 60.0 / 90 * rate
        #expect(abs(Double(slow.count) - Song.beats * beat) <= 1)
        #expect(abs(pitch(slow[Int(5 * beat)...], near: 57.2) - 57.2) < 0.1)
        #expect(abs(pitch(slow[Int(13 * beat)...], near: 63.8) - 63.8) < 0.1)
    }

    private func play(_ arrangement: Arrangement, beats: Double, insert: Insert? = nil) -> [Float] {
        let synth = Synth(sampleRate: rate), ready = [Voice.natural: sound(.natural)]
        var left = [Float](repeating: 0, count: 480), right = left, all: [Float] = []
        synth.setArrangement(arrangement, sound: { ready[$0.vocal.voice] }, insert: { _ in insert })
        synth.play()
        for _ in 0..<Int(beats * 60 / Song.defaultTempo * 100) {
            synth.render(left: &left, right: &right, frames: 480, hostTime: 1)
            all += left
        }
        return all
    }

    private func singing(_ voice: Voice = .natural) -> Song {
        var song = Song()
        song.tracks[.vocals] = Track(name: "Vocals", Vocal(take: "test", voice: voice))
        for effect in Effect.allCases { song.tracks[.vocals]!.effects[effect] = 0 }
        return song
    }

    @Test func aRecordingPlaysInTimeRoundAndRound() {
        let sound = play(Arrangement(always: singing()), beats: 24), beat = 60 / Song.defaultTempo * rate
        for bar in 1..<6 {
            let at = Int(Double(bar) * 4 * beat)
            #expect(loudness(sound[(at - 4800)..<(at - 1200)]) < -45, "the breath before bar \(bar)")
            #expect(loudness(sound[(at + 2400)..<(at + 6000)]) > -30, "bar \(bar)")
        }
        func step(_ sound: ArraySlice<Float>) -> Float { zip(sound, sound.dropFirst()).map { abs($1 - $0) }.max() ?? 0 }
        #expect(step(sound[...]) < step(sound[Int(13 * beat)..<Int(14 * beat)]) * 1.5, "no clicks")
    }

    @Test func aRecordingThatIsNotReadyIsSilent() {
        #expect(loudness(play(Arrangement(always: singing(.robot)), beats: 4)) < -90)
    }

    @Test func aPlugInHearsTheTrack() {
        let plain = play(Arrangement(always: singing()), beats: 6)
        let insert = Insert(helium_insert_create(nil, { _, left, right, frames, _, _, _ in
            for index in 0..<Int(frames) { (left![index], right![index]) = (left![index] * 0.5, right![index] * 0.5) }
        }, { _ in }), delay: 0)
        let half = play(Arrangement(always: singing()), beats: 6, insert: insert)
        #expect(abs(loudness(plain) - loudness(half) - 6) < 1.5)
    }

    /// It gives back what it was given, only later.
    private final class Later {
        var left: [Float], right: [Float], at = 0, next = 0.0
        init(frames: Int) { (left, right) = ([Float](repeating: 0, count: frames), [Float](repeating: 0, count: frames)) }

        static func insert(frames: Int) -> Insert {
            Insert(helium_insert_create(Unmanaged.passRetained(Later(frames: frames)).toOpaque(), { context, left, right, frames, beat, tempo, isPlaying in
                let line = Unmanaged<Later>.fromOpaque(context!).takeUnretainedValue()
                if isPlaying, abs(beat - line.next) > 0.001 { for index in line.left.indices { (line.left[index], line.right[index]) = (0, 0) } }
                if isPlaying { line.next = beat + Double(frames) * tempo / 48_000 }
                for index in 0..<Int(frames) {
                    swap(&line.left[line.at], &left![index])
                    swap(&line.right[line.at], &right![index])
                    line.at = (line.at + 1) % line.left.count
                }
            }, { Unmanaged<Later>.fromOpaque($0!).release() }), delay: frames)
        }
    }

    /// A track of the disco song from its first beat on, and after a jump and a rest.
    private func playParts(of lane: Lane, insert: Insert?) -> [[Float]] {
        let synth = Synth(sampleRate: rate)
        var song = DiscoSession.session.song
        song.tracks = song.tracks.filter { $0.key == lane }
        var left = [Float](repeating: 0, count: 512), right = left
        func listen(_ blocks: Int) -> [Float] {
            (0..<blocks).flatMap { _ in
                synth.render(left: &left, right: &right, frames: 512, hostTime: 1)
                return left
            }
        }
        synth.setArrangement(Arrangement(always: song), insert: { _ in insert })
        synth.play()
        let first = listen(200)
        synth.seek(to: 4)
        _ = listen(20)
        synth.pause()
        _ = listen(100)
        synth.seek(to: 8)
        synth.play()
        return [first, listen(200)]
    }

    @Test(arguments: [Lane.drums, .chords, .bass]) func aPlugInThatTakesTimeLosesNothing(lane: Lane) {
        let dry = playParts(of: lane, insert: nil), wet = playParts(of: lane, insert: Later.insert(frames: 1024))
        for (dry, wet) in zip(dry, wet) {
            // Everything waits for the slowest, and then plays together.
            #expect(loudness(wet[..<1000]) < -90)
            // The sound fades in where it starts, which is over by the time the late track is heard.
            let late = wet.dropFirst(1024), off = zip(dry, late).dropFirst(4800).map { abs($0 - $1) }.max()!
            #expect(off < 0.006, "\(off)")
            #expect((0..<3).contains(loudness(late.prefix(4800)) - loudness(dry[..<4800])), "the first note")
        }
    }

    /// At this speed a beat is a whole number of blocks, and a note falls right between two of them.
    @Test func noNoteIsPlayedTwice() {
        var song = Song()
        song.tempo = 120
        song.tracks[.drums] = Track(name: "Drums", instrument: .discoKit, notes: (0..<16).map { Note(.kick, beat: Double($0), length: 0.2) })
        let sound = play(Arrangement(always: song), beats: 64 * 122 / 120), beat = Int(rate / 2)
        let beats = (1..<60).map { loudness(sound[($0 * beat)..<($0 * beat + 6000)]) }
        #expect(beats.max()! - beats.min()! < 0.5, "\(beats)")
    }
}
