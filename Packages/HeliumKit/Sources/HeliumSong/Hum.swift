import Foundation
import Synchronization

/// A hummed line: what the voice did, moment by moment, once round the loop.
public struct Hum: Hashable, Sendable {
    /// One look at the voice.
    public struct Reading: Hashable, Sendable {
        /// In beats since the humming started.
        public var beat: Double
        /// A MIDI note number, with everything between the keys. Nil when nothing is sung.
        public var pitch: Double?
        /// In decibels below full scale.
        public var loudness: Double

        public init(beat: Double, pitch: Double?, loudness: Double) {
            self.beat = beat
            self.pitch = pitch
            self.loudness = loudness
        }
    }

    /// How closely the notes keep to the beat.
    public enum Feel: String, CaseIterable, Sendable {
        case tight, natural, loose

        /// How far a note moves toward the grid.
        var pull: Double {
            switch self {
            case .tight: 1
            case .natural: 0.6
            case .loose: 0
            }
        }
    }

    /// The beat of the loop it started on. That is always a bar line.
    public var start: Double
    /// In the order they were heard. Those from before beat 0 tell how loud the room and the music are by themselves.
    public var readings: [Reading]

    public init(start: Double = 0, _ readings: [Reading] = []) {
        self.start = start
        self.readings = readings
    }

    /// People hum where it suits them. This is how many semitones, in whole octaves, bring what they sang close to `middle`.
    public static func octaves(_ pitches: [Double], to middle: Double) -> Int {
        pitches.isEmpty ? 0 : Int(((middle - pitches.sorted()[pitches.count / 2]) / 12).rounded()) * 12
    }

    /// The readings that are somebody's voice, and not the music that the microphone hears as well.
    public var sung: [Reading] { sung(during: 0..<Song.beats) }

    /// The same for more or less than one time round the loop.
    public func sung(during beats: Range<Double>) -> [Reading] {
        let singing = readings.filter { beats.contains($0.beat) }, loudness = singing.filter { $0.pitch != nil }.map(\.loudness).sorted()
        guard !loudness.isEmpty else { return singing }
        let voice = loudness[loudness.count * 4 / 5], before = readings.filter { $0.beat < beats.lowerBound }.map(\.loudness).sorted()
        var quiet = voice - 20
        if !before.isEmpty {
            let music = before[before.count / 2] + 8                          // which is about where its loudest moments are
            quiet = max(quiet, voice > music + 4 ? min(music, voice - 7) : music)
        }
        var sung = singing.map { Reading(beat: $0.beat, pitch: $0.loudness < quiet ? nil : $0.pitch, loudness: $0.loudness) }, start: Int?
        // Nobody sings a note of a few hundredths of a second. One that has only just begun may still go on.
        for index in sung.indices {
            if sung[index].pitch != nil {
                start = start ?? index
            } else if let first = start {
                if index - first < 3 { for speck in first..<index { sung[speck].pitch = nil } }
                start = nil
            }
        }
        return sung
    }

    // MARK: - Notes

    /// The melody somebody meant. A voice slides, trembles and arrives late, so the notes are the simplest line that
    /// explains what was heard, in the key of the song.
    ///
    /// They are in the octave that comes closest to `middle`, or in the one that was sung.
    public func notes(in song: Song = Song(), feel: Feel = .tight, near middle: Double? = nil) -> [Note] {
        let readings = self.sung, sung = readings.compactMap(\.pitch)
        guard sung.count >= 12 else { return [] }
        let second = song.tempo / 60, held = split(withoutSlides(held(readings, in: song.harmony), second: second), at: readings, second: second)
        let octaves = middle.map { Self.octaves(sung, to: $0) } ?? 0
        return place(held.filter { $0.end - $0.start >= 0.07 * second }, of: readings, feel: feel, second: second).map { note in
            var note = note
            note.beat = (note.beat + start).truncatingRemainder(dividingBy: song.length)
            note.pitch += octaves
            return note
        }.sorted { $0.beat < $1.beat }
    }

    private struct Held {
        var pitch: Int
        var start, end: Double
    }

    /// A note that was sung, from when to when in beats since they came in.
    public struct Tone: Hashable, Sendable {
        public var pitch: Int
        public var beats: Range<Double>
    }

    /// The notes that were meant, exactly when they were sung.
    public func tones(in harmony: Harmony) -> [Tone] {
        guard readings.count(where: { $0.pitch != nil }) >= 12 else { return [] }
        return held(readings, in: harmony).filter { $0.end > $0.start }.map { Tone(pitch: $0.pitch, beats: $0.start..<$0.end) }
    }

