import Foundation
import HeliumSong
import Testing

struct SongFormTests {
    private let verse = 1, chorus = 2, bridge = 3

    /// The disco session as a verse, a chorus with another bass line, and a bridge with hardly anything in it.
    private var session: Session {
        var session = DiscoSession.session
        session.add(did: "Added a chorus", [.renameSection(verse, "Verse"), .addSection(chorus, name: "Chorus", like: verse)])
        session.add(did: "The chorus has its own bass", [.within(chorus, .write(.bass, [Note(beat: 0, length: 4, pitch: 38)], from: 0, to: 16))])
        session.add(did: "Added a bridge", [.addSection(bridge, name: "Bridge", like: nil), .within(bridge, .chords([Chord(name: "Gm7", beats: 16)]))])
        session.add(did: "The song has an order", [.order([.init(verse, times: 2), .init(chorus), .init(bridge), .init(chorus, times: 2)])])
        return session
    }

    @Test func aLoopIsASongWithOneSection() {
        let form = DiscoSession.session.form
        #expect(form.sections.map(\.name) == ["Loop"] && form.order == [.init(1)] && form.beats == 16)
        #expect(form.sections[0].loop == DiscoSession.session.song)
    }

    @Test func aCopyGoesItsOwnWay() {
        let form = session.form, bass = { (id: Int) in form[id]?.loop.tracks[.bass]?.notes.count }
        #expect(bass(verse) == 48 && bass(chorus) == 1 && bass(bridge) == 0)
        #expect(form[chorus]?.loop.tracks[.drums] == form[verse]?.loop.tracks[.drums])
        #expect(form[bridge]?.loop.chords.map(\.name) == ["Gm7"] && form[verse]?.loop.chords.count == 3)
    }

    @Test func aTrackSoundsTheSameEverywhere() {
        var session = session
        session.add(did: "Everything changes", [.level(.bass, -6), .effect(.bass, .drive, 0.5), .instrument(.bass, .subBass), .tempo(100)])
        for section in session.form.sections {
            let bass = section.loop.tracks[.bass]
            #expect(bass?.mix.level == -6 && bass?.effects == [.drive: 0.5] && bass?.instrument == .subBass && section.loop.tempo == 100)
        }
        session.add(did: "No bass", [.remove(.bass)])
        #expect(session.form.sections.allSatisfy { $0.loop.tracks[.bass] == nil })
    }

    @Test func aNewTrackPlaysWhereItWasAdded() {
        var session = session
        let strings = Track(name: "Strings", instrument: .strings, notes: [Note(beat: 0, length: 16, pitch: 69)])
        session.add(did: "Added strings", [.within(chorus, .add(.chords.relatives[1], strings))])
        #expect(session.form.sections.map { $0.loop.tracks[.chords.relatives[1]]?.notes.count } == [0, 1, 0])
        #expect(session.form.sections.allSatisfy { $0.loop.tracks[.chords.relatives[1]]?.name == "Strings" })
        // Without a word about where, it is the first section.
        session.add(did: "Added bells", [.add(.piano.relatives[1], strings)])
        #expect(session.form.sections.map { $0.loop.tracks[.piano.relatives[1]]?.isPlaying } == [true, false, false])
    }

    @Test func aTrackCanRestInOneSection() {
        var session = session
        session.add(did: "No drums in the chorus", [.within(chorus, .rest(.drums, true))])
        let song = Arrangement(session.form)
        #expect(song.tracks(at: 31)[.drums]?.notes.isEmpty == false && song.tracks(at: 32)[.drums]?.notes.isEmpty == true)
        #expect(session.form[chorus]?.loop.tracks[.drums]?.notes.count == session.form[verse]?.loop.tracks[.drums]?.notes.count, "It keeps what it has to play")
        session.add(did: "New drums in the chorus", [.within(chorus, .write(.drums, [Note(.kick, beat: 0, length: 0.2)], from: 0, to: 16))])
        #expect(session.form[chorus]?.loop.tracks[.drums]?.isPlaying == true)
    }

    @Test func anyStepCanBeLeftOut() {
        var session = session
        let steps = session.steps.count
        session.setStep(steps - 3, isOn: false)                               // without the chorus
        #expect(session.form.sections.map(\.name) == ["Loop", "Bridge"])
        #expect(session.form.order == [.init(verse, times: 2), .init(bridge)])
        session.setStep(steps - 3, isOn: true)
        session.setStep(steps, isOn: false)                                   // without the order
        #expect(session.form.order == [.init(verse), .init(chorus), .init(bridge)])
        #expect(session.nextSection == 4)
    }

    @Test func everySectionIsInTheOrder() {
        var session = session
        session.add(did: "A short song", [.order([.init(chorus), .init(9), .init(verse, times: 900)])])
        #expect(session.form.order == [.init(chorus), .init(verse, times: 64), .init(bridge)])
        session.add(did: "No chorus", [.removeSection(chorus)])
        #expect(session.form.order == [.init(verse, times: 64), .init(bridge)] && session.nextSection == 4)
        session.add(did: "Nothing left", [.removeSection(verse), .removeSection(bridge)])
        #expect(session.form.sections.map(\.id) == [bridge] && session.form.order == [.init(bridge)])
    }

