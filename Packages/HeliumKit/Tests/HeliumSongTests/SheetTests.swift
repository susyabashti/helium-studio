import Foundation
@testable import HeliumSong
import Testing

struct SheetTests {
    private let line = (0..<16).map { Note(beat: Double($0), length: 1, pitch: 40 + $0) }

    private var form: SongForm {
        var form = SongForm(tempo: 120)
        form.apply(.renameSection(1, "Verse"))
        form.apply(.add(.bass, Track(name: "Bass", instrument: .subBass, notes: line)))
        form.apply(.add(.lead, Track(name: "Lead", instrument: .bell, notes: [Note(beat: 0, length: 1, pitch: 70)])))
        form.apply(.addSection(2, name: "Chorus", like: 1))
        form.apply(.within(2, .rest(.lead, true)))
        form.apply(.order([.init(1, times: 2), .init(2), .init(1)]))
        return form
    }

    /// The song after somebody has moved things around in it.
    private func edited(_ form: SongForm, _ edit: (inout Sheet) -> Void) -> SongForm {
        let sheet = Sheet(form)
        var new = sheet, form = form
        edit(&new)
        for change in sheet.changes(to: new, in: form, next: 3) { form.apply(change) }
        // What is in the song now is what they see.
        #expect(Sheet(form).lanes.mapValues { $0.map(\.start) } == new.lanes.filter { !$1.isEmpty }.mapValues { $0.map(\.start) })
        return form
    }

    @Test func aSongLiesThereFromLeftToRight() {
        let sheet = Sheet(form)
        #expect(sheet.parts.map(\.name) == ["Verse", "Chorus", "Verse"] && sheet.parts.map(\.section) == [1, 2, 1] && sheet.parts.map(\.start) == [0, 32, 48] && sheet.length == 64)
        // The bass plays in each part of it, and the lead rests in the chorus.
        #expect(sheet.lanes[.bass] == [Block(start: 0, length: 32, notes: line), Block(start: 32, length: 16, notes: line), Block(start: 48, length: 16, notes: line)])
        #expect(sheet.lanes[.lead]?.map(\.start) == [0, 48] && sheet.lanes[.lead]?.map(\.length) == [32, 16])
        #expect(sheet.part(at: 31) == 0 && sheet.part(at: 32) == 1 && sheet.part(at: 500) == 2)
        #expect(sheet.gap(on: .lead, at: 40) == 32..<48 && sheet.gap(on: .lead, at: 50) == nil && sheet.gap(on: .drums, at: 5) == 0..<32)
        #expect(sheet.changes(to: sheet, in: form, next: 3).isEmpty)
    }

    @Test func aBlockMoves() {
        let new = edited(form) { sheet in
            #expect(sheet.move([.init(.lead, at: 48)], by: -12) == [.init(.lead, at: 36)])
        }
        #expect(new.sections.map(\.name) == ["Verse", "Chorus", "Verse 2"] && new.isUnrolled)
        // It lies across the border of two parts now, and is still one.
        #expect(Sheet(new).lanes[.lead]?.map(\.start) == [0, 36] && Sheet(new).lanes[.lead]?.map(\.length) == [32, 16])
        #expect(new[2]?.loop.tracks[.lead]?.isResting == false && new[2]?.loop.tracks[.lead]?.notes.map(\.beat) == [4] && new[3]?.loop.tracks[.lead]?.notes == [])
        #expect(Sheet(new).lanes[.bass] == Sheet(form).lanes[.bass])
    }

    @Test func aBlockMakesRoomForAnother() {
        var sheet = Sheet(form)
        _ = sheet.move([.init(.lead, at: 48)], by: -40, copying: true)
        #expect(sheet.lanes[.lead]?.map(\.start) == [0, 8, 24, 48] && sheet.lanes[.lead]?.map(\.length) == [8, 16, 8, 16])
        #expect(sheet.alike(.init(.lead, at: 8)).count == 4)
        sheet.split([.init(.bass, at: 0)], at: 10)
        #expect(sheet.lanes[.bass]?.map(\.start) == [0, 10, 32, 48] && sheet.lanes[.bass]?.map(\.length) == [10, 22, 16, 16])
        sheet.clear(4..<36, on: .bass)
        #expect(sheet.lanes[.bass]?.map(\.start) == [0, 36, 48])
        sheet.remove([.init(.bass, at: 36), .init(.bass, at: 48)])
        #expect(sheet.lanes[.bass]?.map(\.end) == [4])
        // Nothing gets in front of the first beat.
        #expect(sheet.move([.init(.lead, at: 8), .init(.lead, at: 24)], by: -100) == [.init(.lead, at: 0), .init(.lead, at: 16)])
    }

    @Test func aCutStaysWhereItIs() {
        let new = edited(form) { $0.split([.init(.bass, at: 0)], at: 10) }
        #expect(Sheet(new).lanes[.bass]?.map(\.start) == [0, 10, 32, 48] && new[1]?.loop.tracks[.bass]?.notes.count == 32)
    }

