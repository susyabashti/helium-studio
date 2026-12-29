import Foundation
@testable import HeliumSong
@testable import HeliumSound
import Testing

/// Sounds that are made of parts of sound files.
struct CuttingTests {
    private static let shelf: Shelf = {
        // Whoever plays a sound looks for its files where all of Helium's are.
        if ProcessInfo.processInfo.environment["HELIUM_HOME"] == nil { setenv("HELIUM_HOME", FileManager.default.temporaryDirectory.appending(path: "Helium-\(UUID().uuidString)").path, 1) }
        return Shelf()
    }()

    /// Puts something on the shelf that is computed second by second.
    private func file(_ digit: Character, seconds: Double, _ wave: (Double) -> Double) throws -> Audio {
        let rate = 44_100, samples = (0..<Int(seconds * Double(rate))).map { Int16(max(-1, min(wave(Double($0) / Double(rate)), 1)) * 32_000) }
        let file = Audio(id: String(repeating: digit, count: 64), name: "Test", kind: "wav", seconds: seconds)
        try Self.shelf.keep(Recording(samples: samples, rate: rate).file, as: file)
        return file
    }

    /// Something like a reed, with many harmonics and silence around it.
    private func reed(_ hertz: Double, from: Double, to: Double) -> (Double) -> Double {
        { time in
            guard time >= from, time < to else { return 0 }
            let fade = min((time - from) / 0.03, (to - time) / 0.2, 1)
            var sum = 0.0
            for number in 1...8 {
                let turn: Double = 2 * Double.pi * hertz * Double(number) * time
                sum += sin(turn + Double(number)) / Double(number)
            }
            return sum * 0.3 * fade
        }
    }

    private func hertz(_ note: Double) -> Double { 440 * exp2((note - 69) / 12) }

    @Test func itFindsThePartWithTheNote() throws {
        for (digit, note) in zip("0123456", [28.0, 40.2, 52, 57.7, 69, 81.1, 93]) {
            let file = try file(digit, seconds: 2.5, reed(hertz(note), from: 0.4, to: 1.9)), part = try Cutter.snippet(of: file, shelf: Self.shelf)
            #expect(abs(part.from - 0.4) < 0.02 && abs(part.to - 1.9) < 0.06, "\(note): \(part)")
            #expect(part.note.map { abs($0 - note) < 0.06 } == true, "\(note): \(part)")
        }
        // A hit has none, and neither has a melody.
        var random = SystemRandomNumberGenerator()
        let hit = try file("7", seconds: 1) { exp(-$0 * 9) * Double.random(in: -1...1, using: &random) }
        #expect(try Cutter.snippet(of: hit, shelf: Self.shelf).note == nil)
        let melody = try file("8", seconds: 2) { time in reed(hertz([60, 64, 67, 72][min(Int(time * 2), 3)]), from: 0, to: 2)(time) }
        #expect(try Cutter.snippet(of: melody, shelf: Self.shelf).note == nil)
        #expect(try Cutter.snippet(of: melody, from: 0.55, to: 0.95, shelf: Self.shelf).note.map { abs($0 - 64) < 0.06 } == true)
    }