    // MARK: - What it takes to change it

    @Test func oneMoreSectionGoesWhereItIsWanted() {
        var form = DiscoSession.session.form
        for change in form.adding("Chorus", as: 2, like: 1) { form.apply(change) }
        #expect(form.sections.map(\.name) == ["Verse", "Chorus"] && form.order == [.init(1), .init(2)] && form[2]?.loop == form[1]?.loop)
        for change in form.adding("Bridge", as: 3, like: nil, after: 0) { form.apply(change) }
        #expect(form.sections.map(\.name) == ["Verse", "Chorus", "Bridge"] && form.order.map(\.section) == [1, 3, 2])
        #expect(form.freeName(like: "Chorus") == "Chorus 2" && form.freeName(like: "Outro") == "Outro")
        // Whoever starts with a verse has a loop that is something else.
        #expect(DiscoSession.session.form.adding("Verse", as: 2, like: 1) == [.addSection(2, name: "Verse", like: 1)])
    }

    @Test func aSectionIsGoneWithItsLastTurn() {
        var form = session.form
        #expect(form.removing(1) == [.order([.init(verse, times: 2), .init(bridge), .init(chorus, times: 2)])])
        #expect(form.removing(2) == [.removeSection(bridge)] && form.removing(9).isEmpty)
        for _ in 0..<9 { for change in form.removing(0) { form.apply(change) } }
        #expect(form.order == [.init(chorus, times: 2)] && form.sections.map(\.id) == [chorus])
    }

    @Test func aSingerIsTheSameEverywhere() {
        var form = session.form
        form.apply(.add(.vocals, Track(name: "Voice", Vocal(take: "a", delay: 10))))
        form.apply(.within(chorus, .vocal(.vocals, Vocal(take: "b", isClean: true))))
        for change in form.changes(on: .vocals, to: Vocal(take: "a", voice: .choir, shift: 12, delay: 20), in: verse) { form.apply(change) }
        #expect(form[verse]?.loop.tracks[.vocals]?.vocal == Vocal(take: "a", voice: .choir, shift: 12, delay: 20))
        #expect(form[chorus]?.loop.tracks[.vocals]?.vocal == Vocal(take: "b", voice: .choir, shift: 12, isClean: true) && form[bridge]?.loop.tracks[.vocals]?.vocal == nil)
        // Sung again in the chorus, by the same person.
        #expect(form.changes(on: .vocals, to: Vocal(take: "c", voice: .choir, shift: 12), in: chorus) == [.within(chorus, .vocal(.vocals, Vocal(take: "c", voice: .choir, shift: 12)))])
    }

    // MARK: - In time

    @Test func theSongIsPlayedInItsOrder() {
        let form = session.form, song = Arrangement(form)
        #expect(form.beats == 96 && song.end == 96)
        #expect((0..<6).map { form.section(in: form.turn(at: Double($0) * 16 + 1)).name } == ["Verse", "Verse", "Chorus", "Bridge", "Chorus", "Chorus"])
        #expect(song.stretches.map(\.from) == [0, 32, 48, 64] && song.stretches.map(\.turn) == [0, 1, 2, 3])
        #expect(song.stretch(at: 47.9)?.name == "Chorus" && song.stretch(at: 48)?.name == "Bridge")
        for (beat, id) in [(0.0, verse), (31.9, verse), (32, chorus), (64, chorus), (95.9, chorus)] {
            #expect(song.tracks(at: beat) == form[id]?.loop.tracks, "beat \(beat)")
        }
        #expect(song.tracks(at: 50).values.allSatisfy { !$0.hasContent } && song.tracks(at: 96).isEmpty)
        #expect(song.moods.map(\.from) == [-.infinity, 0, 48, 64, 96])
    }

    @Test func whatStaysTheSameCarriesOn() {
        let song = Arrangement(session.form)
        #expect(song.parts.filter { $0.lane == .drums }.map { [$0.from, $0.to] } == [[0, 48], [48, 64], [64, 96]])
        #expect(song.parts.filter { $0.lane == .bass }.map { [$0.from, $0.to] } == [[0, 32], [32, 48], [48, 64], [64, 96]])
    }

    @Test func aChangeInTheMiddleLeavesThePastAlone() {
        var session = session, song = Arrangement(session.form)
        session.add(did: "Quieter", [.level(.drums, -6)])
        song.forget(before: 20)
        song.play(session.form, since: 0, at: 40)
        #expect(song.tracks(at: 39)[.drums]?.mix.level == 0 && song.tracks(at: 40)[.drums]?.mix.level == -6 && song.tracks(at: 90)[.drums]?.mix.level == -6)
        #expect(song.stretch(at: 90)?.name == "Chorus" && song.end == 96)
        // From there on, it only goes round.
        song.loop(2, of: session.form, at: 52)
        #expect(song.end == .infinity && song.stretch(at: 1000)?.name == "Bridge" && song.tracks(at: 1000) == session.form[bridge]?.loop.tracks)
    }

