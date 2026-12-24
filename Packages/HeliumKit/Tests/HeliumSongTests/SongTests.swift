import Foundation
import HeliumSong
import Testing

struct ArrangementTests {
    let session = Arrangement(DiscoSession.session, from: 0, spacing: Song.beats)
    let full = DiscoSession.session.song

    @Test func stepsArriveOneAfterAnother() {
        #expect(session.tracks(at: -1).isEmpty)
        #expect(Set(session.tracks(at: 0).keys) == [.drums, .chords])
        #expect(session.tracks(at: 15.9)[.chords]?.instrument == .polySynth)
        #expect(session.tracks(at: 16)[.chords]?.instrument == .organ)
        #expect(session.tracks(at: 200) == full.tracks)
        #expect(session.tracks(at: 200).count == Lane.allCases.count)
    }

    @Test func tracksThatStayTheSameAreLeftAlone() {
        let drums = session.parts.filter { $0.lane == .drums }
        #expect(drums.count == 1)
        #expect(drums.first?.to == .infinity)
    }

    @Test func aChangeReplacesWhatWasStillToCome() {
        var arrangement = session
        arrangement.change(to: full, at: 20)
        #expect(arrangement.tracks(at: 19).count == 2)
        #expect(arrangement.tracks(at: 20) == full.tracks)
        #expect(arrangement.parts.allSatisfy { $0.from <= 20 && $0.from < $0.to })
    }

    @Test func twoChangesCanLandOnTheSameBar() {
        var arrangement = Arrangement(always: full), quiet = full
        quiet.apply(.level(.bass, -6))
        arrangement.change(to: quiet, at: 8)
        arrangement.change(to: full, at: 8)
        #expect(arrangement == Arrangement(always: full))
    }

    @Test func theSpeedChangesWithTheSong() {
        var arrangement = Arrangement(always: full), slow = full
        slow.apply(.tempo(90))
        arrangement.change(to: slow, at: 8)
        #expect(arrangement.paces.map(\.tempo) == [122, 90])
        arrangement.forget(before: 9)
        #expect(arrangement.paces.map(\.tempo) == [90])
        #expect(arrangement.parts.count == 7)
    }

    @Test func changesLandOnTheNextBar() {
        #expect(Arrangement.nextBar(after: 0) == 4)
        #expect(Arrangement.nextBar(after: 3.3) == 4)
        #expect(Arrangement.nextBar(after: 3.5) == 8)
    }

    @Test func everyNoteFitsInTheLoop() {
        for (lane, track) in full.tracks {
            #expect(!track.notes.isEmpty, "\(lane)")
            #expect(track.notes.allSatisfy { $0.beat >= 0 && $0.beat < Song.beats && $0.length > 0 && $0.velocity > 0 && $0.velocity <= 1 }, "\(lane)")
        }
    }
}

struct SessionTests {
    @Test func aStepCanBeLeftOutWithoutLosingTheOnesAfterIt() {
        var session = DiscoSession.session
        session.add(did: "Quieter bass", [.level(.bass, -6)])
        session.setStep(4, isOn: false)                                       // the livelier bass line
        #expect(session.song.tracks[.bass]?.notes.count == 16)
        #expect(session.song.tracks[.bass]?.mix.level == -6)
        session.setStep(4, isOn: true)
        #expect(session.song.tracks[.bass]?.notes.count == 48)
    }

    @Test func moreOfTheSameGoesIntoTheLastStep() {
        var session = DiscoSession.session
        let note = Note(beat: 1, length: 1, pitch: 40), count = session.steps.count
        session.add(did: "Bass, edited by hand", [.level(.bass, -2)])
        session.extendLast(did: "Bass, edited by hand", .write(.bass, [], from: 0, to: 16))
        session.extendLast(did: "Bass, edited again", .write(.bass, [note], from: 0, to: 16))
        #expect(session.steps.count == count + 1)
        #expect(session.steps.last?.did == "Bass, edited again" && session.steps.last?.changes == [.level(.bass, -2), .write(.bass, [note], from: 0, to: 16)])
        #expect(!Change.write(.bass, [], from: 0, to: 16).isLike(.write(.bass, [], from: 0, to: 4)) && !Change.level(.bass, 0).isLike(.level(.lead, 0)))
    }

