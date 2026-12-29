import Foundation
import HeliumDSP
import HeliumSong
@testable import HeliumSound
import Testing

/// Sounds that were made from nothing.
struct OwnSoundTests {
    private let horn = Design([
        .init(.wave(.saw), [.players: 6, .detune: 12, .loose: 0.6, .shape: [(0, 0), (0.08, 1)], .cutoff: [(0, 300), (0.3, 1800)], .pitch: [(0, -0.3), (0.08, 0)]], filter: .low),
        .init(.wave(.saw), [.octave: -1, .players: 3, .level: -8, .cutoff: 700], filter: .steep),
    ], finish: [.space: 0.3, .spaceTime: 2])
    private let boom = Design([.init(.wave(.sine), [.hertz: 50, .pitch: [(0, 12), (0.1, 0)], .shape: [(0, 0), (0.002, 1), (0.9, 0)]])])

    private func render(_ sound: OwnSound, _ notes: [Note], beats: Double = 8) async -> (left: [Float], right: [Float]) {
        let batch = Batch(sound, notes: notes), bank = batch.key.bank(of: await Bakery().bake(batch, without: []))
        var song = Song(), track = Track(name: "Own", sound, notes: notes)
        track.effects = [.pump: 0]
        song.tempo = 120
        song.tracks[.lead] = track
        let synth = Synth(sampleRate: 48_000)
        synth.setBare()
        synth.setArrangement(Arrangement(always: song), tones: { _ in bank })
        return SoundFile.render(synth, beats: beats, tempo: 120)
    }

    private func loudness(_ sound: some Collection<Float>) -> Double { 10 * log10(sound.reduce(0) { $0 + Double($1 * $1) } / Double(max(sound.count, 1)) + 1e-12) }

    private func strength(_ sound: [Double], at pitch: Double) -> Double {
        let turn = 2 * cos(2 * .pi * 440 * pow(2, (pitch - 69) / 12) / 48_000)
        var (one, two) = (0.0, 0.0)
        for sample in sound { (one, two) = (sample + turn * one - two, one) }
        return (one * one + two * two - turn * one * two).squareRoot()
    }

    /// How far a note is from where it should be, in semitones.
    private func off(_ sound: ArraySlice<Float>, from pitch: Double) -> Double {
        let count = Double(sound.count), windowed = sound.enumerated().map { Double($1) * (0.5 - 0.5 * cos(2 * .pi * Double($0) / count)) }
        return stride(from: -0.6, through: 0.6, by: 0.02).max { a, b in
            func all(_ off: Double) -> Double { (1...4).reduce(0) { $0 + strength(windowed, at: pitch + off + 12 * log2(Double($1))) } }
            return all(a) < all(b)
        }!
    }

    @Test(arguments: ["sine", "triangle", "square", "saw", "pulse", "string", "trumpet"]) func everySourceIsInTune(name: String) async {
        let source = Design.Source.all.first { $0.name == name }!, sound = OwnSound(name: name, Design([.init(source, [.ring: 4])]))
        for pitch in [40, 60, 61, 62, 74] {
            let left = await render(sound, [Note(beat: 0, length: 3, pitch: pitch)], beats: 4).left
            #expect(abs(off(left[12_000..<60_000], from: Double(pitch))) <= (name == "trumpet" ? 0.15 : 0.08), "\(pitch)")
        }
    }

    @Test func manyPlayersAreInTuneToo() async {
        let left = await render(OwnSound(name: "Horn", horn), [Note(beat: 0, length: 4, pitch: 52)], beats: 4).left
        #expect(abs(off(left[24_000..<90_000], from: 52)) <= 0.12)
    }

    @Test func aHeldNoteStaysAndThenDiesAway() async {
        let left = await render(OwnSound(name: "Horn", horn), [Note(beat: 0, length: 12, pitch: 57)], beats: 16).left
        let early = loudness(left[48_000..<72_000]), late = loudness(left[230_000..<280_000])
        #expect(abs(early - late) < 4 && loudness(left[360_000..<384_000]) < late - 25)
    }

