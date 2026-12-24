import Foundation

/// A recording of somebody who sings, once round the loop. It is kept as it was sung, whatever is made of it later.
public struct Take: Identifiable, Codable, Sendable {
    public var id: String
    /// How fast the song went while they sang.
    public var tempo: Double
    /// How much of the recording is from before they come in, in seconds. Many first words begin early.
    public var lead: Double
    /// What the voice did, moment by moment. Its `start` is the beat of the loop they came in on.
    public var line: Hum
    /// The microphone heard more than the voice, such as the music from the speakers.
    public var isNoisy: Bool
    /// The recording itself, as a FLAC file.
    public var sound: Data

    public init(id: String = UUID().uuidString, tempo: Double, lead: Double, line: Hum, isNoisy: Bool = false, sound: Data) {
        self.id = id
        self.tempo = tempo
        self.lead = lead
        self.line = line
        self.isNoisy = isNoisy
        self.sound = sound
    }
}

/// Nothing in a take ever changes, so the name says it all.
extension Take: Hashable {
    public static func == (a: Take, b: Take) -> Bool { a.id == b.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// What a track does with a recorded voice.
public struct Vocal: Hashable, Codable, Sendable {
    public var take: Take.ID
    public var voice = Voice.natural
    /// Semitones up or down, on top of what the voice does by itself.
    public var shift = 0.0
    /// How much later it plays than it was sung, in milliseconds. Below 0 it plays earlier.
    public var delay = 0.0
    /// Leave out everything that isn't a voice.
    public var isClean = false

    public init(take: Take.ID, voice: Voice = .natural, shift: Double = 0, delay: Double = 0, isClean: Bool = false) {
        self.take = take
        self.voice = voice
        self.shift = shift
        self.delay = delay
        self.isClean = isClean
    }
}

/// Who a recorded voice sounds like.
public enum Voice: String, CaseIterable, Codable, Sendable {
    case natural, tuned, helium, deep, high, choir, harmony, robot, whisper

    public var about: String {
        switch self {
        case .natural: "as it was sung"
        case .tuned: "every note pulled onto the key, as in modern pop"
        case .helium: "the same notes from a tiny throat"
        case .deep: "a big, low voice"
        case .high: "a small, high voice"
        case .choir: "six people who sing the same"
        case .harmony: "two more voices, above and below, that follow the chords"
        case .robot: "a vocoder that sings the chords of the song"
        case .whisper: "all breath and no tone"
        }
    }

    /// It listens to the song to know what to sing.
    public var followsSong: Bool { [.tuned, .choir, .harmony, .robot].contains(self) }
}

/// What a voice has to know to sing along: the key, and the chords.
public struct Harmony: Hashable, Sendable {
    /// Semitones above C. Nil while the song says too little about its key.
    public var key: Set<Int>?
    public var chords: [Chord]

    public init(key: Set<Int>? = nil, chords: [Chord] = []) {
        self.key = key
        self.chords = chords
    }

    /// The pitches of the chord that is played at a beat of the loop.
    public func chord(at beat: Double) -> [Int] {
        let loop = chords.reduce(0) { $0 + $1.beats }
        guard loop > 0 else { return [] }
        var end = 0.0
        for chord in chords {
            end += chord.beats
            if beat.truncatingRemainder(dividingBy: loop) < end { return chord.pitches ?? [] }
        }
        return []
    }
}

extension Song {
    public var harmony: Harmony { Harmony(key: Key(of: self)?.tones, chords: chords) }
}

// MARK: - Who sings what

/// One of the people that a recording is turned into.
public struct VoiceLine: Hashable, Sendable {
    /// The pitch at each of the readings of the take. Nil where there is none.
    public var pitches: [Double?]
    /// How big their throat is. 1 is the one that was recorded.
    public var size = 1.0
    /// In decibels.
    public var level = 0.0
    /// From -1, left, to 1, right.
    public var pan = 0.0
    /// In seconds.
    public var delay = 0.0
    /// The pitch is as it was sung.
    public var isUntouched = false
}

extension Vocal {
    /// Everybody who sings, the one that was recorded first.
    public func lines(from hum: Hum, in harmony: Harmony) -> [VoiceLine] {
        let sung = hum.readings.map(\.pitch), voiced = sung.compactMap(\.self)
        guard !voiced.isEmpty else { return [VoiceLine(pitches: sung, isUntouched: true)] }
        let own = voiced.sorted()[voiced.count / 2]

        func moved(_ pitches: [Double?], by semitones: Double) -> [Double?] { semitones == 0 ? pitches : pitches.map { $0.map { $0 + semitones } } }
        /// The octave that brings this voice closest to a pitch.
        func octave(to middle: Double) -> Double { ((middle - own) / 12).rounded() * 12 }

        var lines: [VoiceLine]
        switch voice {
        case .natural, .robot, .whisper: lines = [VoiceLine(pitches: sung, isUntouched: true)]
        case .tuned: lines = [VoiceLine(pitches: hum.tuned(in: harmony, by: 1))]
        case .helium: lines = [VoiceLine(pitches: sung, size: 0.66)]
        case .deep: lines = [VoiceLine(pitches: moved(sung, by: min(octave(to: 46), 0)), size: 1.24)]
        case .high: lines = [VoiceLine(pitches: moved(sung, by: max(octave(to: 69), 0)), size: 0.83)]
        case .choir:
            let tuned = hum.tuned(in: harmony, by: 0.55)
            // Nobody in a choir is quite in time or in tune, and everybody is a little different.
            let people: [(size: Double, level: Double, pan: Double, delay: Double, off: Double)] = [
                (1, 0, 0, 0, 0), (0.94, -3, -0.75, 0.019, 0.09), (1.07, -3, 0.75, 0.027, -0.08), (0.89, -5, 0.4, 0.034, 0.05), (1.12, -5, -0.4, 0.012, -0.11), (0.97, -5, -1, 0.041, 0.13),
            ]
            lines = people.enumerated().map { index, person in
                let phase = Double(index) * 1.7
                let pitches = tuned.enumerated().map { place, pitch in
                    pitch.map { index == 0 ? $0 : $0 + person.off + 0.09 * sin(Double(place) * 0.031 + phase) + 0.05 * sin(Double(place) * 0.083 + 2 * phase) }
                }
                return VoiceLine(pitches: pitches, size: person.size, level: person.level, pan: person.pan, delay: person.delay)
            }
        case .harmony:
            let tuned = hum.tuned(in: harmony, by: 0.8)
            lines = [
                VoiceLine(pitches: tuned),
                VoiceLine(pitches: hum.second(to: tuned, in: harmony, isAbove: true), size: 0.95, level: -4, pan: 0.55, delay: 0.014),
                VoiceLine(pitches: hum.second(to: tuned, in: harmony, isAbove: false), size: 1.05, level: -5, pan: -0.55, delay: 0.021),
            ]
        }
        guard shift != 0 else { return lines }
        return lines.map { line in
            var line = line
            (line.pitches, line.isUntouched) = (moved(line.pitches, by: shift), false)
            return line
        }
    }
}

extension Harmony {
    /// The tone that goes with a note: the closest one of the chord that is about a third away, or else the third in the key.
    func neighbor(of pitch: Int, at beat: Double, isAbove: Bool) -> Int {
        let way = isAbove ? 1 : -1, tones = Set(chord(at: beat).map { $0 % 12 })
        func has(_ tones: Set<Int>, _ distance: Int) -> Bool { tones.contains((((pitch + way * distance) % 12) + 12) % 12) }
        if let distance = (3...5).first(where: { has(tones, $0) }) { return pitch + way * distance }
        guard let key, let distance = (3...4).first(where: { has(key, $0) }) else { return pitch + way * (isAbove ? 4 : 5) }
        return pitch + way * distance
    }
}

extension Hum {
    /// The same line, pulled towards the notes that were meant. A slide between two notes stays a slide, only a shorter one.
    func tuned(in harmony: Harmony, by amount: Double) -> [Double?] {
        let notes = tones(in: harmony)
        guard !notes.isEmpty else { return readings.map(\.pitch) }
        var next = 0, off: Double?
        return readings.map { reading in
            guard let pitch = reading.pitch else {
                off = nil
                return nil
            }
            while next + 1 < notes.count, reading.beat >= notes[next + 1].beats.lowerBound { next += 1 }
            let wanted = Double(notes[next].pitch) - pitch
            // Somebody who is further off than this means something else, or the pitch was misread.
            let goal = abs(wanted) < 2.5 ? wanted : (pitch.rounded() - pitch)
            off = off.map { $0 + (goal - $0) * 0.45 } ?? goal
            return pitch + off! * amount
        }
    }

    /// Somebody who sings along with a line, above it or below. Where the line slides from one note to the next, so do they.
    func second(to line: [Double?], in harmony: Harmony, isAbove: Bool) -> [Double?] {
        let tones = tones(in: harmony), held = tones.filter { $0.beats.upperBound - $0.beats.lowerBound > 0.2 }, notes = held.isEmpty ? tones : held
        guard !notes.isEmpty else { return line.map { $0.map { $0 + (isAbove ? 4 : -3) } } }
        func away(_ note: Tone, at beat: Double) -> Double { Double(harmony.neighbor(of: note.pitch, at: beat + start, isAbove: isAbove) - note.pitch) }
        var next = 0, distance: Double?
        return zip(readings, line).map { reading, pitch in
            guard let pitch else {
                distance = nil
                return nil
            }
            // A slide belongs to both of its notes, and lies between them.
            while next + 1 < notes.count, reading.beat >= (notes[next].beats.upperBound + notes[next + 1].beats.lowerBound) / 2 { next += 1 }
            let note = notes[next], isLate = reading.beat > (note.beats.lowerBound + note.beats.upperBound) / 2, other = next + (isLate ? 1 : -1)
            var goal = away(note, at: reading.beat)
            if notes.indices.contains(other), notes[other].pitch != note.pitch {
                let way = min(max((pitch - Double(note.pitch)) / Double(notes[other].pitch - note.pitch), 0), 1)
                goal += (away(notes[other], at: reading.beat) - goal) * way * way * (3 - 2 * way)
            }
            distance = distance.map { $0 + (goal - $0) * 0.3 } ?? goal
            return pitch + distance!
        }
    }
}