    private func pitch(_ samples: ArraySlice<Float>) throws -> Double { try #require(Cutter.note(in: Array(samples))) }

    @Test func itPlaysEveryNoteInTune() async throws {
        let file = try file("9", seconds: 1.6, reed(hertz(50.3), from: 0, to: 1.6)), part = try Cutter.snippet(of: file, shelf: Self.shelf)
        var held = part
        held.loop = .somewhere
        for (snippet, isHeld) in [(part, false), (held, true)] {
            var sound = OwnSound(name: "Reed", home: 50, Design([.init(.files([snippet]))]))
            sound.files = [file]
            for key in [44, 50, 57] {
                let taste = await Tryout.taste(sound, key: key)
                #expect(try abs(pitch(taste.left[9600..<33_600]) - Double(key)) < 0.08, "\(key)")
                #expect(taste.portraits[0].isHeld == isHeld)
            }
        }
    }

    @Test func aHitIsOverWhenItsFileIs() async throws {
        let file = try file("c", seconds: 0.8) { exp(-$0 * 6) * sin(2 * .pi * 60 * $0) }
        var part = try Cutter.snippet(of: file, shelf: Self.shelf)
        part.note = nil
        var sound = OwnSound(name: "Thud", kind: .hit, home: 60, Design([.init(.files([part]))]))
        let usual = await Tryout.taste(sound).portraits[0]
        #expect((0.6...1.1).contains(usual.seconds) && !usual.isHeld, "\(usual.seconds)")
        sound.dials = [.length: -0.8]
        #expect(await Tryout.taste(sound).portraits[0].seconds < usual.seconds * 0.7)
        #expect(sound.reach(of: .length).lowerBound < -0.5)
    }

    @Test func aFolderBecomesAPack() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Helium-\(UUID().uuidString)/Desert"), outside = folder.deletingLastPathComponent().appending(path: "Secret Kick.wav")
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        func write(_ name: String, _ wave: (Double) -> Double) throws {
            let place = folder.appending(path: name)
            try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Recording(samples: (0..<30_000).map { Int16(max(-1, min(wave(Double($0) / 44_100), 1)) * 32_000) }, rate: 44_100).file.write(to: place)
        }
        try write("Drums/Kick 1.wav") { exp(-$0 * 9) * sin(2 * .pi * 55 * $0) }
        try write("Drums/Snare 1.wav") { exp(-$0 * 14) * sin(9000 * $0 * $0) }
        try write("Horn.wav", reed(hertz(55), from: 0.02, to: 0.6))
        try write("../Secret Kick.wav") { sin(300 * $0) }
        try Data("no sound".utf8).write(to: folder.appending(path: "Broken.wav"))
        try Data("text".utf8).write(to: folder.appending(path: "License.txt"))
        try FileManager.default.createSymbolicLink(at: folder.appending(path: "Kick link.wav"), withDestinationURL: outside)
        #expect(PackFolder.isOne(folder) && PackFolder.isOne(URL(filePath: "/a/Night.ZIP")) && !PackFolder.isOne(outside))

        let shelf = Self.shelf
        let (pack, left) = try await PackFolder.read(folder, named: "Desert", with: PackFolder.Reader(shelf: shelf) { place in
            let data = try Data(contentsOf: place)
            guard data.starts(with: Data("RIFF".utf8)) else { throw CocoaError(.fileReadCorruptFile) }
            let digit = place.lastPathComponent.hasPrefix("Kick") ? "1a" : place.lastPathComponent.hasPrefix("Snare") ? "2b" : "3c"
            let file = Audio(id: String(repeating: digit, count: 32), name: place.deletingPathExtension().lastPathComponent, kind: "wav", seconds: 30_000 / 44_100)
            try shelf.keep(data, as: file)
            return file
        } rate: { _ in 44_100 })
        #expect(left == 1 && pack.sounds.map(\.name) == ["Desert kit", "Kick 1", "Snare 1", "Horn"], "\(pack.sounds.map(\.name)), \(left)")
        let horn = try #require(pack.sounds.last)
        #expect(horn.kind == .notes && horn.home == 55 && horn.hits[0].design.snippets[0].note.map { abs($0 - 55) < 0.08 } == true)
        let kit = await Tryout.taste(pack.sounds[0])
        #expect(kit.portraits.count == 2 && kit.portraits.allSatisfy { !$0.isHeld && $0.seconds > 0.2 })

        // It can go to another Mac with everything that is in it.
        let packed = shelf.packed(pack)
        #expect(packed.sounds[0].files.allSatisfy { $0.file?.isEmpty == false } && packed.sounds[1].files[0].file == nil && packed.sounds[3].files[0].file != nil)
    }

    @Test func instrumentsInAFolderSayWhatTheyPlay() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Helium-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appending(path: "Samples"), withIntermediateDirectories: true)
        for (name, note) in [("Horn C3", 48.0), ("Horn C4", 60), ("Unused", 70)] {
            let wave = reed(hertz(note), from: 0, to: 1)
            try Recording(samples: (0..<40_000).map { Int16(max(-1, min(wave(Double($0) / 44_100), 1)) * 32_000) }, rate: 44_100).file.write(to: folder.appending(path: "Samples/\(name).wav"))
        }
        let map = "<global> loop_mode=loop_continuous <region> sample=..\\Samples\\Horn C3.wav hikey=54 pitch_keycenter=c3 loop_start=11025 loop_end=33075 <region> sample=../Samples/Horn C4.wav lokey=55 pitch_keycenter=60 <region> sample=../../../../etc/passwd key=127"
        try FileManager.default.createDirectory(at: folder.appending(path: "Maps"), withIntermediateDirectories: true)
        try Data(map.utf8).write(to: folder.appending(path: "Maps/Valley_Horn.sfz"))
        let shelf = Self.shelf
        let (pack, left) = try await PackFolder.read(folder, named: "Horns", with: PackFolder.Reader(shelf: shelf) { place in
            #expect(place.path.contains("/Samples/Horn C"), "Only what an instrument plays is taken in")
            let file = Audio(id: String(repeating: place.lastPathComponent.contains("C3") ? "5e" : "6f", count: 32), name: place.lastPathComponent, kind: "wav", seconds: 40_000 / 44_100)
            try shelf.keep(Data(contentsOf: place), as: file)
            return file
        } rate: { _ in 44_100 })
        let horn = try #require(pack.sounds.first), parts = horn.hits[0].design.snippets
        #expect(pack.sounds.count == 1 && left == 0 && horn.name == "Valley Horn" && horn.about == "Maps" && horn.files.count == 2 && horn.home == 60)
        #expect(parts.map(\.note) == [48, 60] && parts.map(\.top) == [54, 127] && parts[0].loop == .between(0.25, 0.75), "\(parts)")
        #expect(await Tryout.taste(horn).portraits.first?.isHeld == true)
    }

    /// Several files, each for the keys around it.
    @Test func everyKeyHasItsFile() async throws {
        let low = try Cutter.snippet(of: file("d", seconds: 1.2, reed(hertz(48), from: 0, to: 1.2)), shelf: Self.shelf), high = try Cutter.snippet(of: file("e", seconds: 1.2, reed(hertz(72), from: 0, to: 1.2)), shelf: Self.shelf)
        let tones = try #require(Tones.cut([high, low], home: 60, shelf: Self.shelf))
        #expect(tones.list.map { Int($0.pitch.rounded()) } == [48, 72] && tones.list.map(\.top) == [60, 127])
        #expect(Tones.cut([Snippet(file: String(repeating: "f", count: 64) + ".wav", from: 0, to: 1)], home: 60, shelf: Self.shelf) == nil)
    }
}
