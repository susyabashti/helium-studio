/// Which track plays on each ring, and when. The sound and the picture both read this, so they always agree.
public struct Arrangement: Hashable, Sendable {
    public struct Part: Hashable, Sendable {
        public var lane: Lane
        /// What it is while it is heard. One that rests has nothing to play.
        public var track: Track
        /// Beats since the song started. `to` is not included.
        public var from: Double
        public var to: Double
        /// This is the part before it, corrected by hand, and not another idea.
        public var isEdit = false
        /// How the sound file runs along, if it plays one.
        public var reel: Reel?
    }

    /// How a sound file runs along with the song. Notes go round with the loop, but a file can be longer than that.
    public struct Reel: Hashable, Sendable {
        /// The beat it is let go on. It can lie ahead.
        public var start: Double
        /// How many beats of it are over by then. Below 0 there is a pause before it begins.
        public var passed = 0.0
        /// After so many beats it is back at where it was let go.
        public var period = Double.infinity

        /// How many beats into it the song is at a beat. Nil before it is let go.
        public func place(at beat: Double) -> Double? {
            beat < start ? nil : passed + (period.isFinite ? (beat - start).truncatingRemainder(dividingBy: period) : beat - start)
        }
    }

    /// From `from` on, this section plays.
    public struct Stretch: Hashable, Sendable {
        public var from: Double
        public var section: SongForm.Section.ID
        public var name: String
        /// Its place in the order.
        public var turn: Int
        public var arrival = Arrival.first

        public enum Arrival: Hashable, Sendable {
            /// It is what the music began with.
            case first
            /// Somebody went there from another section.
            case chosen
            /// This is how the song goes.
            case planned
        }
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

    /// One part after another on each lane.
    private var lanes = [[Part]](repeating: [], count: Lane.count)
    public private(set) var paces = [Pace(from: -.infinity, tempo: Song.defaultTempo)]
    public private(set) var moods = [Mood(from: -.infinity, harmony: Harmony())]
    public private(set) var stretches: [Stretch] = []
    /// Where the song is over. A loop has no end.
    public private(set) var end = Double.infinity

    public init(tempo: Double = Song.defaultTempo) {
        paces = [Pace(from: -.infinity, tempo: tempo)]
    }

    /// A loop that has been playing for as long as anyone can remember.
    public init(always song: Song) {
        paces = [Pace(from: -.infinity, tempo: song.tempo)]
        moods = [Mood(from: -.infinity, harmony: song.harmony)]
        for lane in Lane.allCases {
            guard let track = song.tracks[lane].map(\.heard) else { continue }
            lanes[lane.rawValue] = [Part(lane: lane, track: track, from: -.infinity, to: .infinity, reel: track.clip.map { Reel(start: $0.beat, period: $0.period(at: song.tempo)) })]
        }
    }

    /// A song in its order, from the first beat to the last.
    public init(_ form: SongForm) {
        self.init(tempo: form.tempo)
        play(form, since: 0, at: 0)
    }

    /// A session told from the start: its steps arrive one after another, `spacing` beats apart. The loop that goes round is
    /// the one that the step is about.
    public init(_ session: Session, from start: Double, spacing: Double) {
        paces = [Pace(from: -.infinity, tempo: session.song(after: 1).tempo)]
        var beat = start, section = SongForm.first
        for index in session.steps.indices where session.steps[index].isOn {
            let form = session.form(after: index + 1)
            section = session.steps[index].changes.last?.section ?? section
            loop(form.order.firstIndex { $0.section == section } ?? 0, of: form, at: beat)
            beat += spacing
        }
    }

    // MARK: - What plays from a beat on

    /// Goes round and round with one turn of a song, which began on the beat `since`. A sound file that is longer than the
    /// song takes the rounds it needs.
    public mutating func loop(_ turn: Int, of form: SongForm, since: Double? = nil, at beat: Double, isEdit: Bool = false) {
        let section = form.section(in: turn), beats = form.beats(of: turn), since = since ?? (beat / Song.beats).rounded(.down) * Song.beats, running = form.running(into: turn)
        var song = section.loop, reels: [Lane: Reel] = [:]
        for (lane, track) in song.tracks where !track.isResting {
            // Of a file that runs on through the song, only the part that belongs to this turn is heard.
            guard let clip = running[lane]?.clip ?? track.clip, clip.runsOn, form.order.count > 1 else { continue }
            song.tracks[lane]?.clip = clip
            reels[lane] = Reel(start: since, passed: (running[lane]?.passed ?? 0) - clip.beat, period: beats.upperBound - beats.lowerBound)
        }
        change(to: song, at: beat, isEdit: isEdit, reels: reels)
        note(Stretch(from: beat, section: section.id, name: section.name, turn: turn))
        end = .infinity
    }

