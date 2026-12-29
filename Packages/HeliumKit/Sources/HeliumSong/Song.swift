/// What is heard once round the loop: the tracks, the speed and the chords. A song with several sections has one of these
/// for each; see `SongForm`.
///
/// Nobody edits a song in place. It is the result of applying a session's steps one after another.
public struct Song: Hashable, Sendable {
    /// A loop is four bars of four beats, unless somebody makes it longer or shorter.
    public static let beats = 16.0
    public static let beatsPerBar = 4.0
    public static let defaultTempo = 122.0
    public static let tempos = 40.0...240.0
    /// How long a loop can be. There is an end to it only because nobody would find their way in a longer one.
    public static let lengths = beatsPerBar...(400 * beatsPerBar)

    /// Beats per minute.
    public var tempo = defaultTempo
    /// How many beats it takes to go round.
    public private(set) var length = beats
    public var chords: [Chord] = []
    public var tracks: [Lane: Track] = [:]

    public init() {}

    /// The same tracks with nothing to play.
    var silent: Song {
        var song = self
        (song.chords, song.tracks) = ([], tracks.mapValues(\.silent))
        return song
    }

    /// Changes to a track that isn't there do nothing, so any step can be left out.
    public mutating func apply(_ change: Change) {
        switch change {
        case .add(let lane, let track): tracks[lane] = track
        case .remove(let lane): tracks[lane] = nil
        case .instrument(let lane, let instrument): tracks[lane]?.take(instrument)
        case .sound(let lane, let sound): tracks[lane]?.take(sound.instrument, sound)
        case .timbre(let lane, let timbre): tracks[lane]?.timbre = timbre
        case .write(let lane, let notes, let from, let to):
            tracks[lane]?.write(notes, from: from, to: to, in: length)
            wake(lane)
        case .lay(let lane, let blocks):
            tracks[lane]?.lay(blocks, in: length)
            wake(lane)
        case .length(let beats): fit(beats)
        case .effect(let lane, let effect, let amount): tracks[lane]?.effects[effect] = amount
        case .level(let lane, let level): tracks[lane]?.mix.level = level
        case .pan(let lane, let pan): tracks[lane]?.mix.pan = pan
        case .mute(let lane, let isMuted): tracks[lane]?.mix.isMuted = isMuted
        case .tempo(let tempo): self.tempo = tempo
        case .chords(let chords): self.chords = chords
        case .vocal(let lane, let vocal):
            if tracks[lane]?.instrument == .vocals { tracks[lane]?.sing(vocal, in: length) }
            wake(lane)
        case .plugIns(let lane, let plugIns): tracks[lane]?.plugIns = plugIns
        case .clip(let lane, let clip):
            if tracks[lane]?.instrument == .audio { tracks[lane]?.play(clip, in: length) }
            wake(lane)
        case .rest(let lane, let isResting): tracks[lane]?.isResting = isResting
        case .within(_, let change): apply(change)
        case .addSection, .renameSection, .removeSection, .order, .unroll: break
        }
    }

    /// Makes it longer or shorter.
    mutating func fit(_ beats: Double) {
        let beats = min(max((beats / Self.beatsPerBar).rounded(), 1) * Self.beatsPerBar, Self.lengths.upperBound), old = length
        guard beats != old else { return }
        length = beats
        for lane in tracks.keys { tracks[lane]?.fit(from: old, to: beats, at: tempo) }
    }

    mutating func lay(_ lane: Lane, _ blocks: [Block]) { tracks[lane]?.lay(blocks, in: length) }

    /// The part of it between two beats, as a loop of its own.
    public func part(from: Double, to: Double) -> Song {
        var part = self
        part.length = to - from
        part.chords = chords.heard(from: from, to: to, in: length)
        for (lane, track) in tracks { part.tracks[lane]?.lay(track.blocks(in: length, at: tempo).compactMap { $0.cut(from: from, to: to)?.moved(by: -from) }, in: part.length) }
        return part
    }

    /// Whoever gives a track something to play wants to hear it.
    private mutating func wake(_ lane: Lane) { tracks[lane]?.isResting = false }
}