    @Test func noLoopTicks() async {
        let tones = await Bakery().bake(Batch(OwnSound(name: "Horn", horn), notes: [40, 52, 64, 76].map { Note(beat: 0, length: 1, pitch: $0) }), without: [])
        #expect(tones.count == 4)
        for tone in tones.values {
            let start = tone.loop.lowerBound, end = tone.loop.upperBound
            #expect(end - start > 48_000)
            for side in [tone.left, tone.right] {
                var sharp = (0..<12_000).map { $0 < 7200 ? side[end - 7200 + $0] : side[start - 7200 + $0] }
                let whole = loudness(sharp[..<7200]), around = loudness(sharp[4800..<9600])
                #expect(abs(whole - around) < 3)
                for _ in 0..<3 { sharp = zip(sharp, sharp.dropFirst()).map { $1 - $0 } }
                let treble = (0..<240).map { loudness(sharp[($0 * 48)..<min($0 * 48 + 48, sharp.count)]) }
                #expect(treble[102..<154].max()! < max(treble[50..<102].max()!, treble[158..<240].max()!) + 4, "\(tone.pitch)")
            }
        }
    }

    @Test func comesOutTheSameEveryTime() async {
        let sound = OwnSound(name: "Horn", horn), notes = [Note(beat: 0, length: 1, pitch: 60)]
        let one = await render(sound, notes, beats: 2).left, two = await render(sound, notes, beats: 2).left
        #expect(one == two)
    }

    @Test func aHitGoesOnToItsEnd() async {
        let sound = OwnSound(name: "Boom", kind: .hit, home: 36, boom), left = await render(sound, [Note(beat: 0, length: 0.1, pitch: 36)], beats: 4).left
        #expect(loudness(left[14_400..<19_200]) > loudness(left[0..<4800]) - 25)
        // A sound that plays notes is let go of instead.
        let short = await render(OwnSound(name: "Boom", home: 36, boom), [Note(beat: 0, length: 0.1, pitch: 36)], beats: 4).left
        #expect(loudness(short[24_000..<28_800]) < loudness(left[24_000..<28_800]) - 10)
    }

    @Test func aKitPlaysItsHits() async {
        let tick = Design([.init(.wave(.noise), [.color: 0, .cutoff: 7000, .shape: [(0, 1), (0.05, 0)]], filter: .high)])
        let kit = OwnSound(name: "Kit", kind: .kit, [.init(name: "Boom", drum: .kick, boom), .init(name: "Tick", drum: .hat, tick)])
        let left = await render(kit, [Note(.kick, beat: 0, length: 0.3), Note(.hat, beat: 2, length: 0.1), Note(.crash, beat: 3, length: 0.1)], beats: 4).left
        func crossings(_ part: ArraySlice<Float>) -> Int { zip(part, part.dropFirst()).count { ($0 < 0) != ($1 < 0) } }
        #expect(crossings(left[4800..<9600]) < 40 && crossings(left[48_000..<50_000]) > 400)
        #expect(loudness(left[73_000..<80_000]) < -80)                       // nobody made a crash
    }

    @Test func isAboutAsLoudAsTheOthers() async {
        func loud(_ sound: OwnSound, _ pitch: Int) async -> Double {
            let (left, right) = await render(sound, [Note(beat: 0, length: 4, pitch: pitch)], beats: 5)
            return Double(helium_listen(left, right, Int32(left.count), 48_000, nil).loudness)
        }
        let horn = await loud(OwnSound(name: "Horn", horn), 60), sine = await loud(OwnSound(name: "Sine", Design([.init(.wave(.sine), [.level: -30])])), 60)
        #expect(abs(horn - sine) < 2.5 && (-28 ... -18).contains(horn), "\(horn) \(sine)")
    }