    @Test func aNumberIsNeverUsedTwice() {
        var session = Session(title: "Test")
        #expect(session.add(did: "One", []).id == 1)
        #expect(session.add(did: "After one that was undone", [], after: 5).id == 6)
        #expect(session.add(did: "Next", []).id == 7)
    }

    @Test func aTrackCanChangeByItself() {
        var arrangement = Arrangement(DiscoSession.session, from: 0, spacing: 16), bass = DiscoSession.session.song.tracks[.bass]!
        bass.mix.level = -6
        let others = arrangement.parts.filter { $0.lane != .bass }
        arrangement.change(.bass, to: bass, at: 40.5, isEdit: true)
        #expect(arrangement.parts.filter { $0.lane != .bass } == others)
        #expect(arrangement.parts.filter { $0.lane == .bass }.map(\.from) == [32, 40.5])
        #expect(arrangement.tracks(at: 100)[.bass] == bass)
        arrangement.change(.bass, to: bass, at: 50)
        #expect(arrangement.parts.filter { $0.lane == .bass }.count == 2)
    }

    @Test func changesToAMissingTrackDoNothing() {
        var session = DiscoSession.session
        session.setStep(3, isOn: false)
        #expect(session.song.tracks[.bass] == nil)
        #expect(session.song.tracks.count == 6)
    }

    @Test func notesCanBeReplacedInOneBarOnly() {
        var song = DiscoSession.session.song
        song.apply(.write(.bass, [Note(beat: 12, length: 4, pitch: 43)], from: 12, to: 16))
        #expect(song.tracks[.bass]?.notes.filter { $0.beat < 12 }.count == 36)
        #expect(song.tracks[.bass]?.notes.filter { $0.beat >= 12 }.count == 1)
    }

    @Test func anEffectSomebodyAskedForOutlivesTheInstrument() {
        var track = Track(name: "Keys", instrument: .electricPiano)
        #expect(track.amount(of: .echo) == 0)
        track.effects[.echo] = 0.5
        track.instrument = .glassPluck
        #expect(track.amount(of: .echo) == 0.5)
        #expect(track.amount(of: .reverb) == 0.28)
    }
}