/// The smallest things that can happen to a song.
///
/// How a track sounds is the same in all of its sections. What it plays, and the chords, are about one of them: the first,
/// unless the change says `within` which.
public enum Change: Hashable, Codable, Sendable {
    case add(Lane, Track)
    case remove(Lane)
    case instrument(Lane, Instrument)
    /// A sound that somebody made, in place of an instrument.
    case sound(Lane, OwnSound)
    case timbre(Lane, Timbre)
    /// Puts notes in the place of those that start between two beats. An empty range only adds.
    case write(Lane, [Note], from: Double, to: Double)
    /// Where a track plays in its section, and what. This takes the place of everything it has there.
    case lay(Lane, [Block])
    case effect(Lane, Effect, Double)
    case level(Lane, Double)
    case pan(Lane, Double)
    case mute(Lane, Bool)
    case tempo(Double)
    case chords([Chord])
    /// Another recording, or another voice for the one there is.
    case vocal(Lane, Vocal)
    case plugIns(Lane, [PlugIn])
    /// Another part of a sound file, or another one.
    case clip(Lane, Clip)
    /// Leaves a track out of a section, or lets it in again. It keeps what it has to play.
    case rest(Lane, Bool)
    /// The same change, in this section only.
    indirect case within(SongForm.Section.ID, Change)
    /// One more section, at the end of the order. It starts as a copy of another one, or with nothing to play.
    case addSection(SongForm.Section.ID, name: String, like: SongForm.Section.ID?)
    case renameSection(SongForm.Section.ID, String)
    case removeSection(SongForm.Section.ID)
    case order([SongForm.Turn])
    /// How many beats the section has.
    case length(Double)
    /// Makes a section of its own out of every place in the order, so that each of them can be changed without the others. The new
    /// ones are numbered from this on.
    case unroll(from: SongForm.Section.ID)

    /// The track it is about. The chords, the tempo and the sections belong to the whole song.
    public var lane: Lane? {
        switch self {
        case .add(let lane, _), .remove(let lane), .instrument(let lane, _), .sound(let lane, _), .timbre(let lane, _), .write(let lane, _, _, _), .lay(let lane, _),
             .effect(let lane, _, _), .level(let lane, _), .pan(let lane, _), .mute(let lane, _), .vocal(let lane, _), .plugIns(let lane, _),
             .clip(let lane, _), .rest(let lane, _): lane
        case .within(_, let change): change.lane
        case .tempo, .chords, .addSection, .renameSection, .removeSection, .order, .length, .unroll: nil
        }
    }

    /// The sound of somebody's own that a track gets with it.
    var ownSound: OwnSound? {
        switch self {
        case .add(_, let track): track.sound
        case .sound(_, let sound): sound
        case .within(_, let change): change.ownSound
        default: nil
        }
    }

    /// The instrument that a track gets with it.
    var instrument: Instrument? {
        switch self {
        case .add(_, let track): track.instrument
        case .instrument(_, let instrument): instrument
        case .sound(_, let sound): sound.instrument
        case .within(_, let change): change.instrument
        default: nil
        }
    }

    /// The section it is about. Nil if it is about all of them.
    public var section: SongForm.Section.ID? {
        switch self {
        case .within(let id, _), .addSection(let id, _, _), .renameSection(let id, _), .removeSection(let id): id
        default: isForOneSection ? SongForm.first : nil
        }
    }

    /// The change itself, in whatever section it is.
    public var plain: Change { if case .within(_, let change) = self { change.plain } else { self } }

    /// It is about the sections and their order, and not about what is heard in them.
    public var isAboutOrder: Bool {
        switch self {
        case .addSection, .renameSection, .removeSection, .order, .length, .unroll: true
        case .within(_, let change): change.isAboutOrder
        default: false
        }
    }

    /// It is about what is played, and every section has its own.
    var isForOneSection: Bool {
        switch self {
        case .add, .write, .lay, .chords, .vocal, .clip, .rest, .length, .within: true
        default: false
        }
    }

    /// The same change in another section. One that is about the whole song stays as it is.
    public func within(_ id: SongForm.Section.ID) -> Change {
        if case .within = self { return self }
        return isForOneSection && id != SongForm.first ? .within(id, self) : self
    }

