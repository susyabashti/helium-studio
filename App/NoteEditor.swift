import Foundation
import HeliumSong
import HeliumStage
import Observation

/// The track that is open in the timeline, and what the hand does with its notes, or with the part of a sound file that it plays.
@MainActor @Observable
final class NoteEditor {
    private let studio: Studio
    private(set) var lane: Lane?
    /// The section its notes are from. In the others it plays something else.
    private var section = SongForm.first
    /// How many beats that has.
    var beats: Double { studio.form[section]?.loop.length ?? Song.beats }
    /// The track, once it is there. While the demo tells its story, an open track may still be on its way.
    var shown: Lane? { lane.flatMap { studio.here.contains($0) ? $0 : nil } }
    private(set) var rows: NoteRows?
    /// The notes of the track, or what they are being turned into.
    private(set) var notes: [Note] = []
    /// Which of them are selected, by their place in `notes`.
    private(set) var selection: Set<Int> = []
    /// The box somebody draws to select what is in it, in the coordinates of the window.
    var frame: CGRect?

    /// Sixteenths.
    static let grid = 0.25
    private static let shortest = 0.125
    /// How long new notes are: as long as the last one that was touched.
    private var length = 0.5
    private var instrument: Instrument?
    private var drag: Drag?
    var isDragging: Bool { drag != nil || held != nil }

    init(in studio: Studio) {
        self.studio = studio
        studio.open = { [weak self] in self?.open($0) }
        studio.points[.studio] = { [weak self] in self?.pointing }
        // For trying things out: opens a track as soon as the app starts.
        if let name = UserDefaults.standard.string(forKey: "trackOnLaunch") { open(Lane.allCases.first { "\($0)" == name }) }
    }

    /// What it is about, for whoever is asked to change something there.
    private var pointing: String? {
        guard let lane = shown, let track = studio.song.tracks[lane] else { return nil }
        let place = studio.form.sections.count == 1 ? "" : " in “\(studio.section.name)”", chosen = selection.compactMap { notes.indices.contains($0) ? notes[$0].beat : nil }
        guard let first = chosen.min(), let last = chosen.max() else { return "the track \(track.name)\(place)" }
        let beat = { (beat: Double) in beat.formatted(.number.precision(.fractionLength(0...2)).grouping(.never)) }
        return "\(chosen.count) notes of the track \(track.name)\(place), between beat \(beat(first)) and \(beat(last))"
    }

    // MARK: - Opening

    func toggle(_ lane: Lane) { open(self.lane == lane ? nil : lane) }

    func open(_ lane: Lane?) {
        let track = lane.flatMap { studio.song.tracks[$0] }
        // The rows stay where they are while the song goes on to another section.
        let same = lane == self.lane && track?.instrument == instrument ? rows : nil
        (self.lane, section, instrument, selection, drag, held) = (track == nil ? nil : lane, studio.section.id, track?.instrument, [], nil, nil)
        notes = track?.notes ?? []
        if let track, let lane { rows = hasNotes(track) ? same?.holding(notes) ?? NoteRows(for: track, on: lane) : nil }
        studio.isAtWork = self.lane != nil
    }

    /// There are none to edit in a voice or a sound file, or as long as the track rests.
    private func hasNotes(_ track: Track) -> Bool { track.instrument.playsNotes && !track.isResting }

    /// Somebody else may have changed the song, or it has gone on to another section.
    func catchUp() {
        guard let lane, held == nil else { return }
        if studio.section.id != section, drag?.hasMoved == true { keep(notes) }                               // the hand is a little late
        guard studio.section.id == section, let track = studio.song.tracks[lane], track.instrument == instrument, hasNotes(track) == (rows != nil) else { return open(lane) }
        guard track.notes != notes, drag == nil else { return }
        (notes, selection, rows) = (track.notes, [], rows?.holding(track.notes))
    }

    // MARK: - Selecting

    func select(_ notes: Set<Int>) { selection = notes }
    func selectAll() { selection = Set(notes.indices) }

    // MARK: - Dragging

    enum Grip { case move, stretch }

    private struct Drag {
        var grip: Grip
        var held: Int
        var notes: [Note]
        var selection: Set<Int>
        var hasMoved = false
    }

    /// Takes hold of a note, and of the others that are selected with it.
    func grab(_ note: Int, _ grip: Grip, adding: Bool = false) {
        if adding {
            selection.formSymmetricDifference([note])
            guard selection.contains(note) else { return }
        } else if !selection.contains(note) {
            selection = [note]
        }
        drag = Drag(grip: grip, held: note, notes: notes, selection: selection)
    }

    /// How far the hand is from where it took hold. With `copies`, the notes themselves stay where they are.
    func pull(beats: Double, rows down: Int, isFree: Bool = false, copies: Bool = false) {
        guard let rows else { return }
        pull(beats: beats, rows: down, in: rows.range, isFree: isFree, copies: copies)
    }