    private func held(_ readings: [Reading], in harmony: Harmony) -> [Held] {
        // Hardly anybody hums in tune with a piano. What counts is how far all of it is off, and in which direction.
        let off = Self.off(readings.compactMap(\.pitch)), key = harmony.key.map(Key.init)
        let tries = (abs(off) > 0.3 ? [off, off - (off > 0 ? 1 : -1)] : [off]).map { off in
            let tuned = readings.map { Reading(beat: $0.beat, pitch: $0.pitch.map { $0 - off }, loudness: $0.loudness) }
            return hold(tuned, key: key ?? Key(sung: tuned.compactMap(\.pitch)), harmony: harmony)
        }
        return tries.min { $0.cost < $1.cost }!.held
    }

    /// The distance to the nearest keys, averaged around the circle from one key to the next.
    private static func off(_ sung: [Double]) -> Double {
        let angles = sung.map { 2 * Double.pi * $0 }, count = Double(sung.count)
        let x = angles.reduce(0) { $0 + cos($1) } / count, y = angles.reduce(0) { $0 + sin($1) } / count
        return x * x + y * y < 0.02 ? 0 : atan2(y, x) / (2 * .pi)
    }

    /// The cheapest way through all the readings, where being off costs a little at every moment and every new note
    /// costs something once (this is the Viterbi algorithm).
    private func hold(_ readings: [Reading], key: Key, harmony: Harmony) -> (held: [Held], cost: Double) {
        let sung = readings.compactMap(\.pitch), pitches = Array(Int(sung.min()!.rounded()) - 1...Int(sung.max()!.rounded()) + 1)
        let silence = pitches.count
        var cost = [Double](repeating: 0, count: pitches.count + 1), came: [[Int]] = []
        for reading in readings {
            let best = cost.indices.min { cost[$0] < cost[$1] }!, chord = Set(harmony.chord(at: reading.beat + start).map { $0 % 12 })
            var from = Array(cost.indices), next = cost
            for state in cost.indices {
                let change = state == silence ? 1.0 : 5
                if cost[best] + change < cost[state] { (from[state], next[state]) = (best, cost[best] + change) }
                if state == silence {
                    next[state] += reading.pitch == nil ? 0 : 1.1
                } else if let pitch = reading.pitch {
                    let tone = ((pitches[state] % 12) + 12) % 12, away = pitch - Double(pitches[state])
                    next[state] += min(away * away, 3) + (key.has(tone) ? 0 : 0.35) + (chord.contains(tone) ? 0 : 0.08)
                } else {
                    next[state] += 1.3
                }
            }
            cost = next
            came.append(from)
        }

        var state = cost.indices.min { cost[$0] < cost[$1] }!, held: [Held] = []
        let total = cost[state]
        for index in readings.indices.reversed() {
            let beat = readings[index].beat, end = index + 1 < readings.count ? readings[index + 1].beat : beat
            if state != silence {
                if let last = held.last, last.pitch == pitches[state], last.start == end { held[held.count - 1].start = beat } else { held.append(Held(pitch: pitches[state], start: beat, end: end)) }
            }
            state = came[index][state]
        }
        return (held.reversed(), total)
    }

    /// On its way from one note to another, a voice touches the ones in between. They belong to the note it goes to.
    private func withoutSlides(_ held: [Held], second: Double) -> [Held] {
        var kept: [Held] = []
        for var tone in held {
            while kept.count > 1, let passing = kept.last, tone.start - passing.end < 0.02 * second, passing.end - passing.start < 0.14 * second,
                  passing.start - kept[kept.count - 2].end < 0.02 * second, (kept[kept.count - 2].pitch < passing.pitch) == (passing.pitch < tone.pitch) {
                tone.start = passing.start
                kept.removeLast()
            }
            kept.append(tone)
        }
        return kept
    }

    /// The same note sung twice only shows in how loud it is, which drops for a moment in between.
    private func split(_ held: [Held], at readings: [Reading], second: Double) -> [Held] {
        held.flatMap { tone in
            let inside = readings.filter { $0.beat >= tone.start && $0.beat < tone.end }, reach = 9
            var parts = [tone]
            for index in inside.indices where index >= reach && index + reach < inside.count {
                let here = inside[index].loudness, before = inside[(index - reach)..<index].map(\.loudness).max()!, after = inside[(index + 1)...(index + reach)].map(\.loudness).max()!
                guard here < min(before, after) - 9, inside[(index - reach)...(index + reach)].allSatisfy({ $0.loudness >= here }) else { continue }
                let beat = inside[index].beat
                guard beat - parts[parts.count - 1].start > 0.07 * second else { continue }
                parts[parts.count - 1].end = beat
                parts.append(Held(pitch: tone.pitch, start: beat, end: tone.end))
            }
            return parts
        }
    }

