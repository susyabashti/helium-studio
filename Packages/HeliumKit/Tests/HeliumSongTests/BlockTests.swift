import Foundation
@testable import HeliumSong
import Testing

struct BlockTests {
    /// Everything that is heard, in beats from the start: notes, and stretches of voices and sound files with the place they begin at.
    private struct Heard: Hashable, Comparable, CustomStringConvertible {
        var beat: Double, lane: Int, what: String, length: Double

        static func < (a: Heard, b: Heard) -> Bool { (a.beat, a.lane, a.what, a.length) < (b.beat, b.lane, b.what, b.length) }
        var description: String { "\(beat):\(lane) \(what) \(length)" }
    }

    private func heard(_ song: Arrangement, from: Double = 0, to: Double, tempo: Double = 120) -> [Heard] {
        let round = { (beat: Double) in (beat * 1000).rounded() / 1000 }
        var all: [Heard] = []
        for part in song.parts {
            let begin = max(part.from, from), end = min(part.to, to)
            guard begin < end else { continue }
            for note in part.track.notes {
                var beat = part.origin + note.beat + ((begin - part.origin - note.beat) / part.period - 1e-9).rounded(.up) * part.period
                while beat < end - 1e-6 { (all, beat) = (all + [Heard(beat: round(beat), lane: part.lane.rawValue, what: "\(note.pitch)", length: round(note.length))], beat + part.period) }
            }
            // A quarter of a beat at a time, whatever is laid out in one piece or in several.
            for step in stride(from: (begin * 4 - 1e-6).rounded(.up) / 4 + 0.0, to: end - 1e-6, by: 0.25) {
                let reel = part.reel ?? Arrangement.Reel(start: 0, period: Song.beats)
                guard let place = reel.place(at: step + 0.01), place >= 0 else { continue }
                if let clip = part.track.clip, place < clip.length(at: tempo) - 1e-6 { all.append(Heard(beat: step + 0, lane: part.lane.rawValue, what: clip.audio, length: round(place))) }
                if let vocal = part.track.vocal { all.append(Heard(beat: step, lane: part.lane.rawValue, what: "\(vocal.take)", length: round(place))) }
            }
        }
        return all.sorted()
    }

    private let line = (0..<16).map { Note(beat: Double($0), length: 1, pitch: 40 + $0) }

    private func form(_ track: Track, length: Double = 16) -> SongForm {
        var form = SongForm(tempo: 120)
        form.apply(.add(.bass, track))
        form.apply(.length(length))
        return form
    }

    // MARK: - One block

    @Test func aLongBlockPlaysItsPhraseAgain() {
        let block = Block(start: 4, length: 10, notes: [Note(beat: 0, length: 1, pitch: 40), Note(beat: 3, length: 1, pitch: 43)], period: 4)
        #expect(block.played.map(\.beat) == [4, 7, 8, 11, 12])
        let rest = block.cut(from: 6, to: 12)!
        #expect(rest.start == 6 && rest.length == 6 && rest.offset == 2 && rest.played.map(\.beat) == [7, 8, 11])
        #expect(rest.follows(block.cut(from: 0, to: 6)!) && !rest.follows(block))
        #expect([block.cut(from: 0, to: 6)!, rest, block.cut(from: 12, to: 99)!].joined == [block])
        // What is cut off comes back when it grows.
        #expect(rest.stretched(from: 4, to: 14) == block)
    }

    @Test func aNoteStopsWhereItsBlockIsCut() {
        let block = Block(start: 0, length: 6, notes: [Note(beat: 0, length: 4, pitch: 40)], period: 4)
        #expect(block.played.map(\.length) == [4, 2])
        #expect(Block(start: 0, length: 8, notes: [Note(beat: 3, length: 4, pitch: 40)], period: 4).played.map(\.length) == [4, 4], "It rings on where the phrase ends by itself")
    }

    // MARK: - A track

    @Test func aTrackFillsItsSectionUntilSomebodyLaysItOut() {
        var form = form(Track(name: "Bass", instrument: .subBass, notes: line))
        #expect(form[1]?.loop.tracks[.bass]?.blocks == [])
        let whole = form[1]!.loop.tracks[.bass]!.blocks(in: 16, at: 120)
        #expect(whole == [Block(start: 0, length: 16, notes: line, period: 16)])
        form.apply(.lay(.bass, whole.compactMap { $0.cut(from: 4, to: 8) } + [whole[0].cut(from: 0, to: 2)!.moved(by: 10)]))
        #expect(form[1]?.loop.tracks[.bass]?.notes.map(\.pitch) == [44, 45, 46, 47, 40, 41] && form[1]?.loop.tracks[.bass]?.notes.map(\.beat) == [4, 5, 6, 7, 10, 11])
        // And if it fills it again, it is as if nobody had ever laid it out.
        form.apply(.lay(.bass, whole))
        #expect(form == self.form(Track(name: "Bass", instrument: .subBass, notes: line)))
    }