    @Test func theStoryFollowsTheSections() {
        let story = Arrangement(session, from: 0, spacing: 16), count = DiscoSession.session.steps.count
        #expect(story.stretch(at: Double(count - 1) * 16)?.name == "Loop")
        #expect((0..<4).map { story.stretch(at: Double(count + $0) * 16)?.name } == ["Chorus", "Chorus", "Bridge", "Bridge"])
    }
}

struct ClipTests {
    /// 90 seconds at 120 beats per minute, which is 180 beats.
    private let file = Audio(id: "abc", name: "Vocals", kind: "wav", seconds: 90, tempo: 120, loudness: Data([0, 255, 100]))

    private func form(_ clip: Clip, order: [SongForm.Turn] = [.init(1)]) -> SongForm {
        var form = SongForm(tempo: 122)
        form.apply(.add(.vocals, Track(name: "Vocals", clip)))
        form.apply(.addSection(2, name: "Chorus", like: nil))
        form.apply(.order(order))
        return form
    }

    /// Whoever cuts something off the beginning of a file wants the rest of it to stay on the beat.
    @Test func anotherStartKeepsTheBars() {
        let clip = Clip(audio: "abc", from: 2, to: 60, tempo: 120)
        for (second, beat) in [(2.0, 0.0), (2.5, 1), (4, 0), (3.99, 0), (11.75, 3.5), (0, 0), (1.5, 3), (1.99, 0)] {
            let new = clip.starting(at: second)
            #expect(new.from == second && abs(new.beat - beat) < 1e-9, "From second \(second) it begins on beat \(new.beat)")
        }
        var later = clip
        later.beat = 9
        #expect(later.starting(at: 2.5).beat == 10 && later.starting(at: 1.5).beat == 8 && later.starting(at: 1).beat == 11)
        later.tempo = nil
        #expect(later.starting(at: 7).beat == 9)
    }

    @Test func aSectionIsFoundByWhatPeopleCallIt() {
        var form = SongForm()
        #expect(form.section(called: "loop")?.id == 1 && form.section(called: "verse") == nil && form.section(called: "") == nil)
        for (id, name) in [(2, "Pre-Chorus"), (3, "Chorus"), (4, "Verse"), (5, "Verse 2")] { form.apply(.addSection(id, name: name, like: nil)) }
        #expect(form.section(called: "the chorus")?.id == 3 && form.section(called: "CHORUS")?.id == 3 && form.section(called: "pre chorus")?.id == 2)
        #expect(form.section(called: "verse 1")?.id == 4 && form.section(called: "verse2")?.id == 5 && form.section(called: "bridge") == nil)
        form.apply(.order([.init(4), .init(3, times: 2), .init(4), .init(3)]))
        #expect(form.turn(of: 4, from: 1) == 2 && form.turn(of: 4, from: 3) == 0 && form.turn(of: 3) == 1 && form.turn(of: 9) == nil)
        #expect(abs(form.seconds - 8 * 16 * 60 / 122) < 1e-9)
    }

    private func place(_ song: Arrangement, _ beat: Double) -> Double? {
        song.parts.first { $0.lane == .vocals && $0.from <= beat && beat < $0.to && $0.track.clip != nil }?.reel?.place(at: beat)
    }

    @Test func itsLengthIsCountedInBeats() {
        #expect(Clip(audio: "abc", to: 90, tempo: 120).length(at: 122) == 180)
        #expect(Clip(audio: "abc", from: 10, to: 20).length(at: 90) == 15)
        #expect(Clip(audio: "abc", to: 90, tempo: 120).speed(at: 60) == 0.5 && Clip(audio: "abc", to: 90).speed(at: 60) == 1)
        #expect(Clip(audio: "abc", to: 90, tempo: 120).period(at: 122) == 192)
        #expect(Clip(audio: "abc", to: 8.02, tempo: 120).period(at: 122) == 16)
        #expect(Clip(audio: "abc", to: 8, beat: 4, tempo: 120).period(at: 122) == 32)
        #expect(Clip(audio: "abc", to: 2, tempo: 120, every: 4).period(at: 122) == 4)
    }

    @Test func itsLoudnessIsReadBetweenTheLines() {
        #expect(file.loudness(at: 0) == 0 && file.loudness(at: 0.025) == 1 && abs(file.loudness(at: 0.0125) - 0.5) < 1e-9)
        #expect(file.loudness(at: -1) == 0 && file.loudness(at: 5) == 0)
    }

