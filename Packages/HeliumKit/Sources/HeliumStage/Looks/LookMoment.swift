import Foundation
import HeliumSong
import HeliumStageTypes
import simd

/// The part a track plays in a picture. A song can have any number of tracks for each of them, or none.
enum Role { case drums, bass, chords, stabs, shaker, arpeggio, melody, voice }

extension TrackState {
    /// This is the only place where a look depends on which tracks there are.
    var role: Role {
        if !track.instrument.playsNotes { return .voice }
        if track.instrument.isKit { return .drums }
        if track.instrument.isPercussion { return .shaker }
        return switch lane.family {
        case .bass: .bass
        case .chords: .chords
        case .piano: .stabs
        case .lead: .melody
        default: .arpeggio
        }
    }
}

/// What a look knows about one moment: what is playing, who has the floor, and how the person holds it.
///
/// Nearly everything a look draws follows from this, so a picture is the same however the song got there.
struct LookMoment {
    /// Since the picture before this one, and since the stage was opened.
    var seconds = 0.0, time = 0.0
    /// The picture in points. On a wall it is not the shape of the view.
    var size = SIMD2(1280.0, 800.0)
    /// How many pixels one point has, across and down.
    var scale = SIMD2(1.0, 1.0)

    var beat = 0.0, secondsPerBeat = 60 / Song.defaultTempo
    /// 0 paused, 1 playing.
    var live = 1.0
    var tracks: [HeardTrack] = []
    /// What the song says about its key and its chords, and the chords that come of that and of its tracks.
    var harmony = Harmony(), chords: ChordTrack?
    /// Everything that is sung or played as one line, the melody first.
    var lines: [HeardLine] = []

    /// Somebody talks, somebody hums, or the agent works.
    var isTalking = false, isHumming = false, isThinking = false
    /// How loud the person is, and where the light of the agent is on its way round, in turns.
    var level = 0.0, head = 0.0
    /// How far it was turned by hand, in radians to the right and up, and where it was pressed just now, in points from the top left.
    var turn = SIMD2(0.0, 0.0), press: SIMD2<Double>?
    /// How much it moves with the music. 1 is as designed. With less motion asked for, shapes hold still.
    var motion = 1.0, isCalm = false
    /// 1 when it hangs on a wall, where there are no controls to leave room for.
    var onWall = 0.0
    /// How far it has become the timeline, and where the lanes are that it becomes. 0 is the look itself.
    var passage = 0.0, layout: TimelineLayout?

    /// Who has the floor.
    var floor: [Bool] { [isTalking, isHumming, isThinking] }

    /// All tracks with the same part, as if they were one.
    subscript(role: Role) -> Heard { Heard(tracks.filter { $0.role == role }) }

    /// How much there is to see at all.
    var isAnything: Double { min(tracks.reduce(0) { $0 + $1.presence }, 1) }

    /// Every blow has a number of its own, also when the loop comes round again. What it scatters stays where it is by that.
    func number(of hit: Hit) -> Int {
        let loop = ((beat - hit.age / secondsPerBeat - hit.beat) / Song.beats).rounded()
        return Int((loop * Song.beats + hit.beat) * 24)
    }

    /// The chord under the music, if there are any.
    var chord: ChordMoment? { chords?.at(beat) }

    /// The same music a moment later. What was struck rings out, and nothing new is.
    mutating func ringOut(over seconds: Double) {
        (self.seconds, time) = (seconds, time + seconds)
        beat += seconds / secondsPerBeat * live
        for track in tracks.indices {
            for hit in tracks[track].hits.indices { tracks[track].hits[hit].age += seconds }
        }
    }
}

// MARK: - Notes

/// A note that was struck a moment ago.
struct Hit {
    /// Seconds since then, and for how long it is held.
    var age, length: Double
    /// How hard it was struck, and how much of its track there is to see.
    var strength: Double
    var pitch: Int
    var drum: Beat?
    /// Where in the loop it is, and in which row it is drawn.
    var beat, row: Double

    /// The three things that drums do in a picture.
    enum Beat { case kick, clap, hat }

