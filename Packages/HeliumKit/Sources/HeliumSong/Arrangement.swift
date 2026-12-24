/// Which track plays on each ring, and when. The sound and the picture both read this, so they always agree.
public struct Arrangement: Hashable, Sendable {
    public struct Part: Hashable, Sendable {
        public var lane: Lane
        public var track: Track
        /// Beats since the song started. `to` is not included.
        public var from: Double
        public var to: Double
        /// This is the part before it, corrected by hand, and not another idea.
        public var isEdit = false
    }

    /// From `from` on, the song goes at this speed.
    public struct Pace: Hashable, Sendable {
        public var from: Double
        public var tempo: Double
    }

    /// From `from` on, this is what voices sing along to.
    public struct Mood: Hashable, Sendable {
        public var from: Double
        public var harmony: Harmony
    }

    public private(set) var parts: [Part] = []
    public private(set) var paces = [Pace(from: -.infinity, tempo: Song.defaultTempo)]
    public private(set) var moods = [Mood(from: -.infinity, harmony: Harmony())]

    public init(tempo: Double = Song.defaultTempo) {
        paces = [Pace(from: -.infinity, tempo: tempo)]
    }

    /// The whole song, playing for as long as anyone can remember.
    public init(always song: Song) {
        parts = song.tracks.map { Part(lane: $0.key, track: $0.value, from: -.infinity, to: .infinity) }
        paces = [Pace(from: -.infinity, tempo: song.tempo)]
        moods = [Mood(from: -.infinity, harmony: song.harmony)]
    }

    /// A session told from the start: its steps arrive one after another, `spacing` beats apart.
    public init(_ session: Session, from start: Double, spacing: Double) {
        paces = [Pace(from: -.infinity, tempo: session.song(after: 1).tempo)]
        var beat = start
        for index in session.steps.indices where session.steps[index].isOn {
            change(to: session.song(after: index + 1), at: beat)
            beat += spacing
        }
    }

    /// From `beat` on, play this song instead. Tracks that stay the same carry on untouched.
    public mutating func change(to song: Song, at beat: Double, isEdit: Bool = false) {
        for lane in Lane.allCases { change(lane, to: song.tracks[lane], at: beat, isEdit: isEdit) }
        paces.removeAll { $0.from >= beat }
        if paces.last?.tempo != song.tempo { paces.append(Pace(from: paces.isEmpty ? -.infinity : beat, tempo: song.tempo)) }
        moods.removeAll { $0.from >= beat }
        let harmony = song.harmony
        if moods.last?.harmony != harmony { moods.append(Mood(from: moods.isEmpty ? -.infinity : beat, harmony: harmony)) }
    }

    /// Changes a single track, and leaves the others to what they are doing.
    public mutating func change(_ lane: Lane, to track: Track?, at beat: Double, isEdit: Bool = false) {
        parts.removeAll { $0.lane == lane && $0.from >= beat }
        if let playing = parts.lastIndex(where: { $0.lane == lane && $0.to >= beat }) {
            if parts[playing].track == track { return parts[playing].to = .infinity }
            parts[playing].to = beat
        }
        if let track { parts.append(Part(lane: lane, track: track, from: beat, to: .infinity, isEdit: isEdit)) }
    }

    /// Forgets what can no longer be heard or seen, so a long evening doesn't slow the song down.
    public mutating func forget(before beat: Double) {
        parts.removeAll { $0.to < beat }
        let current = paces.lastIndex { $0.from <= beat } ?? 0
        paces.removeFirst(current)
        moods.removeFirst(moods.lastIndex { $0.from <= beat } ?? 0)
    }

    /// The tracks heard at one moment.
    public func tracks(at beat: Double) -> [Lane: Track] {
        parts.reduce(into: [:]) { if $1.from <= beat, beat < $1.to { $0[$1.lane] = $1.track } }
    }

    /// The next bar line that is at least `ahead` beats away.
    public static func nextBar(after beat: Double, ahead: Double = 0.6) -> Double {
        ((beat + ahead) / Song.beatsPerBar).rounded(.up) * Song.beatsPerBar
    }
}
