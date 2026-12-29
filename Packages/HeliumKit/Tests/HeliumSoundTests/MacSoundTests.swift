#if canImport(AVFAudio)
import AVFAudio
import Foundation
import HeliumSong
@testable import HeliumSound
import Testing

/// Every Mac has one instrument plug-in with a whole band in it.
@MainActor struct PlugInPlayerTests {
    private let shelf = Shelf(folder: FileManager.default.temporaryDirectory.appending(path: "Helium-\(UUID().uuidString)"))
    private let band = Rack(rate: 48_000).instruments.first { $0.name == "DLSMusicDevice" }

    @Test func aPlugInIsPlayedNoteByNote() async throws {
        let band = try #require(band), begin = ContinuousClock.now
        let (file, parts) = try await PlugInPlayer.play(band, program: 48, shelf: shelf)
        print("PlugInPlayer took \(ContinuousClock.now - begin) for \(parts.count) notes, \(file.seconds) seconds")
        #expect(parts.count > 12 && parts.allSatisfy { $0.loop == .somewhere } && file.name == "DLSMusicDevice program 48", "\(parts.count)")
        for part in parts where part.note.map({ (48...72).contains($0) }) == true {
            let heard = try #require(Cutter.snippet(of: file, from: part.from, to: part.to, shelf: shelf).note, "\(part)")
            let off = (heard - part.note!).truncatingRemainder(dividingBy: 12)
            #expect(min(abs(off), 12 - abs(off)) < 0.4, "\(heard) for \(part.note!)")
        }
        // A piano dies away by itself, and a drum is one hit.
        let piano = try await PlugInPlayer.play(band, program: 0, shelf: shelf).parts
        #expect(piano.count > 12 && piano.last?.loop == nil)
        let hit = try await PlugInPlayer.play(band, program: 115, key: 60, shelf: shelf).parts
        #expect(hit.count == 1 && hit[0].note == nil && hit[0].loop == nil)
    }

    @Test func aWrongPresetIsRefused() async throws {
        let band = try #require(band)
        await #expect(throws: AudioFile.Problem.self) { try await PlugInPlayer.play(band, preset: "Nothing like this", shelf: shelf) }
    }
}

struct TakeFileTests {
    private let rate = TakeFile.rate

    @Test func aRecordingComesBackAsItWas() throws {
        let samples = (0..<96_000).map { Float(sin(Double($0) * 0.031) * 0.2 * sin(Double($0) * 0.0004)) }
        let packed = try TakeFile.pack(samples), back = try TakeFile.unpack(packed)
        #expect(back.count == samples.count && packed.count < samples.count * 2)
        let scale = try #require(back.max()) / samples.max()!
        #expect(zip(samples, back).allSatisfy { abs($0 * scale - $1) < 0.0001 })
    }

    @Test(arguments: [44_100.0, 96_000]) func itFitsEveryOutput(other: Double) throws {
        let tone = { (rate: Double) in (0..<Int(rate)).map { Float(sin(2 * .pi * 440 * Double($0) / rate) * 0.5) } }
        let converted = try TakeFile.convert(tone(rate), from: rate, to: other), wanted = tone(other)
        #expect(converted.count == wanted.count)
        #expect(zip(converted, wanted).dropFirst(2000).dropLast(2000).allSatisfy { abs($0 - $1) < 0.01 })
    }

    @Test func leavingOutTheMusicKeepsTheTime() throws {
        // A voice is more than a test can make up, so this is only about the length and the silence.
        let samples = [Float](repeating: 0, count: Int(rate)) + (0..<Int(rate)).map { Float(sin(2 * .pi * 220 * Double($0) / rate) * 0.2) }
        let clean = try TakeFile.withoutMusic(samples, rate: rate)
        #expect(clean.count == samples.count && clean.allSatisfy(\.isFinite))
    }
}

/// An agent asks what a track is like as soon as it is in the song.
@MainActor
struct FirstListeningTests {
    private func song(_ track: Track) -> Song {
        var song = Song()
        song.tracks[.vocals] = track
        return song
    }