    @Test func aLongerSectionPlaysItAgain() {
        var form = form(Track(name: "Bass", instrument: .subBass, notes: line), length: 40)
        #expect(form.beats == 40 && form[1]?.loop.tracks[.bass]?.notes.map(\.pitch) == (line + line + line[..<8]).map(\.pitch))
        #expect(heard(Arrangement(form), to: 100).count == 40)
        form.apply(.length(8))
        #expect(form[1]?.loop.tracks[.bass]?.notes.count == 8)
        form.apply(.length(16))
        #expect(form[1]?.loop.tracks[.bass]?.notes == line && form[1]?.loop.tracks[.bass]?.blocks == [], "Nothing is lost by making it shorter")
        form.apply(.length(5))
        #expect(form.beats == 4, "It is as many bars long as that")
        form.apply(.length(1e9))
        #expect(form.beats == 1600)
    }

    @Test func notesAreWrittenIntoBlocks() {
        var form = form(Track(name: "Bass", instrument: .subBass, notes: line), length: 32)
        form.apply(.lay(.bass, [Block(start: 4, length: 8, notes: line, period: 16)]))
        // In the block, and in the empty space after it.
        form.apply(.write(.bass, [Note(beat: 5.5, length: 0.5, pitch: 70), Note(beat: 21, length: 1, pitch: 71)], from: 0, to: 0))
        let track = form[1]!.loop.tracks[.bass]!
        #expect(track.blocks.map(\.start) == [4, 20] && track.blocks.map(\.length) == [8, 4])
        #expect(track.notes.sorted { $0.beat < $1.beat }.map(\.pitch) == [40, 41, 70, 42, 43, 44, 45, 46, 47, 71])
        #expect(track.blocks.flatMap(\.played).sorted { $0.beat < $1.beat } == track.notes.sorted { $0.beat < $1.beat }, "What the blocks hold is what is heard")
        // Whoever writes all of it anew wants nothing of what was laid out.
        form.apply(.write(.bass, line, from: 0, to: 32))
        #expect(form[1]?.loop.tracks[.bass]?.blocks == [] && form[1]?.loop.tracks[.bass]?.notes == line)
    }

    @Test func voicesAndFilesCanBeLaidOut() {
        let clip = Clip(audio: "abc", to: 4, tempo: 120), vocal = Vocal(take: "3")
        var form = form(Track(name: "Bass", instrument: .subBass, notes: line), length: 32)
        form.apply(.add(.vocals, Track(name: "Song", clip)))
        form.apply(.lay(.vocals, [Block(start: 2, length: 4, clip, offset: 3), Block(start: 8, length: 8, clip), Block(start: 20, length: 40, clip)]))
        form.apply(.add(.lead, Track(name: "Voice", vocal)))
        form.apply(.lay(.lead, [Block(start: 5, length: 16, vocal), Block(start: 24, length: 3, vocal, offset: 8)]))
        let song = Arrangement(form)
        func place(_ lane: Lane, _ beat: Double, in song: Arrangement) -> Double? {
            song[lane].last { $0.from <= beat && $0.to > beat }.flatMap { part in part.track.clip == nil && part.track.vocal == nil ? nil : part.reel?.place(at: beat) }
        }
        #expect([0.0, 2, 5, 6, 8, 15, 16, 20, 27, 31].map { place(.vocals, $0, in: song) } == [nil, 3, 6, nil, 0, 7, nil, 0, 7, 11])
        #expect([0.0, 5, 12, 20.5, 21, 24, 26.5, 27].map { place(.lead, $0, in: song) } == [nil, 0, 7, 15.5, nil, 8, 10.5, nil])
        // A loop hears the same again and again, for as long as anybody likes.
        var course = Course(form)
        course.setLooping(true, at: 0)
        course.begin()
        for beat in stride(from: 0.0, to: 3000, by: 25) {
            course.follow(to: beat)
            for ahead in [0.0, 3, 17] {
                #expect(place(.vocals, beat + ahead, in: course.arrangement) == place(.vocals, (beat + ahead).truncatingRemainder(dividingBy: 32), in: song), "\(beat + ahead)")
            }
        }
    }

    // MARK: - A section of its own for every place