    /// Struck, held, let go. Slow enough that sixteenth notes shimmer instead of flicker.
    func swell(rise: Double = 0.022, fall: Double = 3.2) -> Double {
        let held = min(age, length)
        return (1 - exp(-age / rise)) * (0.45 + 0.55 * exp(-held * 2.2)) * exp(-(age - held) * fall)
    }
}

extension Drum {
    var beat: Hit.Beat {
        switch self {
        case .kick, .tom: .kick
        case .clap, .snare, .crash: .clap
        case .hat, .openHat, .rim, .cowbell: .hat
        }
    }
}

/// A track as a look hears it.
struct HeardTrack {
    var role: Role
    var color: SIMD3<Float>
    /// How much of it there is to see.
    var presence: Double
    /// 0 paused, 1 playing.
    var live: Double
    /// The notes, and the ones that were there before, until all of the new ones have been played.
    var notes, older: [Note]
    /// What the song has in store for it, and the beat that begins on.
    var next: (notes: [Note], beat: Double)?
    /// The beat they arrived on, and seconds since then.
    var arrival, age: Double
    /// The ones that still ring, newest first.
    var hits: [Hit] = []

    /// How loud it sounds right now.
    var loudness: Double { live * hits.reduce(0) { $0 + $1.swell() * $1.strength } }

    /// Notes ring for this long, in seconds.
    static let reach = 6.0

    init(_ track: TrackState, presence: Double, at moment: Moment, live: Double) {
        (role, color, self.presence, self.live) = (track.role, track.look.color, presence, live)
        (notes, older, arrival, age) = (track.track.notes, track.before?.track.notes ?? [], track.arrival, track.age)
        next = track.next.map { ($0.track.notes, $0.from) }
        for (notes, leaf) in [(older, TrackState.Leaf.before), (notes, .now)] {
            for note in notes {
                let since = (moment.beat - note.beat).wrapped(to: Song.beats), seconds = since / moment.beatsPerSecond
                guard seconds <= Self.reach, track.wasHeard(leaf, at: moment.beat - since) else { continue }
                hits.append(Hit(
                    age: seconds, length: note.length / moment.beatsPerSecond, strength: note.velocity * presence,
                    pitch: note.pitch, drum: note.drum?.beat, beat: note.beat, row: note.row ?? (Double(note.pitch) - track.look.middle) / track.look.span
                ))
            }
        }
        hits.sort { $0.age < $1.age }
    }
}

/// Everything that plays the same part.
struct Heard {
    var presence = 0.0, loudness = 0.0
    var hits: [Hit] = []
    /// Seconds since the newest of its notes arrived.
    var age = Double.infinity

    init(_ tracks: [HeardTrack]) {
        for track in tracks {
            presence = max(presence, track.presence)
            loudness += track.loudness
            hits += track.hits
            age = min(age, track.age)
        }
        if tracks.count > 1 { hits.sort { $0.age < $1.age } }
    }

    /// How loud it is, from 0 to 1. A chord of four notes is `full` at more than one of them.
    func level(full: Double = 1) -> Double { min(presence, loudness / full) }

    /// The hits of one kind of drum.
    func beats(_ beat: Hit.Beat) -> [Hit] { hits.filter { $0.drum == beat } }

    /// Notes that are struck together count once.
    var strikes: [Hit] {
        var last = -1.0
        return hits.filter { hit in
            defer { last = hit.age }
            return hit.age - last > 0.004
        }
    }
}

// MARK: - Lines

/// A melody or a voice: one line of light, once round the loop.
struct HeardLine {
    /// Light, in linear Display P3, and how much of it there is to see.
    var color: SIMD3<Float>
    var strength: Double
    var width: Double
    var isVoice: Bool
    /// The beat it was heard on. While the music rings out, it stays there.
    var beat: Double
    /// The height of each point is in rows, a few above and below 0. Its steps are rounded off and its ends taper.
    var points: [StagePathPoint]