    @Test func aNewVoiceIsHeardAtOnce() async throws {
        let engine = SoundEngine(), rate = TakeFile.rate, tone = (0..<Int(9 * rate)).map { Float(sin(2 * .pi * 220 * Double($0) / rate) * 0.3) }
        engine.keep([Take(id: "new", tempo: Song.defaultTempo, lead: 0.25, line: Hum(), sound: try TakeFile.pack(tone))], [])
        // All of them ask at the same time, and none may be told that it is silent.
        async let natural = engine.listen(to: song(Track(name: "Voice", Vocal(take: "new")))), robot = engine.listen(to: song(Track(name: "Voice", Vocal(take: "new", voice: .robot))))
        #expect(await natural.loudness > -40)
        #expect(await robot.loudness > -40)
        // There is nothing to wait for if the recording is gone.
        #expect(await engine.listen(to: song(Track(name: "Voice", Vocal(take: "gone")))).loudness <= -100)
    }

    @Test(arguments: Instrument.allCases.filter(\.isRecorded)) func aRecordedInstrumentIsHeardAtOnce(instrument: Instrument) async {
        let notes = instrument.isKit ? [Note(.snare, beat: 1, length: 0.5)] : [Note(beat: 0, length: 4, pitch: 60)]
        #expect(await SoundEngine().listen(to: song(Track(name: "New", instrument: instrument, notes: notes))).loudness > -50)
    }
}

@MainActor @Suite(.serialized)
struct RackTests {
    private let rate = 48_000.0

    private func rack(with name: String) throws -> (rack: Rack, plugIn: PlugIn) {
        let rack = Rack(rate: rate)
        return (rack, PlugIn(try #require(rack.installed.first { $0.maker == "Apple" && $0.name == name }, "\(rack.installed.map(\.name))")))
    }

    /// Away from the main thread, as the app does it.
    private func play(_ track: Track, through rack: Rack) async -> [Float] {
        var song = Song()
        song.tracks[.drums] = track
        let synth = Synth(sampleRate: rate)
        let insert = rack.insert(for: track)
        synth.setArrangement(Arrangement(always: song), insert: { _ in insert })
        synth.play()
        return await Task.detached {
            var left = [Float](repeating: 0, count: 480), right = left, all: [Float] = []
            for _ in 0..<200 {
                synth.render(left: &left, right: &right, frames: 480, hostTime: 1)
                all += left
            }
            // The song waits until the first notes have come out of the plug-ins.
            return Array(all.dropFirst(insert?.delay ?? 0))
        }.value
    }

    private var drums: Track { DiscoSession.session.song.tracks[.drums]! }

    @Test func aFlatEqualizerChangesNothing() async throws {
        let (rack, plugIn) = try rack(with: "NBandEQ")
        var track = drums
        let dry = await play(track, through: rack)
        track.plugIns = [plugIn]
        _ = try await rack.open(plugIn)
        // How the sound fades in at the very start is not the plug-in's doing.
        let wet = await play(track, through: rack), off = zip(dry, wet).dropFirst(4800).map { abs($0 - $1) }.max() ?? 1
        // The same sound at the same time, though it went to another process and back.
        #expect(off < 0.01, "\(off)")
    }

    @Test func aFilterTakesTheHighsAway() async throws {
        let (rack, plugIn) = try rack(with: "Lowpass")
        var track = drums
        let dry = await play(track, through: rack), unit = try await rack.open(plugIn)
        let knob = try #require(unit.knobs.first { $0.range.upperBound > 10_000 }, "\(unit.knobs)")
        unit.turn(knob, to: 200)
        var changed = plugIn
        changed.settings = unit.changes()
        #expect(changed.settings != nil)
        #expect(unit.changes() == nil, "Nobody has touched it since")
        track.plugIns = [changed]
        func edge(_ sound: [Float]) -> Double { sqrt(zip(sound, sound.dropFirst()).reduce(0) { $0 + pow(Double($1.0 - $1.1), 2) } / Double(sound.count)) }
        let wet = await play(track, through: rack)
        #expect(edge(wet) < edge(dry) * 0.4)

        // It is the same again after the song was closed and opened.
        let later = Rack(rate: rate), again = try await later.open(changed)
        #expect(abs(try #require(again.knobs.first { $0.name == knob.name }).value - 200) < 1)
        changed.isOn = false
        track.plugIns = [changed]
        let off = await play(track, through: later)
        #expect(zip(off, dry).allSatisfy { abs($0 - $1) < 0.001 })
    }

    @Test func aPlugInThatIsGoneIsLeftOut() async {
        let rack = Rack(rate: rate), gone = PlugIn(PlugIn.Model(kind: PlugIn.Kind(type: 0x6175_6678, code: 1, maker: 1), name: "Gone", maker: "Nobody"))
        await #expect(throws: (any Error).self) { try await rack.open(gone) }
        var track = drums
        track.plugIns = [gone]
        #expect(rack.insert(for: track) == nil)
    }
}
#endif