    @Test func everyPlaceGetsItsOwnSection() {
        var session = DiscoSession.session
        session.add(did: "A song", [.renameSection(1, "Verse"), .addSection(2, name: "Chorus", like: 1), .within(2, .write(.bass, line, from: 0, to: 16)), .order([.init(1, times: 2), .init(2), .init(1), .init(2, times: 3)])])
        let before = session.form
        #expect(!before.isUnrolled && session.nextSection == 3)
        session.add(did: "Unrolled", [.unroll(from: session.nextSection)])
        let after = session.form
        #expect(after.isUnrolled && after.sections.map(\.name) == ["Verse", "Chorus", "Verse 2", "Chorus 2"] && after.sections.map(\.id) == [1, 2, 3, 4])
        #expect(after.sections.map(\.loop.length) == [32, 16, 16, 48] && after.beats == before.beats)
        #expect(heard(Arrangement(after), to: 200) == heard(Arrangement(before), to: 200))
        #expect(session.nextSection > 4)
        // Once is enough.
        session.add(did: "Again", [.unroll(from: session.nextSection)])
        #expect(session.form == after)
    }

    /// Songs with all kinds of things in them, which differ each time but not from one run to the next.
    struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private func anything(_ dice: inout Dice) -> SongForm {
        func roll<T>(_ values: [T]) -> T { values.randomElement(using: &dice)! }
        func clip() -> Clip { Clip(audio: roll(["a", "b"]), to: roll([2, 5, 30]), beat: roll([0, 0, 2]), tempo: 120, every: roll([nil, nil, 8, 16]), runsOn: roll([true, false])) }
        func phrase(_ length: Double) -> [Note] { (0..<Int.random(in: 1...6, using: &dice)).map { _ in Note(beat: Double(Int.random(in: 0..<Int(length * 2), using: &dice)) / 2, length: roll([0.5, 1, 3]), pitch: .random(in: 30...80, using: &dice)) } }
        func blocks(_ length: Double, _ make: (Double, Double, Double) -> Block) -> [Block] {
            var blocks: [Block] = [], place = 0.0
            while place < length {
                place += roll([0, 0, 1, 4])
                let long = roll([1.5, 4, 8, 16, 24])
                blocks.append(make(place, long, roll([0, 0, 2])))
                place += long
            }
            return blocks
        }
        var form = SongForm(tempo: 120)
        form.apply(.add(.bass, Track(name: "Bass", instrument: .subBass, notes: phrase(16))))
        form.apply(.add(.vocals, Track(name: "File", clip())))
        form.apply(.add(.lead, Track(name: "Voice", Vocal(take: "1"))))
        form.apply(.chords(roll([[], [Chord(name: "Dm", beats: 8), Chord(name: "F", beats: 8)], [Chord(name: "Dm", beats: 6), Chord(name: "G", beats: 6)]])))
        for id in 2...roll([2, 3, 4]) { form.apply(.addSection(id, name: roll(["Verse", "Chorus"]) + " \(id)", like: roll([nil, 1, id - 1]))) }
        for id in form.sections.map(\.id) {
            if roll([true, false]) { form.apply(.within(id, .length(roll([4, 8, 12, 20, 24, 40])))) }
            let length = form[id]!.loop.length
            for _ in 0..<3 {
                let period = roll([4.0, 8, 16]), notes = phrase(period), file = Clip(audio: roll(["a", "b"]), to: roll([2, 30]), tempo: 120, every: roll([nil, 4]))
                let changes: [Change] = [
                    .lay(.bass, blocks(length) { Block(start: $0, length: $1, notes: notes, period: period, offset: $2) }), .lay(.vocals, blocks(length) { Block(start: $0, length: $1, file, offset: $2) }),
                    .lay(.lead, blocks(length) { Block(start: $0, length: $1, Vocal(take: "2"), offset: $2) }), .write(.bass, phrase(length), from: 0, to: length), .write(.bass, phrase(4), from: 0, to: 4),
                    .clip(.vocals, clip()), .rest(roll([.bass, .vocals, .lead]), roll([true, false])), .length(roll([4, 16, 28])),
                ]
                form.apply(.within(id, roll(changes)))
            }
        }
        form.apply(.order((0..<roll([2, 4, 6])).map { _ in .init(roll(form.sections.map(\.id)), times: roll([1, 1, 2, 3])) }))
        return form
    }

    @Test(arguments: 0..<60) func unrolledItSoundsTheSame(_ seed: UInt64) {
        var dice = Dice(state: seed)
        let form = anything(&dice), song = Arrangement(form), length = form.beats
        var unrolled = form
        unrolled.apply(.unroll(from: 10))
        #expect(unrolled.isUnrolled && unrolled.beats == length)
        // A note that stopped at the end of a round can ring on, where the next one goes on with the same phrase.
        func struck(_ song: Arrangement, to end: Double) -> [Heard] { heard(song, to: end).map { $0.lane == Lane.bass.rawValue ? Heard(beat: $0.beat, lane: $0.lane, what: $0.what, length: 0) : $0 } }
        let before = struck(song, to: length + 20), after = struck(Arrangement(unrolled), to: length + 20)
        #expect(before == after, "\(before.first { !after.contains($0) }.map(String.init(describing:)) ?? "-") is gone, \(after.first { !before.contains($0) }.map(String.init(describing:)) ?? "-") is new")
        // Each place on its own, as it is heard round and round.
        for turn in form.order.indices {
            var one = Arrangement(tempo: 120), other = one
            one.loop(turn, of: form, since: 0, at: 0)
            other.loop(turn, of: unrolled, since: 0, at: 0)
            let beats = form.beats(of: turn).upperBound - form.beats(of: turn).lowerBound
            #expect(struck(one, to: beats).filter { $0.lane == Lane.bass.rawValue } == struck(other, to: beats).filter { $0.lane == Lane.bass.rawValue })
        }
    }