    /// `age` answers how many seconds ago a point of the loop was played.
    init(_ melody: Melody, middle: Double, span: Double, color: SIMD3<Float>, strength: Double, width: Double, share: Double, isVoice: Bool, written: Double, live: Double, at moment: Moment) {
        (self.color, self.strength, self.width, self.isVoice, beat) = (color, strength, width, isVoice, moment.beat)
        let count = melody.pitch.count
        var heights = melody.pitch.map { Float((Double($0) - middle) / span) }
        var ages = [Double](repeating: 0, count: count), lit = ages.map { Float($0) }
        for index in 0..<count {
            ages[index] = (moment.beat - Double(index) / Double(count) * Song.beats).wrapped(to: Song.beats) / moment.beatsPerSecond
            lit[index] = melody.sung[index] * Float(min(max((written - ages[index]) * 6, 0), 1))
        }
        Self.soften(&heights, reach: 15)
        Self.soften(&lit, reach: 9)
        points = (0..<count).map { index in
            // Where somebody starts or stops singing, half of it is left after softening. There the light is down to nothing.
            let age = ages[index], on = smooth(0.45, 0.95, Double(lit[index]))
            return StagePathPoint(
                height: heights[index],
                light: Float(on * (0.052 + 3.2 * (exp(-age * 2.6) + 0.4 * exp(-age * 0.6)) * live * share)),
                width: lit[index], heat: Float(on * 2.6 * exp(-age * 4.5) * live * share)
            )
        }
    }

    /// The point that is played at a beat.
    func point(at beat: Double) -> StagePathPoint {
        points[Int((beat / Song.beats * Double(points.count)).rounded().wrapped(to: Double(points.count)))]
    }

    /// Three running averages round the loop, which come close to a bell curve.
    private static func soften(_ values: inout [Float], reach: Int) {
        let count = values.count, share = 1 / Float(2 * reach + 1)
        for _ in 0..<3 {
            let old = values
            var sum = (-reach...reach).reduce(Float(0)) { $0 + old[($1 + count) % count] }
            for index in 0..<count {
                values[index] = sum * share
                sum += old[(index + reach + 1) % count] - old[(index - reach + count) % count]
            }
        }
    }
}

// MARK: - Chords

/// A chord as a shape: what gives it its character, read from the notes that are played.
struct ChordShape: Equatable {
    /// Where in the loop it starts, and how long it lasts.
    var beat = 0.0, length = Song.beats
    var pitches: [Int]
    /// The note it stands on, from 0 for C.
    var root: Int
    /// 3 is minor and 4 is major. Without either it is 5.
    var third: Int
    /// 10, 11 for a major seventh, or 0 without one.
    var seventh: Int

    init(_ pitches: Set<Int>, at beat: Double) {
        (self.pitches, self.beat) = (pitches.sorted(), beat)
        let lowest = self.pitches.first ?? 60, tones = Set(pitches.map { ($0 - lowest) % 12 })
        root = lowest % 12
        third = tones.contains(3) ? 3 : tones.contains(4) ? 4 : 5
        seventh = tones.contains(10) ? 10 : tones.contains(11) ? 11 : 0
    }

    /// Its notes without their octaves, from 0 for C.
    var tones: Set<Int> { Set(pitches.map { $0 % 12 }) }

    /// All the chords in a track. Notes that start together are a chord, and a single one in between belongs to the chord before it.
    /// So does a chord that is over within a beat, first of all one between the beats. A lively piano would never let a shape come to
    /// rest otherwise.
    static func all(in notes: [Note]) -> [ChordShape] {
        var struck: [(beat: Double, pitches: Set<Int>)] = [], bars: [(beat: Double, pitches: Set<Int>)] = []
        for note in notes.sorted(by: { $0.beat < $1.beat }) where note.drum == nil {
            if let last = struck.last, note.beat - last.beat < 0.13 { struck[struck.count - 1].pitches.insert(note.pitch) } else { struck.append((note.beat, [note.pitch])) }
            let bar = (note.beat / Song.beatsPerBar).rounded(.down) * Song.beatsPerBar
            if bars.last?.beat == bar { bars[bars.count - 1].pitches.insert(note.pitch) } else { bars.append((bar, [note.pitch])) }
        }
        func chords(_ groups: [(beat: Double, pitches: Set<Int>)]) -> [ChordShape] { tidy(groups.map { ChordShape($0.pitches, at: $0.beat) }.filter { $0.tones.count > 1 }) }
        var all = chords(struck)
        while all.count > 1, let passing = all.filter({ $0.length < 0.99 }).max(by: { ($0.weakness, -$0.length) < ($1.weakness, -$1.length) }) {
            all = tidy(all.filter { $0.beat != passing.beat })
        }
        return all.isEmpty ? chords(bars) : all                                     // played one note at a time
    }

