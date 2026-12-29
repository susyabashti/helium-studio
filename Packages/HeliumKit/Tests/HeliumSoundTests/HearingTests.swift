import Foundation
import HeliumSong
@testable import HeliumSound
import Testing

/// Helium listens to the songs itself: to turn them down as far as they need, and to tell agents what they did.
@MainActor
struct HearingTests {
    private let rate = 48_000.0
    private let hearing = Hearing(rate: 48_000, sources: .init { _ in nil } file: { _ in nil } tones: { _ in nil })

    private func tone(_ hertz: Double, _ level: Double, seconds: Double = 4) -> [Float] {
        (0..<Int(seconds * rate)).map { Float(pow(10, level / 20) * sin(2 * .pi * hertz * Double($0) / rate)) }
    }

    private func listen(_ left: [Float], _ right: [Float]? = nil) -> Impression { Impression(left: left, right: right ?? left, rate: rate) }

    /// The numbers that ITU-R BS.1770 and its test signals ask for.
    @Test func loudnessIsWhatBroadcastersMeasure() {
        #expect(abs(listen(tone(997, -20)).loudness + 20) < 0.1)
        #expect(abs(listen(tone(997, -20), tone(997, -120)).loudness + 23) < 0.1)
        // Silence between two sounds doesn't count.
        #expect(abs(listen(tone(997, -20) + [Float](repeating: 0, count: 300_000) + tone(997, -20)).loudness + 20) < 0.3)
        #expect(listen(tone(997, -120)).loudness <= -100 && listen([]).loudness <= -100)
    }

    @Test func soundsAreCompared() {
        let low = listen(tone(200, -20)), high = listen(tone(3000, -20)), both = listen(zip(tone(200, -20), tone(3000, -20)).map(+))
        #expect(low.difference(from: low) == 0 && low.difference(from: high) > 8 && high.brightness > low.brightness + 15)
        #expect(low.width == 0 && listen(tone(200, -20), tone(3000, -20)).width > 0.4)
        // Both are there in the mix. A quiet one under a loud one of the same height isn't.
        #expect(low.presence(in: both)! > -1 && high.presence(in: both)! > -1)
        #expect(listen(tone(3000, -44)).presence(in: both)! < -20 && listen([Float](repeating: 0, count: 48_000)).presence(in: both) == nil)
    }

    /// Before, it was up to the limiter, and that presses down what stands out.
    @Test func aFullSongIsTurnedDownAndAQuietOneIsnt() async {
        let full = DiscoSession.session.form
        var quiet = full, louder = full
        for lane in full.sections[0].loop.tracks.keys {
            let level = full.sections[0].loop.tracks[lane]!.mix.level
            quiet.apply(.level(lane, level - 20))
            louder.apply(.level(lane, level + 3))
        }
        let trim = await hearing.trim(for: full)
        #expect((-9 ... -2).contains(trim))
        #expect(await hearing.trim(for: quiet) == 0)
        #expect(abs(await hearing.trim(for: louder) - trim + 3) < 0.3)
        let heard = SoundFile.render(Arrangement(full), beats: 16, trim: trim), plain = SoundFile.render(Arrangement(full), beats: 16)
        #expect(abs(listen(heard.left, heard.right).loudness - Hearing.loudness) < 1)
        #expect(listen(heard.left, heard.right).punch > listen(plain.left, plain.right).punch + 1.5)
    }