    private func pull(beats: Double, rows down: Int, in range: Range<Int>, isFree: Bool, copies: Bool) {
        guard var now = drag, let rows else { return }
        let held = now.notes[now.held], old = notes
        var new = now.notes
        switch now.grip {
        case .move:
            let first = now.selection.map { now.notes[$0].beat }.min()!, last = now.selection.map { now.notes[$0].beat }.max()!
            let places = now.selection.map { rows.row(of: now.notes[$0]) }, up = min(max(-down, range.lowerBound - places.min()!), range.upperBound - 1 - places.max()!)
            let way = min(max(snapped(beats, from: held.beat, isFree: isFree), -first), self.beats - Self.grid - last)
            let moved = now.selection.sorted().map { index in
                var note = up == 0 ? now.notes[index] : rows.moved(now.notes[index], to: rows.row(of: now.notes[index]) + up)
                note.beat += way
                return (index, note)
            }
            if copies, way != 0 || up != 0 {
                selection = Set(new.count..<new.count + moved.count)
                new += moved.map(\.1)
            } else {
                selection = now.selection
                for (index, note) in moved { new[index] = note }
            }
        case .stretch:
            let way = snapped(beats, from: held.beat + held.length, isFree: isFree)
            for index in now.selection { new[index].length = min(max(now.notes[index].length + way, Self.shortest), self.beats) }
        }
        guard new != old else { return }
        now.hasMoved = true
        (drag, notes) = (now, new)
        studio.rehearse(writing(new))
    }

    /// Nothing moves until the hand has gone half of the way to the next line. From there on, the notes sit on the lines.
    private func snapped(_ way: Double, from beat: Double, isFree: Bool) -> Double {
        if isFree { return way }
        return abs(way) < Self.grid / 2 ? 0 : ((beat + way) / Self.grid).rounded() * Self.grid - beat
    }

    /// The hand lets go. Without any movement it was a click, which selects a single note.
    func letGo(adding: Bool = false) {
        guard let now = drag else { return }
        drag = nil
        length = notes[min(now.held, notes.count - 1)].length
        if now.hasMoved { return keep(notes) }
        if !adding { selection = [now.held] }
    }

    func cancel() {
        if held != nil {
            held = nil
            studio.stopRehearsing()
        }
        guard let now = drag else { return }
        (drag, notes, selection) = (nil, now.notes, now.selection)
        studio.stopRehearsing()
    }

    // MARK: - Changes

    /// Adds a note where there was none.
    func add(at beat: Double, row: Int) {
        guard let rows else { return }
        let start = min(max((beat / Self.grid).rounded(.down) * Self.grid, 0), beats - Self.grid)
        selection = [notes.count]
        keep(notes + [rows.note(on: min(max(row, rows.range.lowerBound), rows.range.upperBound - 1), at: start, length: length)])
    }

    func remove(_ gone: Set<Int>) {
        guard !gone.isEmpty else { return }
        selection = []
        keep(notes.indices.filter { !gone.contains($0) }.map { notes[$0] })
    }

    /// One line to the side, or one row up or down.
    func nudge(beats: Double, rows up: Int) {
        guard let first = selection.min(), let rows, drag == nil else { return }
        grab(first, .move)
        pull(beats: beats, rows: -up, in: rows.limits, isFree: true, copies: false)
        letGo(adding: true)
    }

    private func keep(_ new: [Note]) {
        guard let lane, new != studio.form[section]?.loop.tracks[lane]?.notes else { return studio.stopRehearsing() }
        (notes, rows) = (new, rows?.holding(new))
        studio.edit(writing(new))
    }

    /// Where somebody has laid out blocks, only those that the hand has touched are other ones now.
    private func writing(_ notes: [Note]) -> Change {
        let lane = lane ?? .lead
        guard var loop = studio.form[section]?.loop, let track = loop.tracks[lane], !track.blocks.isEmpty else { return Change.write(lane, notes, from: 0, to: beats).within(section) }
        let touched = Set(track.notes).symmetricDifference(notes).map(\.beat), from = touched.min() ?? 0, to = (touched.max() ?? 0).nextUp
        loop.apply(.write(lane, notes.filter { $0.beat >= from && $0.beat < to }, from: from, to: to))
        return Change.lay(lane, loop.tracks[lane]!.blocks(in: loop.length, at: loop.tempo)).within(section)
    }

    // MARK: - Sound files

    /// What is heard of a file in this section, or what the hand is turning it into.
    var clip: Clip? { held?.new ?? heard?.clip }
    var file: Audio? { clip.flatMap { clip in studio.session.audio.first { $0.id == clip.audio } } }

    /// It may have begun in an earlier section.
    private var heard: (clip: Clip, section: SongForm.Section.ID)? { lane.flatMap { studio.form.clip(on: $0, in: studio.turn) }.map { ($0.clip, $0.section) } }
    /// The one that the hand has taken hold of, and what has become of it. The song may go on to another section meanwhile.
    private var held: (old: Clip, new: Clip, section: SongForm.Section.ID)?

    /// Lets it begin on another beat of its section. The hand is this far from where it took hold.
    func slide(beats: Double, isFree: Bool = false) {
        // One that is laid out in blocks is moved in the whole song.
        guard let lane, let old = held?.old ?? heard?.clip, studio.song.tracks[lane]?.blocks.isEmpty != false else { return }
        var new = old
        new.beat = min(max(old.beat + snapped(beats, from: old.beat, isFree: isFree), 0), max(old.beat, self.beats - Self.grid))
        guard new != clip else { return }
        show(new)
        if let held { studio.rehearse(studio.form.changes(on: lane, to: new, in: held.section)) }
    }

    /// Shows another part of the file. It is only heard once the hand lets go, because it takes a moment to get it ready.
    func show(_ clip: Clip) {
        guard let (old, section) = held.map({ ($0.old, $0.section) }) ?? heard else { return }
        held = (old, clip, section)
    }

    /// The hand lets go of the clip.
    func letGoOfClip() {
        guard let lane, let (old, new, section) = held else { return }
        held = nil
        if new == old { studio.stopRehearsing() } else { studio.edit(studio.form.changes(on: lane, to: new, in: section)) }
    }

    func change(to new: Clip) {
        show(new)
        letGoOfClip()
    }
}