    /// 0 on the first beat of a bar, 1 on another beat, and 2 between them.
    private var weakness: Int { abs(beat - beat.rounded()) > 0.13 ? 2 : Int(beat.rounded()) % 4 == 0 ? 0 : 1 }

    /// The same chord again is still the same chord, also from the end of the loop to its start. Each lasts until the next one.
    private static func tidy(_ chords: [ChordShape]) -> [ChordShape] {
        var all = chords.indices.filter { $0 == 0 || !chords[$0].isLike(chords[$0 - 1]) }.map { chords[$0] }
        if all.count > 1, all[0].isLike(all[all.count - 1]) { all.removeFirst() }
        for index in all.indices { all[index].length = all.count == 1 ? Song.beats : (all[(index + 1) % all.count].beat - all[index].beat).wrapped(to: Song.beats) }
        return all
    }

    /// The chords that a song says it has, for one where no track plays them.
    static func all(in harmony: Harmony) -> [ChordShape] {
        var notes: [Note] = [], beat = 0.0
        guard harmony.chords.reduce(0, { $0 + $1.beats }) >= 1 else { return [] }
        while beat < Song.beats {
            for chord in harmony.chords where beat < Song.beats {
                notes += (chord.pitches ?? []).map { Note(beat: beat, length: chord.beats, pitch: $0, velocity: 1) }
                beat += chord.beats
            }
        }
        return all(in: notes)
    }

    private func isLike(_ other: ChordShape) -> Bool { root == other.root && tones == other.tones }

    /// The same chord in the same place, even if it lasts longer now, or not as long.
    func isStill(_ other: ChordShape?) -> Bool { other.map { beat == $0.beat && isLike($0) } ?? false }
}

/// The chord at one moment, and its neighbours.
struct ChordMoment {
    var now, next: ChordShape
    /// The one before it. There is none if this is the first chord of the song.
    var last: ChordShape?
    /// Beats since it began, and until the next one.
    var age, left: Double

    /// How much faster time has to run for a change that takes this long, in seconds. If the chord is over sooner, no shape is cut short.
    func haste(for change: Double, in moment: LookMoment) -> Double { max(1, change / (now.length * moment.secondsPerBeat * 0.96)) }

    /// Seconds since it began, for a change that takes this long.
    func age(for change: Double, in moment: LookMoment) -> Double { age * moment.secondsPerBeat * haste(for: change, in: moment) }
}

/// A form that gives way to another one with every chord.
struct Turn<Form> {
    private var forms: (now: Form, before: Form)?
    private var last: ChordShape?
    /// Seconds since the new form began. It can begin later than its chord, if another track took over the chords.
    private var played = 0.0, late = 0.0

    /// `change` is how many seconds it takes, and `rest` the form without any chords.
    mutating func follow(_ chord: ChordMoment?, in moment: LookMoment, for change: Double, rest: Form, _ form: (ChordShape) -> Form) -> (now: Form, before: Form, age: Double) {
        let before = played
        played = chord?.age(for: change, in: moment) ?? played + moment.seconds
        guard let forms else {
            if chord == nil { played = 60 }
            (self.forms, last) = ((chord.map { form($0.now) } ?? rest, chord?.last.map(form) ?? rest), chord?.now)
            return (self.forms!.now, self.forms!.before, played)
        }
        if !(chord.map { $0.now.isStill(last) } ?? (last == nil)) || played < before - 0.05 {
            (self.forms, last) = ((chord.map { form($0.now) } ?? rest, forms.now), chord?.now)
            late = max(played - moment.seconds * 2, 0)
        }
        return (self.forms!.now, self.forms!.before, played - late)
    }
}