    /// Plays a song in its order, up to its end. Its first beat is, or was, at `start`. If it is over already, it ends on `beat`.
    public mutating func play(_ form: SongForm, since start: Double, at beat: Double, isEdit: Bool = false) {
        end = max(start + form.beats, min(beat, end))
        for turn in form.order.indices {
            let beats = form.beats(of: turn), section = form.section(in: turn), begin = start + beats.lowerBound, from = max(begin, beat)
            guard start + beats.upperBound > beat else { continue }
            let running = form.running(into: turn)
            var song = section.loop, reels: [Lane: Reel] = [:]
            for (lane, track) in song.tracks where !track.isResting {
                if let (clip, passed) = running[lane] {
                    song.tracks[lane]?.clip = clip
                    reels[lane] = Reel(start: begin - passed + clip.beat)
                } else if let clip = track.clip {
                    reels[lane] = Reel(start: begin + clip.beat, period: clip.runsOn ? .infinity : clip.period(at: form.tempo))
                }
            }
            change(to: song, at: from, isEdit: isEdit && from == beat, reels: reels)
            note(Stretch(from: from, section: section.id, name: section.name, turn: turn, arrival: from == begin ? .planned : .first))
        }
        var silence = Song()
        silence.tempo = form.tempo
        change(to: silence, at: max(end, beat))
    }

    private mutating func note(_ stretch: Stretch) {
        var stretch = stretch
        stretches.removeAll { $0.from >= stretch.from }
        if let last = stretches.last {
            if (last.section, last.name, last.turn) == (stretch.section, stretch.name, stretch.turn) { return }
            if stretch.arrival == .first { stretch.arrival = .chosen }
        }
        stretches.append(stretch)
    }

    /// From `beat` on, play this loop instead. Tracks that stay the same carry on untouched.
    public mutating func change(to song: Song, at beat: Double, isEdit: Bool = false, reels: [Lane: Reel] = [:]) {
        paces.removeAll { $0.from >= beat }
        if paces.last?.tempo != song.tempo { paces.append(Pace(from: paces.isEmpty ? -.infinity : beat, tempo: song.tempo)) }
        for lane in Lane.allCases { change(lane, to: song.tracks[lane], at: beat, isEdit: isEdit, reel: reels[lane]) }
        moods.removeAll { $0.from >= beat }
        let harmony = song.harmony
        if moods.last?.harmony != harmony { moods.append(Mood(from: moods.isEmpty ? -.infinity : beat, harmony: harmony)) }
    }

    /// Changes a single track, and leaves the others to what they are doing.
    public mutating func change(_ lane: Lane, to track: Track?, at beat: Double, isEdit: Bool = false, reel: Reel? = nil) {
        let index = lane.rawValue, track = track.map(\.heard), same = lanes[index].first { $0.from == beat }
        lanes[index].removeAll { $0.from >= beat }
        let playing = lanes[index].last.flatMap { $0.to >= beat ? $0 : nil }, reel = track?.clip.map { reel ?? self.reel(for: $0, at: beat, after: playing) }
        if let playing {
            let carriesOn = playing.track == track && playing.reel == reel
            lanes[index][lanes[index].count - 1].to = carriesOn ? .infinity : beat
            if carriesOn { return }
        }
        guard let track else { return }
        // What began on this very beat anyway doesn't become an edit because of others.
        let isEdit = same.map { $0.track == track && $0.reel == reel ? $0.isEdit : isEdit } ?? isEdit
        lanes[index].append(Part(lane: lane, track: track, from: beat, to: .infinity, isEdit: isEdit, reel: reel))
    }

    /// A file that plays already runs on, whatever else changes about its track. Another one begins with the loop: with this
    /// round if it fits in, and with the next one if it is longer, or its start would be lost.
    private func reel(for clip: Clip, at beat: Double, after playing: Part?) -> Reel {
        let period = clip.period(at: paces.last?.tempo ?? Song.defaultTempo)
        if let reel = playing?.reel, let old = playing?.track.clip, old.audio == clip.audio, old.from == clip.from, reel.passed == 0 {
            return Reel(start: reel.start - old.beat + clip.beat, period: period)
        }
        return Reel(start: (beat / Song.beats).rounded(period > Song.beats ? .up : .down) * Song.beats + clip.beat, period: period)
    }

    /// Forgets what was over before a beat.
    public mutating func forget(before beat: Double) {
        for index in lanes.indices { lanes[index].removeAll { $0.to < beat } }
        let current = paces.lastIndex { $0.from <= beat } ?? 0
        paces.removeFirst(current)
        moods.removeFirst(moods.lastIndex { $0.from <= beat } ?? 0)
        stretches.removeFirst(stretches.lastIndex { $0.from <= beat } ?? 0)
    }

    // MARK: - What plays when

    /// Everything that is played, lane by lane.
    public var parts: [Part] { lanes.flatMap(\.self) }
    public subscript(lane: Lane) -> [Part] { lanes[lane.rawValue] }

    /// The section that plays at one moment.
    public func stretch(at beat: Double) -> Stretch? { stretches.last { $0.from <= beat } }

    /// How the section came that begins on this beat, if one does. The end of a song is planned too.
    public func arrival(at beat: Double) -> Stretch.Arrival? { beat == end ? .planned : stretches.first { $0.from == beat }?.arrival }

    /// What voices sing along to at one moment.
    public func harmony(at beat: Double) -> Harmony { moods.last { $0.from <= beat }?.harmony ?? Harmony() }

    /// The tracks heard at one moment.
    public func tracks(at beat: Double) -> [Lane: Track] {
        lanes.joined().reduce(into: [:]) { if $1.from <= beat, beat < $1.to { $0[$1.lane] = $1.track } }
    }

    /// The next bar line that is at least `ahead` beats away.
    public static func nextBar(after beat: Double, ahead: Double = 0.6) -> Double {
        ((beat + ahead) / Song.beatsPerBar).rounded(.up) * Song.beatsPerBar
    }
}