    @Test(arguments: 0..<60) func inPagesItIsTheSame(_ seed: UInt64) {
        var dice = Dice(state: seed)
        let form = anything(&dice), song = Arrangement(form)
        for beat in stride(from: 0, to: form.beats, by: 23) {
            let pages = song.paged(around: beat), from = max(beat - 32, 0), to = beat + 40
            #expect(pages[.bass].allSatisfy { $0.origin == 0 && $0.period == 16 })
            #expect(heard(pages, from: from, to: to).filter { $0.lane == Lane.bass.rawValue } == heard(song, from: from, to: to).filter { $0.lane == Lane.bass.rawValue }, "around \(beat)")
        }
    }

    @Test(arguments: 0..<60) func aPartOfItIsWhatIsHeardThere(_ seed: UInt64) {
        var dice = Dice(state: seed)
        var form = anything(&dice)
        form.apply(.unroll(from: 10))
        for section in form.sections {
            let bars = Int(section.loop.length / 4), from = Double(Int.random(in: 0..<bars, using: &dice)) * 4, to = Double(Int.random(in: Int(from) / 4 + 1...bars, using: &dice)) * 4
            let part = Arrangement(always: section.loop.part(from: from, to: to)), whole = Arrangement(always: section.loop)
            let cut = heard(whole, from: from, to: to).map { Heard(beat: $0.beat - from, lane: $0.lane, what: $0.what, length: $0.what.count > 1 ? 0 : $0.length) }
            #expect(heard(part, to: to - from).map { Heard(beat: $0.beat, lane: $0.lane, what: $0.what, length: $0.what.count > 1 ? 0 : $0.length) } == cut)
            guard !section.loop.chords.isEmpty else { continue }
            #expect(abs(section.loop.part(from: from, to: to).chords.reduce(0) { $0 + $1.beats } - (to - from)) < 0.001)
        }
    }

    @Test func theGistOfALongSectionIsWhereMostHappens() {
        var form = form(Track(name: "Bass", instrument: .subBass, notes: line), length: 400)
        form.apply(.lay(.bass, [Block(start: 0, length: 80, notes: line, period: 16), Block(start: 200, length: 100, notes: line, period: 16)]))
        form.apply(.add(.lead, Track(name: "Lead", instrument: .bell, notes: [Note(beat: 390, length: 1, pitch: 60)])))
        #expect(form[1]!.loop.gist() == 0..<32 && form[1]!.loop.gist(for: .lead) == 368..<400 && Song().gist() == 0..<16)
    }

    // MARK: - On the disk

    @Test func blocksNeedANewerApp() throws {
        let book = Songbook(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: book.folder) }
        var session = Session(title: "Test", tempo: 120)
        session.keep(Audio(id: "abc", name: "File", kind: "wav", seconds: 30))
        session.add(did: "A bass", [.add(.bass, Track(name: "Bass", instrument: .analogBass, notes: [Note(beat: 0, length: 1, pitch: 40)])), .add(.vocals, Track(name: "File", Clip(audio: "abc", to: 1)))])
        let url = book.file(for: session.title)
        try book.save(session, to: url)
        #expect(try String(contentsOf: url, encoding: .utf8).hasPrefix(#"{"format":3,"#))
        session.add(did: "Everything", [.length(32), .lay(.bass, [Block(start: 4, length: 8, notes: [Note(beat: 0, length: 1, pitch: 40)], period: 4, offset: 1)]), .within(1, .lay(.vocals, [Block(start: 0, length: 2, Clip(audio: "abc", to: 1))])), .unroll(from: 2)])
        try book.save(session, to: url)
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(try text.hasPrefix(#"{"format":6,"#) && book.open(url) == session)
        for part in [#"{"length":{"to":32}}"#, #"{"lay":{"blocks":[{"length":8,"notes":[{"beat":0,"length":1,"pitch":40,"velocity":1}],"offset":1,"period":4,"start":4}],"lane":1}}"#, #"{"unroll":{"from":2}}"#, #"{"clip":{"audio":"abc","to":1},"length":2,"start":0}"#] {
            #expect(text.contains(part), "\(part) is not in \(text)")
        }
    }
}