    /// It makes no difference any more once the other change is made after it.
    public func isLike(_ other: Change) -> Bool {
        switch (self, other) {
        case (.level(let a, _), .level(let b, _)), (.pan(let a, _), .pan(let b, _)), (.mute(let a, _), .mute(let b, _)),
             (.instrument(let a, _), .instrument(let b, _)), (.instrument(let a, _), .sound(let b, _)), (.sound(let a, _), .instrument(let b, _)), (.sound(let a, _), .sound(let b, _)), (.timbre(let a, _), .timbre(let b, _)),
             (.vocal(let a, _), .vocal(let b, _)), (.plugIns(let a, _), .plugIns(let b, _)), (.clip(let a, _), .clip(let b, _)), (.rest(let a, _), .rest(let b, _)): a == b
        case (.effect(let a, let x, _), .effect(let b, let y, _)): a == b && x == y
        case (.write(let a, _, let from, let to), .write(let b, _, let first, let end)): a == b && first <= from && to <= end
        case (.lay(let a, _), .lay(let b, _)), (.write(let a, _, _, _), .lay(let b, _)): a == b
        case (.within(let a, let change), .within(let b, let other)): a == b && change.isLike(other)
        case (.renameSection(let a, _), .renameSection(let b, _)): a == b
        case (.tempo, .tempo), (.chords, .chords), (.order, .order), (.length, .length): true
        default: false
        }
    }

    // What the parts are called in a song file.
    private enum AddCodingKeys: String, CodingKey { case _0 = "lane", _1 = "track" }
    private enum RemoveCodingKeys: String, CodingKey { case _0 = "lane" }
    private enum InstrumentCodingKeys: String, CodingKey { case _0 = "lane", _1 = "to" }
    private enum SoundCodingKeys: String, CodingKey { case _0 = "lane", _1 = "to" }
    private enum TimbreCodingKeys: String, CodingKey { case _0 = "lane", _1 = "to" }
    private enum WriteCodingKeys: String, CodingKey { case _0 = "lane", _1 = "notes", from, to }
    private enum LayCodingKeys: String, CodingKey { case _0 = "lane", _1 = "blocks" }
    private enum LengthCodingKeys: String, CodingKey { case _0 = "to" }
    private enum EffectCodingKeys: String, CodingKey { case _0 = "lane", _1 = "effect", _2 = "to" }
    private enum LevelCodingKeys: String, CodingKey { case _0 = "lane", _1 = "to" }
    private enum PanCodingKeys: String, CodingKey { case _0 = "lane", _1 = "to" }
    private enum MuteCodingKeys: String, CodingKey { case _0 = "lane", _1 = "to" }
    private enum TempoCodingKeys: String, CodingKey { case _0 = "to" }
    private enum ChordsCodingKeys: String, CodingKey { case _0 = "to" }
    private enum VocalCodingKeys: String, CodingKey { case _0 = "lane", _1 = "to" }
    private enum PlugInsCodingKeys: String, CodingKey { case _0 = "lane", _1 = "to" }
    private enum ClipCodingKeys: String, CodingKey { case _0 = "lane", _1 = "to" }
    private enum RestCodingKeys: String, CodingKey { case _0 = "lane", _1 = "to" }
    private enum WithinCodingKeys: String, CodingKey { case _0 = "section", _1 = "change" }
    private enum AddSectionCodingKeys: String, CodingKey { case _0 = "section", name, like }
    private enum RenameSectionCodingKeys: String, CodingKey { case _0 = "section", _1 = "to" }
    private enum RemoveSectionCodingKeys: String, CodingKey { case _0 = "section" }
    private enum OrderCodingKeys: String, CodingKey { case _0 = "to" }
}

// MARK: - The gist of a long one

extension Song {
    /// Nobody has to hear more than this of a section to know what it sounds like. In beats.
    static let gist = 32.0

    /// The bars that tell most about a long section: where most tracks play, and above all this one. All of it, if it isn't long.
    public func gist(for lane: Lane? = nil) -> Range<Double> {
        guard length > Self.gist else { return 0..<length }
        let bar = Self.beatsPerBar, count = Int((length / bar).rounded(.up)), width = Int(Self.gist / bar)
        var busy = [Double](repeating: 0, count: count)
        for (other, track) in tracks where track.isPlaying && !track.mix.isMuted {
            var bars = Set<Int>()
            func mark(_ from: Double, _ to: Double) {
                let first = max(Int(from / bar), 0), last = min(Int(((to - 0.001) / bar).rounded(.down)), count - 1)
                if first <= last { bars.formUnion(first...last) }
            }
            for note in track.notes { mark(note.beat, note.beat + max(note.length, 0.01)) }
            if track.vocal != nil || track.clip != nil { for block in track.blocks(in: length, at: tempo) { mark(block.start, block.end) } }
            for index in bars { busy[index] += other == lane ? 100 : 1 }
        }
        var best = 0, most = -1.0
        for start in stride(from: 0, through: count - width, by: 4) {
            let sum = busy[start..<start + width].reduce(0, +)
            if sum > most { (best, most) = (start, sum) }
        }
        return Double(best) * bar..<Double(best) * bar + Self.gist
    }
}