/// With less motion asked for, a shape doesn't turn into the next one. It goes out, and the other one comes up in its place.
struct Veil {
    private var shown: ChordShape??
    private var light = 1.0

    /// Which chord is to be seen, and how much light there is. Chords that are over within a moment are left out.
    mutating func follow(_ chord: ChordMoment?, in moment: LookMoment) -> (chord: ChordShape?, light: Double) {
        guard case .some(let old) = shown else {
            shown = .some(chord?.now)
            return (chord?.now, light)
        }
        let isQuick = chord.map { $0.now.length * moment.secondsPerBeat < 1.6 } ?? false, isSame = chord.map { $0.now.isStill(old) } ?? (old == nil)
        if !isSame, !isQuick || old == nil {
            light -= moment.seconds / 0.3
            if light <= 0 { (shown, light) = (.some(chord?.now), 0) }
        } else {
            light = min(light + moment.seconds / 0.5, 1)
        }
        return (shown ?? nil, smooth(0, 1, light))
    }
}

/// The chords of a song, from the track that plays them or from what the song says.
struct ChordTrack {
    enum Source { case chords, stabs, song }

    var source: Source
    /// How much of it there is to see.
    var presence: Double
    private var chords: [ChordShape], older: [ChordShape]
    private var arrival: Double
    /// Those of the next section, and the beat it begins on.
    private var coming: (chords: [ChordShape], beat: Double)?

    init?(_ source: Source, _ chords: [ChordShape], older: [ChordShape] = [], arrival: Double = -.infinity, coming: (chords: [ChordShape], beat: Double)? = nil, presence: Double) {
        guard !chords.isEmpty else { return nil }
        (self.source, self.chords, self.older, self.arrival, self.presence) = (source, chords, older, arrival, presence)
        if let coming, !coming.chords.isEmpty { self.coming = coming }
    }

    /// Whether these chords were already there at a beat of the song.
    func isHere(at beat: Double) -> Bool { beat >= arrival - 0.001 }

    private func index(in all: [ChordShape], at beat: Double) -> Int { all.lastIndex { $0.beat <= beat } ?? all.count - 1 }

    func at(_ beat: Double) -> ChordMoment {
        let place = beat.wrapped(to: Song.beats), index = index(in: chords, at: place), now = chords[index], age = (place - now.beat).wrapped(to: Song.beats)
        var last: ChordShape?
        if beat - age > arrival + 0.1 {
            last = chords[(index + chords.count - 1) % chords.count]
        } else if !older.isEmpty {
            last = older[older.lastIndex { $0.beat <= (now.beat - 0.01).wrapped(to: Song.beats) } ?? older.count - 1]
        }
        var next = chords[(index + 1) % chords.count], left = now.length - age
        // The next section begins in the middle of this chord, or right after it.
        if let coming, beat < coming.beat, beat + left > coming.beat - 0.1 {
            (next, left) = (coming.chords[self.index(in: coming.chords, at: coming.beat.wrapped(to: Song.beats))], coming.beat - beat)
        }
        return ChordMoment(now: now, next: next, last: last, age: age, left: left)
    }
}

// MARK: - Movement

/// Something with weight. It starts wherever it is first told to go.
struct Ease {
    private var spring: Spring?

    /// For places and shapes. With less motion asked for they don't travel, they are there.
    mutating func move(to goal: Double, speed: Double, damping: Double = 1, in moment: LookMoment) -> Double {
        if moment.isCalm { spring = nil }
        return glow(to: goal, speed: speed, damping: damping, in: moment)
    }

    /// For light, which is soft for everybody.
    mutating func glow(to goal: Double, speed: Double, damping: Double = 1, in moment: LookMoment) -> Double {
        var now = spring ?? Spring(goal)
        now.move(to: goal, speed: speed, damping: damping, over: moment.seconds)
        spring = now
        return now.value
    }
}