    @Test func aFileIsNoLongerThanItIs() {
        var form = form
        form.apply(.add(.vocals, Track(name: "File", Clip(audio: "abc", from: 0, to: 10, tempo: 120))))
        var sheet = Sheet(form)
        #expect(sheet.lanes[.vocals]?.map(\.length) == [20, 16], "It is there once in two rounds")
        form.apply(.lay(.vocals, [Block(start: 4, length: 8, Clip(audio: "abc", from: 0, to: 10, tempo: 120), offset: 2)]))
        sheet = Sheet(form)
        #expect(sheet.stretch(.init(.vocals, at: 4), from: 0, to: 60) == .init(.vocals, at: 2))
        #expect(sheet[.init(.vocals, at: 2)]?.length == 20 && sheet[.init(.vocals, at: 2)]?.offset == 0)
    }

    @Test func whatGoesBeyondTheEndMakesTheSongLonger() {
        let new = edited(form) { sheet in _ = sheet.move([.init(.lead, at: 48)], by: 10) }
        #expect(new.beats == 76 && new.sections.last?.loop.length == 28)
        #expect(Sheet(new).lanes[.lead]?.map(\.end) == [32, 74])
        #expect(Sheet(new).lanes[.bass]?.map(\.end) == [32, 48, 64], "Nobody else plays longer for it")
    }

    // MARK: - A song from a loop

    @Test func aLoopBecomesASong() {
        var session = DiscoSession.session
        let changes = session.form.arranged(from: session.nextSection)
        session.add(did: "A song", changes)
        let form = session.form, sheet = Sheet(form)
        #expect(sheet.parts.map(\.name) == ["Intro", "Verse", "Chorus", "Verse 2", "Chorus 2", "Break", "Chorus 3", "Outro"])
        #expect(sheet.parts.map { $0.length / 4 } == [8, 16, 8, 8, 8, 8, 16, 8] && sheet.length == 320 && form.isUnrolled)
        // One after another, and all of them in the chorus.
        #expect(form.lanes(in: 0) == [.chords, .tambourine, .arpeggiator] && form.lanes(in: 2) == Set(form.sections[0].loop.tracks.keys))
        #expect(sheet.lanes[.drums]?.map(\.start) == [32, 224, 288] || sheet.lanes[.drums]?.first?.start == 32)
        #expect(sheet.lanes[.arpeggiator]?.first?.start == 16 && form.sections.allSatisfy { $0.loop.chords == DiscoSession.session.song.chords })
        #expect(form.arranged(from: 99).isEmpty, "Once is enough")
        #expect(SongForm().arranged(from: 2).isEmpty)
    }

    @Test(arguments: [[Lane.drums], [.bass, .bass.relatives[1]], [.vocals], [.lead, .drums, .drums.relatives[1]]]) func everyPartHasSomethingInIt(_ lanes: [Lane]) {
        for length in [4.0, 16, 24, 64] {
            var form = SongForm(tempo: 100)
            form.apply(.length(length))
            for lane in lanes { form.apply(.add(lane, Track(name: "\(lane)", instrument: .bell, notes: [Note(beat: 0, length: 1, pitch: 60), Note(beat: length - 1, length: 1, pitch: 60)]))) }
            for change in form.arranged(from: 2) { form.apply(change) }
            #expect(form.order.count == 8 && form.order.indices.allSatisfy { !form.lanes(in: $0).isEmpty })
            #expect(form.sections.allSatisfy { $0.loop.length.truncatingRemainder(dividingBy: length) == 0 && $0.loop.length >= 32 })
        }
    }

    @Test func partsLieInTheOrderOfTheSong() throws {
        var form = SongForm()
        for change: Change in [
            .add(.bass, Track(name: "Bass", instrument: .subBass, notes: [Note(beat: 0, length: 1, pitch: 40)])), .addSection(2, name: "Chorus", like: 1), .addSection(3, name: "Intro", like: nil),
            Change.length(32).within(2), .order([SongForm.Turn(3), SongForm.Turn(2), SongForm.Turn(1)]),
        ] { form.apply(change) }
        // They were made in another order.
        let sheet = Sheet(form)
        #expect(sheet.parts.map(\.section) == [3, 2, 1] && sheet.parts.map(\.start) == [0, 16, 48] && sheet.length == 64)
        #expect(sheet.lanes[.bass]?.map(\.start) == [16, 48] && sheet.lanes[.bass]?.map(\.length) == [32, 16])
        var new = sheet
        _ = new.move([.init(.bass, at: 48)], by: -48)
        let changes = sheet.changes(to: new, in: form, next: 4)
        #expect(changes.compactMap(\.section) == [3, 1])
        for change in changes { form.apply(change) }
        #expect(Sheet(form) == new)
    }
}