    /// A pack with all kinds of sounds in it, the way it lies on the disk.
    @Test func everyExampleIsHeard() async throws {
        let pack = try Soundbook().open(URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Files/Examples.heliumpack"))
        #expect(pack.sounds.count == 11 && Set(pack.sounds.map(\.kind)).count == 3)
        for sound in pack.sounds {
            let taste = await Tryout.taste(sound), loud = helium_listen(taste.left, taste.right, Int32(taste.left.count), Tryout.rate, nil)
            let highest = max(taste.left.map(abs).max() ?? 0, taste.right.map(abs).max() ?? 0)
            #expect(loud.loudness > -36 && highest < 1 && taste.portraits.count == sound.hits.count, "\(sound.name): \(loud.loudness) LUFS, up to \(highest)")
            for portrait in taste.portraits { #expect(portrait.isHeld == ["Wide brass", "Reed flute", "Wobble bass", "Aah choir"].contains(sound.name), "\(sound.name)") }
        }
    }

    @Test func dialsDoWhatTheySay() async {
        func portrait(_ dials: [Dial: Double], _ design: Design, _ kind: OwnSound.Kind = .notes) async -> Portrait {
            var sound = OwnSound(name: "Test", kind: kind, design)
            sound.dials = dials
            return await Tryout.taste(sound).portraits[0]
        }
        func bright(_ portrait: Portrait) -> Float { zip(portrait.shape, portrait.brightness).reduce(0) { $0 + $1.0 * $1.1 } / portrait.shape.reduce(0, +) }
        let usual = await portrait([:], horn)
        for (way, sign) in [(0.5, Float(1)), (-0.5, -1)] {
            #expect(await (bright(portrait([.brightness: way], horn)) - bright(usual)) * sign > 0.02)
            #expect(await (portrait([.size: way], horn).width - usual.width) * Double(sign) > 0.01)
        }
        #expect(await portrait([.start: -1], horn).attack > usual.attack + 0.1)
        let hit = await portrait([:], boom, .hit)
        #expect(await portrait([.length: 0.7], boom, .hit).seconds > hit.seconds * 1.5)
        #expect(await portrait([.length: -0.7], boom, .hit).seconds < hit.seconds * 0.7)
        #expect(usual.isHeld && !hit.isHeld && usual.shape.count == Portrait.moments && usual.shape.max()! > 0.99)
    }

    /// The engine holds on to the samples until the last note that plays them has died away, and no longer.
    @Test func theEngineLetsGoOfTonesInTime() {
        nonisolated final class Flag: Sendable { nonisolated(unsafe) var isGone = false }
        let samples = [Float](repeating: 0.1, count: 48_000), flag = Flag()
        samples.withUnsafeBufferPointer { samples in
            let synth = Synth(sampleRate: 48_000), tone = HeliumTone(left: samples.baseAddress, right: samples.baseAddress, frames: 48_000, pitch: 60, top: 127, loopStart: 4000, loopEnd: 48_000)
            func render(_ count: Int) { for _ in 0..<count { var left = [Float](repeating: 0, count: 480), right = left; synth.render(left: &left, right: &right, frames: 480, hostTime: 0) } }
            let engine = Mirror(reflecting: synth).descendant("engine") as! OpaquePointer
            let bank = helium_bank_create([tone], 1, Unmanaged.passUnretained(flag).toOpaque()) { Unmanaged<Flag>.fromOpaque($0!).takeUnretainedValue().isGone = true }
            var note = HeliumNote(beat: 0, length: 2, pitch: 60, velocity: 1, drum: 0), part = HeliumPart(), pace = HeliumPace(from: 0, beatsPerSecond: 2)
            part.patch = HeliumPatch(Track(name: "", OwnSound(name: "", Design([.init(.wave(.sine))]))))
            (part.level, part.to, part.bank, part.noteCount) = (1, .infinity, bank, 1)
            withUnsafePointer(to: &note) { part.notes = $0; helium_engine_set_song(engine, &part, 1, &pace, 1) }
            helium_bank_destroy(bank)
            synth.seek(to: 0)
            synth.play()
            render(10)
            helium_engine_set_song(engine, nil, 0, &pace, 1)                  // the note goes on without its song
            render(10)
            helium_engine_set_song(engine, nil, 0, &pace, 1)
            #expect(!flag.isGone)
            render(400)
            helium_engine_set_song(engine, nil, 0, &pace, 1)
            #expect(flag.isGone)
        }
    }
}