    /// Puts the notes on the grid, as far as the feel wants.
    private func place(_ held: [Held], of readings: [Reading], feel: Feel, second: Double) -> [Note] {
        let grid = 0.25
        let starts = held.indices.map { index -> Double in
            let tone = held[index]
            guard index > 0, tone.start - held[index - 1].end < 0.02 * second else { return max(tone.start - 0.02 * second, 0) }
            // Did the voice stop in between, if only for a "d"? Then the note starts right after that. Or else it slid
            // there, and is halfway when the new note is heard.
            let breath = readings.last { $0.pitch == nil && abs($0.beat - tone.start) < 0.09 * second }
            return breath.map { $0.beat - 0.01 * second } ?? tone.start - 0.045 * second
        }
        /// The grid has sixteenths, but most melodies are sung in eighths.
        func nearest(_ beat: Double) -> Double {
            let eighth = (beat / (2 * grid)).rounded() * 2 * grid, sixteenth = (beat / grid).rounded() * grid
            return abs(beat - eighth) < abs(beat - sixteenth) + 0.09 ? eighth : sixteenth
        }
        var notes: [Note] = []
        for (index, tone) in held.enumerated() {
            let begin = starts[index], next = index + 1 < held.count ? starts[index + 1] : Song.beats
            func pulled(_ beat: Double) -> Double { beat + (nearest(beat) - beat) * feel.pull }
            // Without a breath in between, a note lasts until the next one.
            let end = next - tone.end < 0.12 ? next : tone.end
            let beat = min(pulled(begin), Song.beats - grid), length = max(pulled(end) - beat, feel == .tight ? grid : 0.12)
            if let last = notes.last, last.beat + last.length > beat { notes[notes.count - 1].length = beat - last.beat }
            notes.removeAll { $0.length <= 0.01 }
            notes.append(Note(beat: beat, length: min(length, Song.beats - beat), pitch: tone.pitch, velocity: 0.9))
        }
        return notes
    }
}

/// The seven tones a melody keeps to.
struct Key {
    /// Semitones above C.
    var tones: Set<Int>

    func has(_ tone: Int) -> Bool { tones.contains(tone) }

    private static let all = (0..<12).map { root in Set([0, 2, 4, 5, 7, 9, 11].map { (root + $0) % 12 }) }

    init(tones: Set<Int>) { self.tones = tones }

    /// The scale that has most of these in it.
    private init(_ weights: [Double]) {
        tones = Self.all.max { a, b in a.reduce(0) { $0 + weights[$1] } < b.reduce(0) { $0 + weights[$1] } }!
    }

    /// What the song plays already. Nil if that says too little.
    init?(of song: Song) {
        var weights = [Double](repeating: 0, count: 12)
        for track in song.tracks.values where track.instrument.hasPitch {
            for note in track.notes { weights[((note.pitch % 12) + 12) % 12] += note.length }
        }
        guard weights.count(where: { $0 > 0 }) >= 4 else { return nil }
        self.init(weights)
    }

    /// The melody alone.
    init(sung: [Double]) {
        var weights = [Double](repeating: 0, count: 12)
        for pitch in sung { weights[((Int(pitch.rounded()) % 12) + 12) % 12] += 1 }
        self.init(weights)
    }
}

extension Hum: Codable {
    /// Lists rather than a list of readings, because there are hundreds of them in every song file.
    private enum CodingKeys: String, CodingKey { case start, beats, pitches, loudness }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let beats = try values.decode([Double].self, forKey: .beats), pitches = try values.decode([Double?].self, forKey: .pitches), loudness = try values.decode([Double].self, forKey: .loudness)
        self.init(start: try values.decode(Double.self, forKey: .start), zip(beats, zip(pitches, loudness)).map { Reading(beat: $0, pitch: $1.0, loudness: $1.1) })
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(start, forKey: .start)
        try values.encode(readings.map { ($0.beat * 1000).rounded() / 1000 }, forKey: .beats)
        try values.encode(readings.map { $0.pitch.map { ($0 * 100).rounded() / 100 } }, forKey: .pitches)
        try values.encode(readings.map { $0.loudness.rounded() }, forKey: .loudness)
    }
}

/// A hum while it is being hummed. The microphone adds to it, and the stage draws it.
public final class LiveHum: Sendable {
    private let state: Mutex<Hum>

    public init(start: Double) { state = Mutex(Hum(start: start)) }

    public var hum: Hum { state.withLock { $0 } }
    public func add(_ reading: Hum.Reading) { state.withLock { $0.readings.append(reading) } }
}
