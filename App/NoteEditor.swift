import Foundation
import HeliumSong
import HeliumStage
import Observation

/// The track that is open in the timeline, and what the hand does with its notes.
@MainActor @Observable
final class NoteEditor {
    private let studio: Studio
    private(set) var lane: Lane?
    /// The section its notes are from. In the others it plays something else.
    private var section = SongForm.first
    /// The same, once it is there. While the demo tells its story, an open track may still be on its way.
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
    var isDragging: Bool { drag != nil }

    init(in studio: Studio) {
        self.studio = studio
        studio.open = { [weak self] in self?.open($0) }
        // For trying things out: opens a track as soon as the app starts.
        if let name = UserDefaults.standard.string(forKey: "trackOnLaunch") { open(Lane.allCases.first { "\($0)" == name }) }
    }

    // MARK: - Opening

    func toggle(_ lane: Lane) { open(self.lane == lane ? nil : lane) }

    func open(_ lane: Lane?) {
        let track = lane.flatMap { studio.song.tracks[$0] }
        // The rows stay where they are while the song goes on to another section.
        let same = lane == self.lane && track?.instrument == instrument ? rows : nil
        (self.lane, section, instrument, selection, drag) = (track == nil ? nil : lane, studio.section.id, track?.instrument, [], nil)
        notes = track?.notes ?? []
        if let track, let lane { rows = hasNotes(track) ? same?.holding(notes) ?? NoteRows(for: track, on: lane) : nil }
    }

    /// There are none to edit in a voice or a sound file, or as long as the track rests.
    private func hasNotes(_ track: Track) -> Bool { track.instrument.playsNotes && !track.isResting }

    /// Somebody else may have changed the song, or it has gone on to another section.
    func catchUp() {
        guard let lane else { return }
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
            let way = min(max(snapped(beats, from: held.beat, isFree: isFree), -first), Song.beats - Self.grid - last)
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
            for index in now.selection { new[index].length = min(max(now.notes[index].length + way, Self.shortest), Song.beats) }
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
        guard let now = drag else { return }
        (drag, notes, selection) = (nil, now.notes, now.selection)
        studio.stopRehearsing()
    }

    // MARK: - Changes

    /// Adds a note where there was none.
    func add(at beat: Double, row: Int) {
        guard let rows else { return }
        let start = min(max((beat / Self.grid).rounded(.down) * Self.grid, 0), Song.beats - Self.grid)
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

    private func writing(_ notes: [Note]) -> Change { Change.write(lane ?? .lead, notes, from: 0, to: Song.beats).within(section) }
}