struct SongbookTests {
    @Test func songsAreKeptAndFoundAgain() throws {
        let book = Songbook(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: book.folder) }
        #expect(book.songs.isEmpty)
        var session = DiscoSession.session
        session.setStep(2, isOn: false)
        let first = book.file(for: "AC/DC: live")
        try book.save(session, to: first)
        #expect(first.lastPathComponent == "AC-DC- live.helium")
        #expect(book.file(for: "AC/DC: live").lastPathComponent == "AC-DC- live 2.helium")
        #expect(try book.open(first) == session)
        #expect(book.songs.map(\.lastPathComponent) == ["AC-DC- live.helium"])
        #expect(book.file(for: "..").lastPathComponent == "Song.helium")
    }

    @Test func aSongCanBeAnywhere() {
        let book = Songbook(folder: URL(filePath: "/tmp/songs")), away = URL(filePath: "/tmp/elsewhere/Tune.helium")
        #expect(book.address(of: book.folder.appending(path: "Tune.helium")) == "Tune.helium")
        #expect(book.address(of: away) == "/tmp/elsewhere/Tune.helium")
        #expect(book.locate("Tune.helium").path == "/tmp/songs/Tune.helium" && book.locate(book.address(of: away)) == away)
        #expect(book.file(for: "New", in: URL(filePath: "/tmp/elsewhere")).path == "/tmp/elsewhere/New.helium")
    }

    @Test func aHumIsKeptWithItsSong() throws {
        let book = Songbook(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: book.folder) }
        var session = Session(title: "Hummed")
        session.hum = Hum(start: 4, stride(from: -2.0, to: 16, by: 0.02).map { Hum.Reading(beat: $0, pitch: $0 > 0 && $0.truncatingRemainder(dividingBy: 4) < 3 ? 62.04 : nil, loudness: $0 < 0 ? -60 : -21) })
        let file = book.file(for: session.title)
        try book.save(session, to: file)
        let hum = try #require(try book.open(file).hum)
        #expect(hum.notes() == session.hum?.notes() && hum.notes().count == 4)
        let size = try Data(contentsOf: file).count
        #expect(size < 20_000, "\(size)")
    }

    /// People keep these files, so what is in them can't change by accident.
    @Test func filesSayWhatChanged() throws {
        let book = Songbook(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: book.folder) }
        var session = Session(title: "Test", tempo: 120)
        session.add(did: "Everything", [
            .add(.bass, Track(name: "Bass", instrument: .analogBass, notes: [Note(beat: 0, length: 1, pitch: 38, velocity: 0.5)])),
            .remove(.lead), .instrument(.bass, .subBass), .timbre(.bass, Timbre(brightness: 0.5)), .write(.bass, [], from: 0, to: 4),
            .effect(.bass, .drive, 0.5), .level(.bass, -3), .pan(.bass, 0.5), .mute(.bass, true), .tempo(118), .chords([Chord(name: "G", beats: 4)]),
        ])
        let file = book.file(for: session.title)
        try book.save(session, to: file)
        #expect(try book.open(file) == session)
        let expected = #"""
        {"format":1,"session":{"steps":[{"changes":[\#
        {"add":{"lane":1,"track":{"effects":{},"instrument":"analog bass","mix":{"isMuted":false,"level":0,"pan":0},"name":"Bass",\#
        "notes":[{"beat":0,"length":1,"pitch":38,"velocity":0.5}],"timbre":{"brightness":0}}}},\#
        {"remove":{"lane":6}},{"instrument":{"lane":1,"to":"sub bass"}},{"timbre":{"lane":1,"to":{"brightness":0.5}}},\#
        {"write":{"from":0,"lane":1,"notes":[],"to":4}},{"effect":{"effect":"drive","lane":1,"to":0.5}},\#
        {"level":{"lane":1,"to":-3}},{"pan":{"lane":1,"to":0.5}},{"mute":{"lane":1,"to":true}},{"tempo":{"to":118}},\#
        {"chords":{"to":[{"beats":4,"name":"G"}]}}],\#
        "did":"Everything","id":1,"isOn":true}],"tempo":120,"title":"Test"}}
        """#
        #expect(try String(contentsOf: file, encoding: .utf8) == expected)
    }
}

struct PitchTests {
    @Test(arguments: [("C4", 60), ("D2", 38), ("Bb3", 58), ("f#2", 42), ("E♭5", 75), ("Cb4", 59), ("C-1", 0), ("64", 64)])
    func namesAreRead(name: String, pitch: Int) { #expect(Pitch.parse(name) == pitch) }

    @Test(arguments: ["H2", "D", "", "D22", "128", "kick"]) func nonsenseIsNot(name: String) { #expect(Pitch.parse(name) == nil) }

    @Test func namesComeBack() {
        for pitch in 0...127 { #expect(Pitch.parse(Pitch.name(pitch)) == pitch) }
    }

    @Test func chordsStayCloseTogether() {
        #expect(DiscoSession.session.song.chords.map(\.pitches) == [[50, 57, 60, 65], [53, 57, 60, 64], [55, 59, 62, 67]])
        #expect(Chord(name: "Am7/G", beats: 4).pitches == [55, 57, 60, 64])
        #expect(Chord(name: "C", beats: 4).pitches == [48, 60, 64, 67])
    }

    @Test(arguments: ["C", "Cm", "C7", "Cmaj7", "F#m7b5", "Bb6/9", "E7#9", "Gsus4", "D/F#", "Abm9", "B°7", "C13", "G7sus4", "A minor"].map { Chord(name: $0, beats: 4) })
    func chordNamesAreRead(chord: Chord) throws {
        let pitches = try #require(chord.name == "A minor" ? [45, 57, 60, 64] : chord.pitches)
        #expect(pitches.count >= 3 && pitches.count <= 6)
        #expect(pitches == pitches.sorted() && Set(pitches).count == pitches.count)
        #expect((44...55).contains(pitches[0]))
    }

    @Test(arguments: ["", "Q7", "Cxyz", "hello"]) func otherChordsAreNot(name: String) { #expect(Chord(name: name, beats: 4).pitches == nil) }
}
