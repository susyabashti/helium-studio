#if canImport(AVFAudio)
import AVFAudio
import Foundation
@testable import HeliumSong
@testable import HeliumSound
import Testing

/// Sound files that are made up here, so everybody knows what is in them.
@MainActor @Suite(.serialized)
final class AudioFileTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "Helium-\(UUID().uuidString)")
    private var shelf: Shelf { Shelf(folder: folder.appending(path: "Audio")) }

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    // MARK: - Helpers

    /// A short knock on every beat. The first one of a bar is louder.
    private func knocks(tempo: Double, beats: Int, lead: Double = 0, rate: Double = 44_100) -> [Float] {
        var samples = [Float](repeating: 0, count: Int((lead + Double(beats) * 60 / tempo) * rate))
        for beat in 0..<beats {
            let start = Int(((lead + Double(beat) * 60 / tempo) * rate).rounded())
            for index in 0..<Int(rate / 20) where start + index < samples.count {
                let second = Double(index) / rate
                samples[start + index] = Float(sin(2 * .pi * 800 * second) * exp(-second * 90) * (beat % 4 == 0 ? 0.8 : 0.4))
            }
        }
        return samples
    }

    private func write(_ samples: [Float], _ name: String, rate: Double = 44_100, _ settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16]) throws -> URL {
        let file = folder.appending(path: name), format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
        buffer.frameLength = buffer.frameCapacity
        samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        try AVAudioFile(forWriting: file, settings: settings.merging([AVSampleRateKey: rate, AVNumberOfChannelsKey: 1]) { $1 }).write(from: buffer)
        return file
    }

    private func read(_ file: URL) throws -> [Float] { try AudioFile.read(file, from: 0, to: AudioFile.longest / 10, rate: 48_000)[0] }

    /// How many seconds each knock is late, by the middle of its sound and compared to one that was never touched.
    private func delays(in samples: [Float], tempo: Double, beats: Int, from start: Double = 0, rate: Double = 48_000) -> [Double] {
        func middle(_ samples: some Collection<Float>) -> Double {
            var sum = 0.0, all = 1e-12
            for (index, sample) in samples.enumerated() { (sum, all) = (sum + Double(sample * sample) * Double(index), all + Double(sample * sample)) }
            return sum / all / rate
        }
        let before = 0.05, one = knocks(tempo: 60, beats: 1, rate: rate), still = middle(one.prefix(Int(0.1 * rate)))
        return (0..<beats).map { beat in
            let from = Int((start + Double(beat) * 60 / tempo - before) * rate), to = min(from + Int((before + 0.1) * rate), samples.count)
            return middle([Float](repeating: 0, count: max(-from, 0)) + samples[max(from, 0)..<to]) - before - still
        }
    }

    // MARK: - What is in them

    @Test func theSameFileIsTheSameUnderAnyName() async throws {
        let sound = knocks(tempo: 100, beats: 8), one = try write(sound, "Loop 100 BPM Am.wav"), other = folder.appending(path: "copy.xyz")
        try FileManager.default.copyItem(at: one, to: other)
        let a = try await AudioFile.learn(one, shelf: shelf), b = try await AudioFile.learn(other, name: "Mine", source: "https://example.com/copy", shelf: shelf)
        #expect(a.id == b.id && a.kind == "wav" && b.kind == "wav" && shelf.has(a))
        #expect((a.name, a.tempo, a.key, a.source) == ("Loop 100 BPM Am", 100, "A minor", "Loop 100 BPM Am.wav"))
        #expect((b.name, b.source) == ("Mine", "https://example.com/copy"))
        #expect(abs(a.seconds - 4.8) < 0.001 && a.loudness.count == 192 && a.gain.isFinite)
        #expect(try FileManager.default.contentsOfDirectory(atPath: shelf.folder.path).count == 1)
    }

    @Test func anAgentHearsTheWholeFile() async throws {
        let file = try await AudioFile.learn(write(knocks(tempo: 100, beats: 8), "Loop.wav"), shelf: shelf), recording = try await AudioFile.recording(of: file, shelf: shelf)
        #expect(recording.rate == 24_000 && abs(recording.seconds - 4.8) < 0.001)
        // Every knock is where it was, and as loud.
        for beat in 0..<8 {
            let start = Int(Double(beat) * 0.6 * 24_000), loudest = recording.samples[start..<(start + 1200)].map { abs(Int($0)) }.max() ?? 0
            #expect(abs(Double(loudest) / 32_767 - (beat % 4 == 0 ? 0.8 : 0.4) * 0.97) < 0.05, "Beat \(beat): \(loudest)")
        }
    }

    @Test func filesThatAreNoUseAreNotKept() async throws {
        let text = folder.appending(path: "Song.wav"), quiet = try write([Float](repeating: 0, count: 44_100), "Quiet.wav")
        try Data("Not a song at all, only its name".utf8).write(to: text)
        for file in [text, quiet, folder, folder.appending(path: "Nobody.wav")] {
            await #expect(throws: AudioFile.Problem.self) { try await AudioFile.learn(file, shelf: shelf) }
        }
        #expect((try? FileManager.default.contentsOfDirectory(atPath: shelf.folder.path))?.isEmpty ?? true)
    }

    /// Everything macOS can read begins at the same moment, also the kinds that have some silence in front.
    @Test(arguments: [("aiff", kAudioFormatLinearPCM), ("flac", kAudioFormatFLAC), ("m4a", kAudioFormatMPEG4AAC), ("m4a", kAudioFormatAppleLossless), ("caf", kAudioFormatOpus)])
    func everyKindStartsOnTime(kind: String, format: AudioFormatID) async throws {
        let isOpus = format == kAudioFormatOpus, rate = isOpus ? 48_000.0 : 44_100, sound = knocks(tempo: 120, beats: 8, rate: rate)
        let settings: [String: Any] = format == kAudioFormatLinearPCM ? [AVFormatIDKey: format, AVLinearPCMBitDepthKey: 24, AVLinearPCMIsBigEndianKey: true] : [AVFormatIDKey: format]
        let file = try await AudioFile.learn(write(sound, "Knocks.\(kind)", rate: rate, settings), shelf: shelf)
        let late = delays(in: try read(#require(shelf.place(of: file))), tempo: 120, beats: 8)
        #expect(late.allSatisfy { abs($0) < 0.002 }, "\(late)")
        #expect(file.kind == kind && abs(file.seconds - 4) < 0.1)
    }

    /// The same knocks, made with other programs. An MP3 with one channel begins a little late on a Mac, whatever it says about
    /// itself, and it is longer. Both are too little to hear, but it has to stay a loop.
    @Test(arguments: [("Knocks", "mp3", 0.013), ("Knocks without a header", "mp3", 0.013), ("Knocks", "ogg", -0.003), ("Knocks", "opus", 0), ("Knocks in a film", "webm", 0)])
    func filesFromElsewhereStartOnTimeToo(name: String, kind: String, silence: Double) async throws {
        let original = try #require(Bundle.module.url(forResource: name, withExtension: kind, subdirectory: "Files"))
        let file = try await AudioFile.learn(original, shelf: shelf), late = delays(in: try read(#require(shelf.place(of: file))), tempo: 120, beats: 8)
        // What starts early has lost the beginning of its first knock.
        #expect(late.dropFirst(silence < 0 ? 1 : 0).allSatisfy { abs($0 - silence) < 0.002 }, "\(late)")
        // From only eight knocks, macOS 27.0 hears 120.5 in one of them. Whatever it hears, the loop is as long as eight beats.
        let clip = Clip(file, at: 120), tempo = try #require(clip.tempo)
        #expect(clip.every == 8 && abs(clip.length(at: 120) - 8) < 0.02 && abs(tempo - 120) < 0.6, "\(clip)")
    }

    /// Only since macOS 27 can a Mac hear how fast music is and what key it is in.
    @Test func itHearsTheTempoTheBarsAndTheKey() async throws {
        guard #available(macOS 27, *) else { return }
        let silence = [Float](repeating: 0, count: 72_000), sound = SoundFile.render(Arrangement(always: DiscoSession.session.song), beats: 2 * Song.beats)
        let place = folder.appending(path: "Demo.wav")
        try SoundFile.write((silence + sound.left, silence + sound.right), to: place)
        let file = try await AudioFile.learn(place, shelf: shelf)
        #if canImport(MusicUnderstanding)
        // Its chords have only white keys, and so do these three.
        #expect(file.tempo == 122 && ["C major", "A minor", "D minor"].contains(file.key), "\(String(describing: file.tempo)), \(String(describing: file.key))")
        let bar = try #require(file.bar), length = 240 / 122.0
        #expect(abs(remainder(bar - 1.5, length)) < 0.03, "\(bar)")
        #endif
        #expect(abs(try #require(file.sounding.first).lowerBound - 1.5) < 0.05)
    }

    // MARK: - How they sound

    /// Played faster, slower, higher or lower, everything in a file is where it belongs.
    @Test(arguments: [(122.0, 0.0), (92, 0), (145, 0), (120, 4), (108, -5)])
    func aStretchedFileStaysInTime(tempo: Double, shift: Double) throws {
        let sound = knocks(tempo: 120, beats: 32, rate: 48_000), place = try write(sound, "Knocks.wav", rate: 48_000)
        let file = Audio(id: "a", name: "Knocks", kind: "wav", seconds: 16, tempo: 120), clip = Clip(audio: "a", from: 2, to: 14, tempo: 120, shift: shift)
        let made = try AudioFile.sound(of: Cut(clip, tempo: tempo), in: file, at: place, rate: 48_000)
        #expect(abs(Double(made.length) / 48_000 - 24 * 60 / tempo) < 0.001)
        var song = Song()
        song.tempo = tempo
        song.tracks[.vocals] = Track(name: "Knocks", clip)
        let synth = Synth(sampleRate: 48_000)
        synth.setArrangement(Arrangement(always: song), file: { _ in made })
        synth.play()
        var left = [Float](repeating: 0, count: Int(24 * 60 / tempo * 48_000)), right = left
        synth.render(left: &left, right: &right, frames: left.count, hostTime: 0)
        let late = delays(in: left, tempo: tempo, beats: 24).dropFirst()
        #expect(late.allSatisfy { abs($0) < 0.008 }, "\(late.map { ($0 * 1000).rounded() }) ms")
    }

    // MARK: - Into a file, and out of it

    /// A verse, and a chorus in which a file starts that runs on into the next verse.
    private func song(with file: Audio) -> SongForm {
        var session = DiscoSession.session
        session.keep(file)
        session.add(did: "Sections", [.renameSection(1, "Verse"), .addSection(2, name: "Chorus", like: 1), .order([.init(1), .init(2), .init(1)])])
        session.add(did: "A file", [.within(2, .add(.vocals, Track(name: "Knocks", Clip(audio: file.id, to: file.seconds, tempo: 100, runsOn: true))))])
        return session.form
    }

    @Test(arguments: SoundKind.allCases) func aSongIsExportedAsItIsPlayed(kind: SoundKind) async throws {
        let file = try await AudioFile.learn(write(knocks(tempo: 100, beats: 24), "Knocks 100 BPM.wav"), shelf: shelf), form = song(with: file)
        let place = folder.appending(path: "Song.\(kind.rawValue)")
        var last = 0.0
        try await Mixdown.write(form, without: Set(Lane.band), takes: [], audio: [file], as: kind, to: place, shelf: shelf) { way in
            #expect(way >= last)
            last = way
        }
        let sound = try read(place), second = 48_000 * 60 / form.tempo, length = form.beats * 60 / form.tempo
        #expect(last == 1)
        let seconds = try AVAudioFile(forReading: place).length
        #expect(Double(seconds) / 48_000 > length && Double(seconds) / 48_000 < length + 10)
        // Nothing before the chorus, and then every beat of the file on a beat of the song.
        #expect(sound.prefix(Int(16 * second - 2400)).allSatisfy { abs($0) < 0.003 })
        let late = delays(in: sound, tempo: form.tempo, beats: 24, from: 16 * 60 / form.tempo)
        #expect(late.allSatisfy { abs($0) < 0.008 }, "\(late.map { ($0 * 1000).rounded() }) ms")
        #expect(sound[Int(40.5 * second)..<Int(48 * second)].allSatisfy { abs($0) < 0.02 })
    }

    /// The end of a loop is the beginning of the next round, with everything that is still to be heard by then.
    @Test func aLoopIsExportedWithoutAGap() async throws {
        let form = DiscoSession.session.form, place = folder.appending(path: "Loop.wav"), length = 16 * 60 / form.tempo * 48_000
        try await Mixdown.write(form, takes: [], audio: [], to: place, shelf: shelf)
        let sound = try read(place), samples = try AVAudioFile(forReading: place).length, twice = SoundFile.render(Arrangement(always: form.sections[0].loop), beats: 32).left
        #expect(abs(Double(samples) - length) <= 1)
        func loudness(_ sound: some Collection<Float>) -> Float { (sound.reduce(0) { $0 + $1 * $1 } / Float(sound.count)).squareRoot() }
        // Before the first kick is heard, the echoes of the last round are.
        let start = loudness(sound.prefix(2400)), first = loudness(twice.prefix(2400)), second = loudness(twice[Int(length)..<Int(length) + 2400])
        #expect(abs(start - second) < 0.25 * second && start > 1.02 * first, "\(start), \(first), \(second)")
    }

    @Test func aSongTakesItsFilesAlong() async throws {
        let file = try await AudioFile.learn(write(knocks(tempo: 100, beats: 8), "Knocks 100 BPM.wav"), shelf: shelf)
        var session = DiscoSession.session
        session.keep(file)
        session.add(did: "A file", [.add(.vocals, Track(name: "Knocks", Clip(file, at: session.tempo)))])
        let packed = shelf.packed(session), other = Shelf(folder: folder.appending(path: "Elsewhere"))
        #expect(packed.audio.first?.file?.isEmpty == false && !other.has(file))
        let opened = AudioFile.unpack(packed, shelf: other)
        #expect(other.has(file) && opened.audio == session.audio && opened.audio.allSatisfy { $0.file == nil })
        #expect(try Data(contentsOf: #require(other.place(of: file))) == Data(contentsOf: #require(shelf.place(of: file))))
        // Something else under the name of a file stays out.
        var wrong = packed
        var fake = packed.audio[0]
        fake.id = String(repeating: "0", count: 64)
        wrong.keep(fake)
        _ = AudioFile.unpack(wrong, shelf: other)
        #expect(!other.has(fake))
    }

    @Test func aZipFileIsAPack() async throws {
        let inside = folder.appending(path: "Dusty Drums/Kicks"), zip = folder.appending(path: "Dusty_Drums.zip")
        try FileManager.default.createDirectory(at: inside, withIntermediateDirectories: true)
        _ = try write(Array(knocks(tempo: 100, beats: 1)), "Dusty Drums/Kicks/Deep 1.wav")
        let ring = (0..<44_100).map { index -> Float in
            let second = Double(index) / 44_100
            return Float(0.6 * sin(2 * Double.pi * 220 * second) * exp(-2 * second))
        }
        _ = try write(ring, "Dusty Drums/Glass A3.wav")
        try Data("Free for everybody".utf8).write(to: folder.appending(path: "Dusty Drums/License.txt"))
        let ditto = try Process.run(URL(filePath: "/usr/bin/ditto"), arguments: ["-c", "-k", "--keepParent", folder.appending(path: "Dusty Drums").path, zip.path])
        ditto.waitUntilExit()
        let (pack, left) = try await PackFolder.open(zip, shelf: shelf)
        #expect(pack.name == "Dusty Drums" && pack.sounds.map(\.name) == ["Glass A3", "Deep 1"] && left == 0, "\(pack.sounds.map(\.name)), \(left)")
        let glass = try #require(pack.sounds.first)
        #expect(glass.kind == .notes && glass.home == 57 && glass.hits[0].design.snippets[0].note.map { abs($0 - 57) < 0.1 } == true && pack.sounds.last?.kind == .hit)

        // A pack from another Mac brings its files along.
        let file = folder.appending(path: "Dusty.\(Soundbook.kind)"), other = Shelf(folder: folder.appending(path: "Elsewhere"))
        try Soundbook().write(shelf.packed(pack), to: file)
        let opened = try await PackFolder.open(file, shelf: other).pack
        #expect(opened.id == pack.id && opened.sounds.map(\.files) == pack.sounds.map(\.files) && opened.sounds.allSatisfy { $0.files.allSatisfy(other.has) })

        let text = folder.appending(path: "Text.zip")
        try Data("PK no zip file at all".utf8).write(to: text)
        await #expect(throws: AudioFile.Problem.self) { try await PackFolder.open(text, shelf: other) }
    }
}
#endif