    @Test func aLongFileTakesTheRoundsItNeeds() {
        let form = form(Clip(audio: "abc", to: 90, tempo: 120))
        var song = Arrangement(tempo: 122)
        song.loop(0, of: form, at: 20)
        // It begins with the next round, so nobody misses its start.
        #expect(place(song, 21) == nil && place(song, 32) == 0 && place(song, 40) == 8 && place(song, 32 + 191) == 191 && place(song, 32 + 192) == 0)
        // A change to its sound doesn't start it again.
        var louder = form
        louder.apply(.level(.vocals, 6))
        song.loop(0, of: louder, at: 100)
        #expect(place(song, 100) == 68 && song.tracks(at: 100)[.vocals]?.mix.level == 6)
    }

    @Test func aShortOneGoesRoundWithTheLoop() {
        let form = form(Clip(audio: "abc", to: 2, tempo: 120, every: 4))
        var song = Arrangement(tempo: 122)
        song.loop(0, of: form, at: 20)
        #expect(place(song, 20) == 0 && place(song, 21.5) == 1.5 && place(song, 24) == 0)
    }

    @Test func itEndsWithItsSectionUnlessItRunsOn() {
        let order: [SongForm.Turn] = [.init(1), .init(2, times: 2), .init(1)]
        let short = Arrangement(form(Clip(audio: "abc", to: 90, tempo: 120), order: order))
        #expect(place(short, 15) == 15 && place(short, 16) == nil && place(short, 47) == nil && place(short, 48) == 0)

        let long = Arrangement(form(Clip(audio: "abc", to: 20, tempo: 120, runsOn: true), order: order))
        #expect(place(long, 15) == 15 && place(long, 40) == 40, "It goes on through the chorus")
        #expect(place(long, 48) == 0, "And its own section starts it again")
        #expect(long.parts.filter { $0.lane == .vocals }.map(\.from) == [0, 48], "Without a seam between the sections")
    }

    @Test func aLoopInTheMiddleHearsWhatBelongsThere() {
        let form = form(Clip(audio: "abc", to: 90, tempo: 120, runsOn: true), order: [.init(1), .init(2, times: 2), .init(1)])
        var song = Arrangement(tempo: 122)
        song.loop(1, of: form, at: 100)
        #expect(place(song, 100) == 16 + 4 && place(song, 127) == 16 + 31 && place(song, 128) == 16)
    }

    /// A voice for the whole song is added once, in the verse, and every verse is a verse.
    @Test func itRunsThroughItsOwnSectionToo() {
        let whole = Clip(audio: "abc", to: 90, tempo: 120, runsOn: true), order: [SongForm.Turn] = [.init(1), .init(3), .init(1, times: 2), .init(2)]
        var form = form(whole)
        form.apply(.addSection(3, name: "Copy of the verse", like: 1))
        form.apply(.order(order))
        let song = Arrangement(form)
        #expect([0.0, 16, 32, 63, 79].allSatisfy { place(song, $0) == $0 } && song[.vocals].count { $0.track.clip != nil } == 1)
        // Whoever stays with the second verse hears what belongs there, and not the beginning again.
        var loop = Arrangement(tempo: 122)
        loop.loop(2, of: form, at: 0)
        #expect(place(loop, 0) == 32 && place(loop, 31) == 63 && place(loop, 32) == 32)
        // It is quiet in the copy, but goes on in secret. Something else in its place ends it.
        form.apply(.within(3, .rest(.vocals, true)))
        #expect(place(Arrangement(form), 20) == nil && place(Arrangement(form), 32) == 32)
        form.apply(.within(3, .clip(.vocals, Clip(audio: "other", to: 90))))
        #expect(place(Arrangement(form), 20) == 4 && place(Arrangement(form), 32) == 0)
    }

    @Test func aRestSilencesWhatRunsOn() {
        var form = form(Clip(audio: "abc", to: 90, tempo: 120, runsOn: true), order: [.init(1), .init(2), .init(1)])
        form.apply(.addSection(3, name: "Bridge", like: nil))
        form.apply(.order([.init(1), .init(2), .init(3)]))
        form.apply(.within(2, .rest(.vocals, true)))
        let song = Arrangement(form)
        #expect(place(song, 15) == 15 && place(song, 20) == nil && place(song, 32) == 32)
    }

    @Test func aFileStaysInOnePiece() {
        let whole = Clip(audio: "abc", to: 90, tempo: 120, runsOn: true), order: [SongForm.Turn] = [.init(1, times: 2), .init(2), .init(3), .init(1)]
        var form = form(whole)
        form.apply(.addSection(3, name: "Copy", like: 1))
        form.apply(.order(order))
        // The chorus has nothing of its own, but the file runs on through it.
        let heard = form.clip(on: .vocals, in: 1)
        #expect(heard?.clip == whole && heard?.section == 1 && heard?.passed == 32 && form.clip(on: .vocals, in: 0)?.passed == 0 && form.clip(on: .bass, in: 0) == nil)
        #expect(form.clip(on: .vocals, in: 2)?.section == 3)
        var higher = whole
        (higher.shift, higher.from) = (3, 1)
        for change in form.changes(on: .vocals, to: higher, in: 3) { form.apply(change) }
        #expect(form[1]?.loop.tracks[.vocals]?.clip == higher && form[2]?.loop.tracks[.vocals]?.clip == nil && Arrangement(form)[.vocals].count { $0.track.clip != nil } == 1)

        // A short one is its own in every section, but as fast and as high as everywhere.
        let short = Clip(audio: "abc", to: 8, tempo: 120, every: 8)
        for id in [1, 3] { form.apply(.within(id, .clip(.vocals, short))) }
        for change in form.changes(on: .vocals, to: Clip(audio: "abc", from: 8, to: 16, tempo: 60, shift: -2), in: 3) { form.apply(change) }
        #expect(form[3]?.loop.tracks[.vocals]?.clip == Clip(audio: "abc", from: 8, to: 16, tempo: 60, shift: -2) && form[1]?.loop.tracks[.vocals]?.clip == Clip(audio: "abc", to: 8, tempo: 60, shift: -2, every: 4))
        #expect(form.audio == ["abc"])
    }