/// Several of them together, for a place or a colour.
struct Eases {
    private var parts: [Ease] = []

    /// Like `Ease.move`.
    mutating func move(to goal: SIMD3<Double>, speed: Double, damping: Double = 1, in moment: LookMoment) -> SIMD3<Double> {
        if moment.isCalm { parts = [] }
        return glow(to: goal, speed: speed, damping: damping, in: moment)
    }

    /// Like `Ease.glow`.
    mutating func glow<Numbers: SIMD>(to goal: Numbers, speed: Double, damping: Double = 1, in moment: LookMoment) -> Numbers where Numbers.Scalar: BinaryFloatingPoint {
        if parts.isEmpty { parts = [Ease](repeating: Ease(), count: Numbers.scalarCount) }
        var now = goal
        for index in goal.indices { now[index] = Numbers.Scalar(parts[index].glow(to: Double(goal[index]), speed: speed, damping: damping, in: moment)) }
        return now
    }
}

func mix(_ from: Double, _ to: Double, _ way: Double) -> Double { from + (to - from) * way }

func mix(_ from: SIMD3<Float>, _ to: SIMD3<Float>, _ way: Double) -> SIMD3<Float> { from + (to - from) * Float(way) }

/// From 0 to 1 as `x` goes from one edge to the other, without a corner anywhere.
func smooth(_ from: Double, _ to: Double, _ x: Double) -> Double {
    let way = min(max((x - from) / (to - from), 0), 1)
    return way * way * (3 - 2 * way)
}

/// Two shapes flow into each other where they are closer than `reach`. The same as `joined` in the shaders.
func joined(_ one: Double, _ other: Double, _ reach: Double) -> Double {
    guard reach > 1e-5 else { return min(one, other) }
    let near = max(reach - abs(one - other), 0) / reach
    return min(one, other) - near * near * reach * 0.25
}

/// From 0 to 1 the way a thing with weight arrives: quick, a little too far, and back. `age` is in seconds or beats.
func land(_ age: Double, speed: Double = 8, damping: Double = 0.6) -> Double {
    guard age > 0 else { return 0 }
    let turn = speed * (1 - damping * damping).squareRoot(), fall = damping * speed
    return 1 - exp(-fall * age) * (cos(turn * age) + fall / turn * sin(turn * age))
}

/// A blow and its ring. The light is up within a few pictures and never in one, because light that jumps looks like a fault.
func blow(_ age: Double, fall: Double, rise: Double = 0.06) -> Double { smooth(0, rise, age) * exp(-max(0, age - rise) * fall) }

/// A number from 0 to 1 that looks like chance, and is the same every time.
func dice(_ one: Double, _ other: Double) -> Double {
    let x = sin(one * 127.1 + other * 311.7) * 43758.5453
    return x - x.rounded(.down)
}

/// A colour for every note. They go round the circle of fifths, so notes that belong together have colours that do.
func hue(of pitch: Int) -> SIMD3<Float> { fifths[pitch * 7 % 12] }

private let fifths: [SIMD3<Float>] = [
    [1, 0.13, 0.09], [1, 0.05, 0.36], [0.46, 0.06, 1], [0.045, 0.15, 1], [0, 0.42, 1], [0, 0.72, 0.56],
    [0.05, 0.80, 0.20], [0.40, 0.80, 0.04], [0.88, 0.70, 0.02], [1, 0.62, 0.03], [1, 0.50, 0.04], [1, 0.40, 0.045],
]

/// Writes as many values as there is room for into one of the lists that shaders read. Answers how many that were.
@discardableResult func fill<List, Value: BitwiseCopyable>(_ list: inout List, with values: [Value]) -> Int32 {
    withUnsafeMutableBytes(of: &list) { bytes in
        let all = bytes.bindMemory(to: Value.self), count = min(values.count, all.count)
        for index in 0..<count { all[index] = values[index] }
        return Int32(count)
    }
}
