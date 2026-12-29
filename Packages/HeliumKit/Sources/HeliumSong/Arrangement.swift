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
        /// How the sound file runs along, if it plays one. A voice has it too, unless it goes round with the usual loop.
        public var reel: Reel?
        /// Its notes are counted from this beat on, and after `period` beats they come again.
        public var origin = 0.0
        public var period = Song.beats

        /// Its notes go round with the usual loop, which began with the song.
        var isUsual: Bool { origin == 0 && period == Song.beats }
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
        /// Its first chord begins on this beat, or on one that is a whole number of loops later.
        public var origin = 0.0
        public var length = Song.beats
    }

    /// One part after another on each lane.
    private var lanes = [[Part]](repeating: [], count: Lane.count)
    public private(set) var paces = [Pace(from: -.infinity, tempo: Song.defaultTempo)]
    public private(set) var moods = [Mood(from: -.infinity, harmony: Harmony())]
    public private(set) var stretches: [Stretch] = []
    /// Where the song is over. A loop has no end.
    public private(set) var end = Double.infinity
    /// Other beats on which something ends or begins as everybody can see it coming, such as a block in the middle of a section.
    private var seams: Set<Double> = []
    /// Up to here, everything is laid out. A loop with blocks of sound files in it needs more of them as it goes on.
    public private(set) var horizon = Double.infinity

    public init(tempo: Double = Song.defaultTempo) {
        paces = [Pace(from: -.infinity, tempo: tempo)]
    }

    /// A loop that has been playing for as long as anyone can remember.
    public init(always song: Song) {
        paces = [Pace(from: -.infinity, tempo: song.tempo)]
        moods = [Mood(from: -.infinity, harmony: song.harmony, length: song.length)]
        for lane in Lane.allCases {
            guard let track = song.tracks[lane].map(\.heard) else { continue }
            if track.needsReels { continue }
            let reel = track.clip.map { Reel(start: $0.beat, period: $0.period(at: song.tempo, in: song.length)) }
            lanes[lane.rawValue] = [Part(lane: lane, track: track, from: -.infinity, to: .infinity, reel: reel, period: song.length)]
        }
        for (lane, track) in song.tracks where track.heard.needsReels {
            for round in -1..<Int((8 * Self.reach / song.length).rounded(.up)) {
                lay(lane, track.heard, in: song, from: Double(round) * song.length, since: Double(round) * song.length)
            }
            horizon = 8 * Self.reach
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
        var beat = start, section = SongForm.first, since = start
        for index in session.steps.indices where session.steps[index].isOn {
            let form = session.form(after: index + 1), last = section
            section = session.steps[index].changes.last?.section ?? section
            if section != last { since = beat }
            loop(form.order.firstIndex { $0.section == section } ?? 0, of: form, since: since, at: beat)
            beat += spacing
        }
    }

    // MARK: - What plays from a beat on

    /// Goes round and round with one turn of a song, which began on the beat `since`. A sound file that is longer than the
    /// song takes the rounds it needs.
    public mutating func loop(_ turn: Int, of form: SongForm, since: Double? = nil, at beat: Double, isEdit: Bool = false) {
        let section = form.section(in: turn), beats = form.beats(of: turn), length = section.loop.length, since = since ?? (beat / length).rounded(.down) * length, running = form.running(into: turn)
        var song = section.loop, reels: [Lane: Reel] = [:]
        for (lane, track) in song.tracks where !track.isResting {
            // Of a file that runs on through the song, only the part that belongs to this turn is heard.
            guard let clip = running[lane]?.clip ?? track.clip, clip.runsOn, form.order.count > 1, track.blocks.isEmpty else { continue }
            song.tracks[lane]?.clip = clip
            reels[lane] = Reel(start: since, passed: (running[lane]?.passed ?? 0) - clip.beat, period: beats.upperBound - beats.lowerBound)
        }
        horizon = .infinity
        change(to: song, at: beat, isEdit: isEdit, reels: reels, since: since)
        let round = since + ((beat - since) / length).rounded(.down) * length
        for lane in song.tracks.keys where song.tracks[lane]?.heard.needsReels == true {
            horizon = beat + Self.reach
            for next in stride(from: round + length, to: horizon, by: length) { lay(lane, song.tracks[lane]!.heard, in: song, from: next, since: next) }
        }
        note(Stretch(from: beat, section: section.id, name: section.name, turn: turn))
        end = .infinity
    }

    /// How far ahead a loop is laid out, if it has to be. Minutes, so that it isn't often.
    private static let reach = 512.0

    /// Plays a song in its order, up to its end. Its first beat is, or was, at `start`. If it is over already, it ends on `beat`.
    public mutating func play(_ form: SongForm, since start: Double, at beat: Double, isEdit: Bool = false) {
        end = max(start + form.beats, min(beat, end))
        horizon = .infinity
        for turn in form.order.indices {
            let beats = form.beats(of: turn), section = form.section(in: turn), begin = start + beats.lowerBound, from = max(begin, beat)
            guard start + beats.upperBound > beat else { continue }
            let running = form.running(into: turn)
            var song = section.loop, reels: [Lane: Reel] = [:]
            for (lane, track) in song.tracks where !track.isResting && track.blocks.isEmpty {
                if let (clip, passed) = running[lane] {
                    song.tracks[lane]?.clip = clip
                    reels[lane] = Reel(start: begin - passed + clip.beat)
                } else if let clip = track.clip {
                    reels[lane] = Reel(start: begin + clip.beat, period: clip.runsOn ? .infinity : clip.period(at: form.tempo, in: song.length))
                }
            }
            change(to: song, at: from, isEdit: isEdit && from == beat, reels: reels, since: begin)
            let round = begin + ((from - begin) / song.length).rounded(.down) * song.length
            for lane in song.tracks.keys where song.tracks[lane]?.needsReels == true {
                for next in stride(from: round + song.length, to: start + beats.upperBound, by: song.length) { lay(lane, song.tracks[lane]!, in: song, from: next, since: next) }
            }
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
    /// `since` is a beat on which it began, or would have.
    public mutating func change(to song: Song, at beat: Double, isEdit: Bool = false, reels: [Lane: Reel] = [:], since: Double = 0) {
        seams = seams.filter { $0 < beat }
        paces.removeAll { $0.from >= beat }
        if paces.last?.tempo != song.tempo { paces.append(Pace(from: paces.isEmpty ? -.infinity : beat, tempo: song.tempo)) }
        for lane in Lane.allCases { change(lane, to: song.tracks[lane], in: song, at: beat, isEdit: isEdit, reel: reels[lane], since: since) }
        moods.removeAll { $0.from >= beat }
        let harmony = song.harmony
        let origin = Self.origin(since, song.length)
        if moods.last.map({ $0.harmony != harmony || $0.origin != origin || $0.length != song.length }) ?? true { moods.append(Mood(from: moods.isEmpty ? -.infinity : beat, harmony: harmony, origin: origin, length: song.length)) }
    }

    /// The first beat from 0 on that a loop could have begun on.
    private static func origin(_ since: Double, _ length: Double) -> Double {
        let origin = since.truncatingRemainder(dividingBy: length)
        return origin < 0 ? origin + length : origin
    }

    /// Changes a single track, and leaves the others to what they are doing.
    public mutating func change(_ lane: Lane, to track: Track?, in song: Song = Song(), at beat: Double, isEdit: Bool = false, reel: Reel? = nil, since: Double = 0) {
        if let track, track.heard.needsReels { return lay(lane, track.heard, in: song, from: beat, since: since, isEdit: isEdit) }
        // The usual loop is so long that a voice just fits into it.
        let origin = Self.origin(since, song.length), turned = Self.origin(since, Song.beats)
        let voice = track?.vocal != nil && track?.isResting == false && turned != 0 ? Reel(start: turned, period: Song.beats) : nil
        change(lane, to: track, at: beat, isEdit: isEdit, reel: reel ?? voice, origin: origin, period: song.length)
    }

    /// The blocks of a voice or of sound files, one after another, in a round of the loop that began on `since`.
    private mutating func lay(_ lane: Lane, _ track: Track, in song: Song, from beat: Double, since: Double, isEdit: Bool = false) {
        let round = since + ((beat - since) / song.length).rounded(.down) * song.length
        var silent = track.silent, place = beat
        silent.isResting = track.isResting
        func rest(until end: Double) {
            guard end - place > 0.001 else { return }
            change(lane, to: silent, at: place, isEdit: isEdit && place == beat, origin: Self.origin(since, song.length), period: song.length)
        }
        for block in track.blocks {
            let from = round + block.start, to = round + block.end
            guard to > beat + 0.001 else { continue }
            if from > place { rest(until: from) }
            place = max(from, place)
            var part = silent
            (part.vocal, part.clip) = (block.vocal, block.clip)
            let reel = Reel(start: from, passed: block.offset - (block.clip?.beat ?? 0), period: block.vocal != nil ? Song.beats : block.clip?.every ?? .infinity)
            change(lane, to: part, at: place, isEdit: isEdit && place == beat, reel: reel, origin: Self.origin(since, song.length), period: song.length)
            if place > beat { seams.insert(place) }
            place = to
            seams.insert(to)
        }
        rest(until: round + song.length)
    }

    private mutating func change(_ lane: Lane, to track: Track?, at beat: Double, isEdit: Bool, reel: Reel? = nil, origin: Double, period: Double) {
        let index = lane.rawValue, track = track.map(\.heard), same = lanes[index].first { $0.from == beat }
        lanes[index].removeAll { $0.from >= beat }
        let playing = lanes[index].last.flatMap { $0.to >= beat ? $0 : nil }, reel = track?.clip.map { reel ?? self.reel(for: $0, at: beat, after: playing, origin: origin, length: period) } ?? (track?.vocal == nil ? nil : reel)
        // Where nothing is played, it makes no difference how it is counted.
        let (origin, period) = track?.notes.isEmpty != false ? (0, Song.beats) : (origin, period)
        if let playing {
            let carriesOn = playing.track == track && playing.reel == reel && playing.origin == origin && playing.period == period
            lanes[index][lanes[index].count - 1].to = carriesOn ? .infinity : beat
            if carriesOn { return }
        }
        guard let track else { return }
        // What began on this very beat anyway doesn't become an edit because of others.
        let isEdit = same.map { $0.track == track && $0.reel == reel ? $0.isEdit : isEdit } ?? isEdit
        lanes[index].append(Part(lane: lane, track: track, from: beat, to: .infinity, isEdit: isEdit, reel: reel, origin: origin, period: period))
    }

    /// A file that plays already runs on, whatever else changes about its track. Another one begins with the loop: with this
    /// round if it fits in, and with the next one if it is longer, or its start would be lost.
    private func reel(for clip: Clip, at beat: Double, after playing: Part?, origin: Double, length: Double) -> Reel {
        let period = clip.period(at: paces.last?.tempo ?? Song.defaultTempo, in: length)
        if let reel = playing?.reel, let old = playing?.track.clip, old.audio == clip.audio, old.from == clip.from, reel.passed == 0 {
            return Reel(start: reel.start - old.beat + clip.beat, period: period)
        }
        return Reel(start: origin + ((beat - origin) / length).rounded(period > length ? .up : .down) * length + clip.beat, period: period)
    }

    /// Forgets what was over before a beat.
    public mutating func forget(before beat: Double) {
        for index in lanes.indices { lanes[index].removeAll { $0.to < beat } }
        let current = paces.lastIndex { $0.from <= beat } ?? 0
        paces.removeFirst(current)
        moods.removeFirst(moods.lastIndex { $0.from <= beat } ?? 0)
        stretches.removeFirst(stretches.lastIndex { $0.from <= beat } ?? 0)
        seams = seams.filter { $0 >= beat }
    }

    // MARK: - What plays when

    /// Everything that is played, lane by lane.
    public var parts: [Part] { lanes.flatMap(\.self) }
    public subscript(lane: Lane) -> [Part] { lanes[lane.rawValue] }

    /// The section that plays at one moment.
    public func stretch(at beat: Double) -> Stretch? { stretches.last { $0.from <= beat } }

    /// How the section came that begins on this beat, if one does. The end of a song is planned too.
    public func arrival(at beat: Double) -> Stretch.Arrival? { beat == end ? .planned : stretches.first { $0.from == beat }?.arrival ?? (seams.contains(beat) ? .planned : nil) }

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

// MARK: - Rounds of the usual length

extension Arrangement {
    /// The same music around a beat, in pages of sixteen beats. That is one turn of the ring, and whoever draws it then only has to know
    /// loops of that length. A longer loop is one page after another, and everybody can see the next one coming.
    public func paged(around beat: Double) -> Arrangement {
        let usual = Song.beats, reach = 3 * usual
        guard lanes.contains(where: { $0.contains { !$0.isUsual } }) || moods.contains(where: { $0.origin != 0 || $0.length != usual }) else { return self }
        var paged = self
        for index in lanes.indices where lanes[index].contains(where: { !$0.isUsual }) {
            paged.lanes[index] = lanes[index].filter { $0.to > beat - reach && $0.from < beat + reach }.flatMap { part -> [Part] in
                guard !part.isUsual else { return [part] }
                let first = max(part.from, part.origin + ((beat - reach - part.origin) / usual).rounded(.down) * usual), last = min(part.to, beat + reach)
                let notes = part.track.notes.sorted { $0.beat < $1.beat }
                var pages: [Part] = [], from = first
                while from < last {
                    let to = min(part.origin + (((from - part.origin) / usual + 1e-9).rounded(.down) + 1) * usual, part.to)
                    var page = part
                    (page.from, page.to, page.origin, page.period) = (from, to, 0, usual)
                    page.track.notes = Self.notes(notes, of: part, from: from, to: from + usual)
                    if let before = pages.last, before.track.notes == page.track.notes {
                        pages[pages.count - 1].to = to
                    } else {
                        if !pages.isEmpty { (page.isEdit, _) = (false, paged.seams.insert(from)) }
                        pages.append(page)
                    }
                    from = to
                }
                if part.from < first, !pages.isEmpty { paged.seams.insert(first) }
                if last < part.to, !pages.isEmpty { pages[pages.count - 1].to = part.to }
                return pages
            }
        }
        paged.moods = moods.indices.flatMap { index -> [Mood] in
            let mood = moods[index], end = index + 1 < moods.count ? moods[index + 1].from : .infinity
            guard mood.origin != 0 || mood.length != usual, !mood.harmony.chords.isEmpty else { return [mood] }
            guard end > beat - reach, mood.from < beat + reach else { return [] }
            var pages: [Mood] = [], from = max(mood.from, mood.origin + ((beat - reach - mood.origin) / usual).rounded(.down) * usual)
            while from < min(end, beat + reach) {
                let harmony = Harmony(key: mood.harmony.key, chords: Self.chords(of: mood, from: from))
                if pages.last?.harmony != harmony { pages.append(Mood(from: pages.isEmpty && index == 0 ? -.infinity : from, harmony: harmony)) }
                from = mood.origin + (((from - mood.origin) / usual + 1e-9).rounded(.down) + 1) * usual
            }
            return pages
        }
        if paged.moods.isEmpty { paged.moods = [Mood(from: -.infinity, harmony: Harmony())] }
        return paged
    }

    /// The notes that a part plays between two beats of the song, counted as if it were a loop of the usual length.
    private static func notes(_ notes: [Note], of part: Part, from: Double, to: Double) -> [Note] {
        guard !notes.isEmpty else { return [] }
        var heard: [Note] = []
        for round in Int(((from - part.origin) / part.period).rounded(.down))...Int(((to - part.origin) / part.period).rounded(.up)) {
            for var note in notes {
                let beat = part.origin + Double(round) * part.period + note.beat
                guard beat >= from - 1e-6, beat < to - 1e-6 else { continue }
                note.beat = beat.truncatingRemainder(dividingBy: Song.beats)
                if note.beat < 0 { note.beat += Song.beats }
                heard.append(note)
            }
        }
        return heard
    }

    /// What a voice sings along to at a beat. It goes round once every sixteen beats, and one of its rounds began on `first`.
    public func harmony(at beat: Double, first: Double) -> Harmony {
        guard let mood = moods.last(where: { $0.from <= beat }) else { return Harmony() }
        guard mood.length != Song.beats || mood.origin != first, !mood.harmony.chords.isEmpty, beat.isFinite else { return mood.harmony }
        let from = first + ((beat - first) / Song.beats + 1e-9).rounded(.down) * Song.beats
        return Harmony(key: mood.harmony.key, chords: Self.chords(of: mood, from: from, isTurned: false))
    }

    /// The chords of the sixteen beats from here on, in the same way.
    private static func chords(of mood: Mood, from: Double, isTurned: Bool = true) -> [Chord] {
        let usual = Song.beats, chords = mood.harmony.chords.filter { $0.beats > 0 }
        var pieces: [Chord] = []
        // Where every chord begins, once more from the start with each round.
        var place = from
        while place < from + usual - 1e-6 {
            var passed = (place - mood.origin).truncatingRemainder(dividingBy: mood.length)
            if passed < 0 { passed += mood.length }
            let rest = mood.length - passed, loop = chords.reduce(0) { $0 + $1.beats }
            var within = passed.truncatingRemainder(dividingBy: loop), index = 0
            while within >= chords[index].beats - 1e-6 { (within, index) = (max(within - chords[index].beats, 0), (index + 1) % chords.count) }
            let length = min(chords[index].beats - within, rest, from + usual - place)
            pieces.append(Chord(name: chords[index].name, beats: length))
            place += length
        }
        guard isTurned else { return pieces }
        // A loop of the usual length began on a multiple of it, so the end of this one comes first.
        var turned: [Chord] = [], early: [Chord] = [], beat = 0.0
        let turn = from.truncatingRemainder(dividingBy: usual), split = usual - (turn < 0 ? turn + usual : turn)
        for piece in pieces {
            let end = beat + piece.beats, before = min(max(split - beat, 0), piece.beats)
            if before > 1e-6 { early.append(Chord(name: piece.name, beats: before)) }
            if piece.beats - before > 1e-6 { turned.append(Chord(name: piece.name, beats: piece.beats - before)) }
            beat = end
        }
        return turned + early
    }
}