    @Test func aTurnKnowsWhatIsHeardInIt() {
        var form = form(Clip(audio: "abc", to: 20, tempo: 120, runsOn: true), order: [.init(1), .init(2, times: 2), .init(1)])
        form.apply(.add(.bass, Track(name: "Bass", instrument: .subBass, notes: [Note(beat: 1, length: 1, pitch: 40)])))
        #expect(form.lanes(in: 0) == [.vocals, .bass] && form.lanes(in: 1) == [.vocals], "The file runs on")
        form.apply(.within(2, .rest(.vocals, true)))
        #expect(form.lanes(in: 1).isEmpty && form.lanes(in: 2) == [.vocals, .bass])
        // Anything that plays in one section can play in another.
        for change in [Lane.vocals, .bass].map({ form.copying($0, from: 1, to: 2)! }) { form.apply(change) }
        #expect(form[2]?.loop.tracks == form[1]?.loop.tracks && form.lanes(in: 1) == [.vocals, .bass])
        #expect(form.copying(.drums, from: 1, to: 2) == nil)
    }

    /// People keep these files, so what is in them can't change by accident.
    @Test func sectionsAndSoundFilesAreKeptWithTheirSong() throws {
        let book = Songbook(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: book.folder) }
        var session = Session(title: "Test", tempo: 120)
        session.keep(Audio(id: "gone", name: "Never used", kind: "mp3", seconds: 1))
        session.keep(file)
        session.add(did: "Everything", [
            .addSection(2, name: "Chorus", like: 1), .addSection(3, name: "Bridge", like: nil), .renameSection(1, "Verse"), .order([.init(1, times: 2), .init(2)]), .removeSection(3),
            .within(2, .add(.vocals, Track(name: "Vocals", Clip(audio: "abc", to: 90)))),
            .within(2, .clip(.vocals, Clip(audio: "abc", from: 1, to: 9, beat: 2, tempo: 120, shift: -1, every: 16, runsOn: true))), .rest(.vocals, true), .within(2, .rest(.vocals, false)),
        ])
        let url = book.file(for: session.title)
        try book.save(session, to: url)
        let back = try book.open(url)
        #expect(back == session.tidy && back.audio == [file] && back.audio[0].loudness == file.loudness)
        let expected = #"""
        {"format":3,"session":{"audio":[{"gain":0,"id":"abc","kind":"wav","loudness":"AP9k","name":"Vocals","seconds":90,"tempo":120}],"steps":[{"changes":[\#
        {"addSection":{"like":1,"name":"Chorus","section":2}},{"addSection":{"name":"Bridge","section":3}},{"renameSection":{"section":1,"to":"Verse"}},\#
        {"order":{"to":[{"section":1,"times":2},{"section":2,"times":1}]}},{"removeSection":{"section":3}},\#
        {"within":{"change":{"add":{"lane":7,"track":{"clip":{"audio":"abc","to":90},"effects":{},"instrument":"audio","mix":{"isMuted":false,"level":0,"pan":0},"name":"Vocals","notes":[],"timbre":{"brightness":0}}}},"section":2}},\#
        {"within":{"change":{"clip":{"lane":7,"to":{"audio":"abc","beat":2,"every":16,"from":1,"runsOn":true,"shift":-1,"tempo":120,"to":9}}},"section":2}},\#
        {"rest":{"lane":7,"to":true}},{"within":{"change":{"rest":{"lane":7,"to":false}},"section":2}}],\#
        "did":"Everything","id":1,"isOn":true}],"tempo":120,"title":"Test"}}
        """#
        #expect(try String(contentsOf: url, encoding: .utf8) == expected)
    }

    @Test func recordedInstrumentsNeedANewerApp() throws {
        let book = Songbook(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: book.folder) }
        var added = DiscoSession.session, swapped = added
        added.add(did: "A guitar in the chorus", [.addSection(2, name: "Chorus", like: nil), .within(2, .add(.vocals, Track(name: "Guitar", instrument: .acousticGuitar)))])
        swapped.add(did: "A real piano", [.instrument(.chords, .piano)])
        for (session, name) in [(added, "added"), (swapped, "swapped")] {
            let url = book.file(for: name)
            try book.save(session, to: url)
            #expect(try String(contentsOf: url, encoding: .utf8).hasPrefix(#"{"format":4,"#) && book.open(url) == session)
        }
    }

    @Test func manyTracksNeedANewerApp() throws {
        let book = Songbook(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: book.folder) }
        var session = DiscoSession.session
        for (lane, format) in [(Lane.vocals, 1), (.drums.relatives[1], 3)] {
            session.add(did: "One more", [.add(lane, Track(name: "\(lane)", instrument: .bell))])
            let url = book.file(for: "\(lane)")
            try book.save(session, to: url)
            #expect(try String(contentsOf: url, encoding: .utf8).hasPrefix(#"{"format":\#(format),"#) && book.open(url) == session)
        }
    }
}

struct AudioTests {
    /// A file with sound between some of its seconds.
    private func file(_ seconds: Double, tempo: Double? = nil, bar: Double? = nil, sound: [ClosedRange<Double>]? = nil) -> Audio {
        let loudness = (0..<Int((seconds * Audio.loudnessRate).rounded(.up))).map { index in
            sound?.contains { $0.contains((Double(index) + 0.5) / Audio.loudnessRate) } == false ? UInt8(10) : 200
        }
        return Audio(id: "abc", name: "File", kind: "wav", seconds: seconds, tempo: tempo, bar: bar, loudness: Data(loudness))
    }

    @Test func aBreathIsNotAPause() {
        #expect(file(60, sound: [2...10, 10.5...20, 30...41]).sounding == [2...20, 30...41] && file(3).sounding == [0...3])
        #expect(Audio(id: "", name: "", kind: "", seconds: 3).sounding.isEmpty)
    }

    @Test func aLoopStaysALoop() {
        // Four bars at 122 beats per minute, and nobody said how fast it is.
        let four = Clip(file(7.87), at: 122)
        #expect(abs(four.tempo! - 121.98) < 0.01 && four.period(at: 122) == 16 && four.from == 0 && four.to == 7.87 && !four.runsOn)
        let one = Clip(file(2, tempo: 120), at: 122)
        #expect(one.tempo == 120 && one.every == 4 && one.length(at: 122) == 4)
        #expect(Clip(file(16, tempo: 120), at: 90).period(at: 90) == 32 && !Clip(file(16, tempo: 120), at: 90).runsOn)
        #expect(Clip(file(8, tempo: 60), at: 122).tempo == 120, "Twice as fast is the same music, and closer")
    }

    /// Some kinds put a little silence in front and behind.
    @Test func anMP3IsALoopTooAndNotAHairLonger() {
        var loop = file(4.049, tempo: 120)
        #expect(Clip(loop, at: 122).runsOn == false && Clip(loop, at: 122).every == nil, "Nothing else has silence that nobody asked for")
        loop.kind = "mp3"
        #expect(Clip(loop, at: 122) == Clip(audio: "abc", to: 4, tempo: 120, every: 8))
        loop.bar = 0.013
        #expect(Clip(loop, at: 122) == Clip(audio: "abc", from: 0.013, to: 4.013, tempo: 120, every: 8))
        loop.bar = 0.3
        #expect(Clip(loop, at: 122).from == 0, "That is not where silence ends")
        // Nobody said how fast it is, but at 120 it is two bars long.
        (loop.tempo, loop.bar) = (nil, nil)
        #expect(Clip(loop, at: 120) == Clip(audio: "abc", to: 4, tempo: 120, every: 8))
        (loop.tempo, loop.seconds) = (120, 4.2)
        #expect(Clip(loop, at: 122).every == nil)
    }

    @Test func barsMeetBars() {
        // The first bar line is at 0.5 seconds, a bar takes 2 seconds, and somebody sings from 9.1 on, just after the fifth one.
        let song = Clip(file(100, tempo: 120, bar: 0.5, sound: [9.1...40, 50...90]), at: 122)
        #expect(song.from == 8.5 && abs(song.to - 90.15) < 0.03 && song.beat == 0 && song.runsOn)
        // They come in before the first bar line, so the song waits for them.
        let early = Clip(file(100, tempo: 120, bar: 0.5, sound: [0.1...90]), at: 122)
        #expect(early.from == 0 && early.beat == 3)
        #expect(Clip(file(100, tempo: 120, bar: 0.5, sound: [2.49...90]), at: 122).from == 2.5, "A hair too early is still on the line")
        // Without a tempo it starts with the first sound, and plays as it is.
        let free = Clip(file(5, sound: [1...2]), at: 122)
        #expect(free.tempo == nil && abs(free.from - 0.99) < 1e-9 && abs(free.to - 2.15) < 0.03 && !free.runsOn && free.period(at: 122) == 16)
    }

    @Test(arguments: [
        ("Vocals 124 BPM Am.wav", 124, "A minor"), ("vox_120bpm_D#min", 120, "D♯ minor"), ("Acapella (Bb major, 98.5 bpm)", 98.5, "B♭ major"),
        ("BPM-174 Hook F minor", 174, "F minor"), ("Who I Am 90 bpm", 90, nil), ("Another Day.mp3", nil, nil), ("Take 5 900bpm", nil, nil), ("Bass C_maj loop", nil, "C major"),
    ] as [(String, Double?, String?)]) func namesTellWhatTheyKnow(name: String, tempo: Double?, key: String?) {
        #expect(Audio.tempo(in: name) == tempo && Audio.key(in: name) == key)
    }

    @Test(arguments: [
        ("DRY_Lead_Vocals_124bpm_Am (1)", "DRY Lead Vocals"), ("Vocals 124 BPM Am", "Vocals"), ("Who I Am", "Who I Am"), ("Amazing Grace", "Amazing Grace"), ("my-acapella-final", "My acapella final"),
        ("Vocals - 100 BPM - C# minor", "Vocals"), ("BPM 90 [Dry] Choir", "Dry] Choir"), ("C minor 90 bpm", "Audio"), ("Soul%20Voice", "Soul Voice"), ("", "Audio"),
        ("A very long name that nobody wants to read on a track", "A very long name that nobody"), (String(repeating: "x", count: 50), "X" + String(repeating: "x", count: 31)),
    ])
    func aTrackHasAShortName(name: String, title: String) {
        #expect(Audio(id: "a", name: name, kind: "wav", seconds: 1).title == title)
    }

    @Test func aSoundFileBecomesATrack() throws {
        var file = file(10), form = SongForm()
        (file.name, file.tempo) = ("Vocals 98 BPM", 98)
        #expect(form.tempo(with: file) == 98, "The first track of a new song decides how fast it is")
        let changes = try #require(form.adding(Clip(file, at: 98), of: file, in: 1))
        #expect(changes.count == 2 && changes[0] == .tempo(98))
        for change in changes { form.apply(change) }
        #expect(form.tempo == 98 && form.sections[0].loop.tracks[.vocals]?.name == "Vocals")

        // The next one goes along with the song, and gets a name of its own.
        form.apply(.addSection(2, name: "Chorus", like: nil))
        file.tempo = 140
        let more = try #require(form.adding(Clip(file, at: 98), of: file, in: 2))
        #expect(form.tempo(with: file) == 98 && more.count == 1 && more[0].section == 2)
        for change in more { form.apply(change) }
        let new = try #require(more[0].lane)
        #expect(form[2]?.loop.tracks[new]?.name == "Vocals 2" && form[2]?.loop.tracks[new]?.clip != nil && form[1]?.loop.tracks[new]?.clip == nil)
        var full = SongForm()
        for lane in Lane.allCases { full.apply(.add(lane, Track(name: "\(lane)", instrument: .bell))) }
        #expect(full.adding(Clip(file, at: 98), of: file, in: 1) == nil)
        #expect(SongForm(tempo: 90).tempo(with: file) == 90, "Somebody has chosen that")
    }

    @Test func aLoopIsAsLongAsItsFiles() {
        var form = SongForm(tempo: 120)
        #expect(form.whole == form && form.isLoop)
        // 60 seconds are 120 beats, which takes 8 rounds.
        form.apply(.add(.vocals, Track(name: "Voice", Clip(audio: "a", to: 60, tempo: 120, runsOn: true))))
        #expect(form.isLoop && form.whole.order == [.init(1, times: 8)] && Arrangement(form.whole).end == 128)
        #expect(Arrangement(form.whole).tracks(at: 100)[.vocals]?.clip != nil)
        form.apply(.rest(.vocals, true))
        #expect(form.whole.isLoop)
        form.apply(.addSection(2, name: "Chorus", like: 1))
        #expect(form.whole == form, "Whoever has put it in order knows how long it is")
    }

    /// The demo begins with a Dm7, and has a G in it. That makes it a D minor without a B♭.
    @Test(arguments: [("D minor", 0), ("F major", 0), ("A minor", 0), ("E minor", -2), ("G♯ minor", 1), ("E♭ minor", -1), ("B♭ major", 2), ("Something", nil)] as [(String, Int?)])
    func aFileCanFitInWithASong(key: String, shift: Int?) {
        var audio = file(10)
        audio.key = key
        #expect(audio.shift(toKeyOf: DiscoSession.session.song) == shift && audio.shift(toKeyOf: Song()) == nil)
    }

    @Test func filesAreKnownByTheirFirstBytes() {
        let begin = { (text: String) in Audio.kind(of: Data(text.utf8)) }
        #expect(begin("RIFF1234WAVEfmt ") == "wav" && begin("FORM1234AIFFCOMM") == "aiff" && begin("fLaC12345678") == "flac" && begin("OggS12345678") == "ogg")
        #expect(begin("1234ftypM4A ") == "m4a" && begin("ID3123456789") == "mp3" && begin("<!DOCTYPE html>") == nil && begin("RIFF") == nil)
        #expect(Audio.kind(of: Data([0xFF, 0xFB, 0x90, 0])) == "mp3" && Audio.kind(of: Data([0xFF, 0xF1, 0x50, 0])) == "aac" && Audio.kind(of: Data()) == nil)
    }

    @Test func linksLeadOutIntoTheWeb() {
        let isPublic = { (link: String) in Audio.isPublic(URL(string: link)!) }
        #expect(["https://freesound.org/a/b.wav", "https://cdn.example.co.uk:443/x?y=1", "HTTPS://Example.COM/v.mp3", "https://xn--bcher-kva.example/v"].allSatisfy(isPublic))
        for link in ["http://example.com/a.wav", "file:///etc/passwd", "https://localhost/a", "https://192.168.1.1/a", "https://[::1]/a", "https://2130706433/a", "https://127.0.0.0x1/a",
                     "https://nas.local/a", "https://router/a", "https://me:secret@example.com/a", "https://example.com:8443/a", "ftp://example.com/a", "https:///a"] { #expect(!isPublic(link), "\(link)") }
    }

    @Test func aPageTellsWhereItsSoundsAre() {
        let page = """
            <html><head><meta property="og:audio" content="https://cdn.example.org/a/Voice.mp3?x=1&amp;y=2"><link href="/style.css"></head>
            <a href="/download/Voice/Lead%20Vocal.WAV">Download</a> <a href='files/Lead Vocal 2.flac'>And this</a> <a href="//cdn.example.org/b.m4a#t=3">b</a>
            <audio src="http://old.example.org/c.aif"></audio> <a href="https://cdn.example.org/a/Voice.mp3?x=1&amp;y=2">once more</a>
            <script>var all = {"name":"Quiet.mp3","url":"https:\\/\\/cdn.example.org\\/d.mp3?a=1\\u0026b=2","image":"https://cdn.example.org/cover.png"};</script>
            <p>Or take https://example.org/e.wav if you like, but not my.mp3 or <a href="http://192.168.1.1/f.wav">this</a>.</p></html>
            """
        #expect(Audio.links(in: page, at: URL(string: "https://example.org/people/jane/")!).map(\.absoluteString) == [
            "https://cdn.example.org/a/Voice.mp3?x=1&y=2", "https://example.org/download/Voice/Lead%20Vocal.WAV", "https://example.org/people/jane/files/Lead%20Vocal%202.flac",
            "https://cdn.example.org/b.m4a#t=3", "https://old.example.org/c.aif", "https://cdn.example.org/d.mp3?a=1&b=2", "https://example.org/e.wav",
        ])
        #expect(Audio.links(in: "", at: URL(string: "https://example.org")!).isEmpty)
    }

    @Test func songsFromElsewhereCannotReachOtherFolders() throws {
        let shelf = Shelf(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)), id = String(repeating: "0a", count: 32)
        defer { try? FileManager.default.removeItem(at: shelf.folder) }
        #expect(shelf.place(of: Audio(id: "../../secret", name: "", kind: "wav", seconds: 1)) == nil)
        #expect(shelf.place(of: Audio(id: id, name: "", kind: "../wav", seconds: 1)) == nil && shelf.place(of: Audio(id: id, name: "", kind: "", seconds: 1)) == nil)
        let good = Audio(id: id, name: "Good", kind: "wav", seconds: 1)
        #expect(shelf.place(of: good)?.lastPathComponent == id + ".wav" && !shelf.has(good))

        // A copy that goes somewhere else has its files with it.
        try shelf.keep(Data([1, 2, 3]), as: good)
        var session = Session(title: "Test")
        session.keep(good)
        session.add(did: "Added a file", [.add(.vocals, Track(name: "File", Clip(audio: id, to: 1)))])
        #expect(shelf.has(good) && shelf.packed(session).audio.first?.file == Data([1, 2, 3]) && session.audio.first?.file == nil)
    }
}

struct LaneTests {
    @Test func familiesLieTogether() {
        #expect(Lane.allCases.count == 24 && Set(Lane.allCases).count == 24)
        #expect(Lane.allCases.prefix(4).map(\.description) == ["drums", "drums 2", "drums 3", "bass"])
        #expect(Lane.allCases.filter { $0 == $0.family } == Lane.families && Lane.band.count == 7)
        #expect(Lane.bass.relatives.map(\.rawValue) == [1, 9, 17] && Lane.bass.relatives[2].relatives == Lane.bass.relatives)
        #expect(Lane(rawValue: 24) == nil && Lane(rawValue: -1) == nil)
    }

    @Test func songFilesKnowThemByNumber() throws {
        #expect(try String(decoding: JSONEncoder().encode([Lane.bass, .lead]), as: UTF8.self) == "[1,6]")
        #expect(try JSONDecoder().decode([Lane].self, from: Data("[7,23]".utf8)) == [.vocals, .vocals.relatives[2]])
        #expect(throws: DecodingError.self) { try JSONDecoder().decode([Lane].self, from: Data("[24]".utf8)) }
    }
}