    /// In a big song it only plays what has changed, and adds that to what it knows. That has to come out as if it had played all of it.
    @Test func whatHasChangedIsEnoughToPlay() async {
        var song = DiscoSession.session.form.sections[0].loop
        let free = Lane.allCases.filter { song.tracks[$0] == nil }
        for (lane, instrument) in zip(free, [Instrument.warmPad, .bell, .eightOhEightKit, .shaker]) {
            let notes = instrument.isKit ? [Note(.kick, beat: 0.5, length: 0.5), Note(.clap, beat: 4, length: 0.5)] : [0, 4, 8, 12].map { Note(beat: $0, length: 3, pitch: 62) }
            song.tracks[lane] = Track(name: "\(instrument)", instrument: instrument, notes: notes)
        }
        let (pad, bell, kit, shaker) = (free[0], free[1], free[2], free[3])
        _ = await hearing.listen(to: song)
        let changes: [(String, (inout Song) -> Void)] = [
            ("quieter", { $0.tracks[.bass]!.mix.level -= 6 }), ("in a large room, with an echo", { ($0.tracks[pad]!.effects[.reverb], $0.tracks[pad]!.effects[.echo]) = (0.9, 0.6) }),
            ("pushed aside", { $0.tracks[pad]!.effects[.pump] = 1 }), ("two at once", { ($0.tracks[bell]!.mix.pan, $0.tracks[shaker]!.effects[.lowpass]) = (-0.8, 0.5) }),
            ("driven drums", { $0.tracks[.drums]!.effects[.drive] = 0.5 }), ("gone", { $0.tracks[shaker] = nil }), ("without its kick", { $0.tracks[kit]!.mix.isMuted = true }), ("faster", { $0.tempo = 140 }),
        ]
        for (name, change) in changes {
            change(&song)
            let quick = await hearing.listen(to: song), whole = await Hearing(rate: rate, sources: .init { _ in nil } file: { _ in nil } tones: { _ in nil }).listen(to: song)
            #expect(quick.difference(from: whole) < 0.01 && abs(quick.loudness - whole.loudness) < 0.01 && abs(quick.punch - whole.punch) < 0.01 && abs(quick.width - whole.width) < 0.001, "\(name)")
        }
    }

    /// Or a quiet verse would be as loud as the chorus.
    @Test func sectionsKeepTheirDistance() async {
        var form = DiscoSession.session.form
        let alone = await hearing.trim(for: form), verse = form.sections[0]
        form.apply(.addSection(verse.id + 1, name: "Chorus", like: verse.id))
        for lane in verse.loop.tracks.keys where lane != .bass { form.apply(.rest(lane, true).within(verse.id)) }
        #expect(await hearing.trim(for: form) == alone)
    }

    /// The chorus has all that the other sections have. Without that, each change in a long song would make Helium play all of it.
    @Test func onlyWhatCouldBeLoudestIsHeard() async throws {
        var form = DiscoSession.session.form
        for change in form.arranged(from: 100) { form.apply(change) }
        #expect(form.sections.count > 5 && Hearing.candidates(in: form).map(\.tracks.count) == [7])
        let chorus = try #require(form.sections.first { $0.name == "Chorus" }), verse = try #require(form.sections.first { $0.name == "Verse" })
        #expect(await hearing.trim(for: form) == min(Hearing.loudness - hearing.listen(to: chorus.loop).loudness, 0))
        // A verse with something of its own has to be heard as well.
        form.apply(.lay(.bass, [Block(start: 0, length: verse.loop.length, notes: [Note(beat: 0, length: 16, pitch: 33)], period: 16)]).within(verse.id))
        #expect(Hearing.candidates(in: form).count == 2)
    }

    /// While it plays, the volume glides. Before the first beat it is there at once.
    @Test func theVolumeNeverJumps() {
        var song = Song()
        song.tracks[.bass] = Track(name: "Bass", instrument: .analogBass, notes: [Note(beat: 0, length: 16, pitch: 45)])
        song.tracks[.bass]!.mix.level = -12
        func sound(_ first: Double, then second: Double? = nil) -> [Float] {
            let synth = Synth(sampleRate: rate)
            synth.setArrangement(Arrangement(always: song))
            var sound = SoundFile.render(synth, beats: 2, tempo: song.tempo, trim: first).left
            if let second { synth.setTrim(second) }
            for _ in 0..<150 {
                var left = [Float](repeating: 0, count: 512), right = left
                left.withUnsafeMutableBufferPointer { l in right.withUnsafeMutableBufferPointer { r in synth.render(left: l.baseAddress!, right: r.baseAddress!, frames: 512, hostTime: 0) } }
                sound += left
            }
            return sound
        }
        /// How far one is turned down against the other, moment by moment, wherever there is enough to tell.
        func way(_ a: [Float], _ b: [Float]) -> [Double] { zip(a, b).filter { abs($1) > 0.02 }.map { 20 * log10(Double($0 / $1)) } }
        let plain = sound(0), glide = way(sound(0, then: -12), plain), start = way(sound(-12), plain)
        #expect(start.allSatisfy { abs($0 + 12) < 0.1 })
        #expect(abs(glide.first!) < 0.01 && abs(glide.last! + 12) < 0.3)
        #expect(zip(glide, glide.dropFirst()).allSatisfy { abs($1 - $0) < 0.2 })
    }
}
