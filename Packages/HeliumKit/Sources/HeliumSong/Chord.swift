/// A chord by name, and how long it lasts.
public struct Chord: Hashable, Codable, Sendable {
    public var name: String
    public var beats: Double

    public init(name: String, beats: Double) {
        self.name = name
        self.beats = beats
    }

    /// The notes to play, lowest first. The root sits below, and the rest stay close together around middle C, so
    /// one chord moves to the next without jumping. There are none if the name makes no sense.
    public var pitches: [Int]? {
        guard let (root, rest) = Pitch.parseTone(name.filter { $0 != " " }[...]) else { return nil }
        var kind = rest, bass = root
        if let slash = rest.lastIndex(of: "/"), let (tone, end) = Pitch.parseTone(rest[rest.index(after: slash)...]), end.isEmpty {
            (kind, bass) = (rest[..<slash], tone)
        }
        guard var tones = Self.kinds[String(kind)] else { return nil }
        if tones.count > 4 { tones.removeAll { $0 == 7 } }                    // nobody misses the fifth

        let place = { (tone: Int, lowest: Int) in lowest + (((tone - lowest) % 12) + 12) % 12 }
        var upper = Set(tones.map { place(root + $0, 56) })
        if tones.count > 3 { upper.remove(place(bass, 56)) }                  // the bass has that one already
        return [place(bass, 44)] + upper.sorted()
    }

    /// The tone it is built on, in semitones above C, and whether it is a minor one.
    var root: (tone: Int, isMinor: Bool)? {
        guard let (root, rest) = Pitch.parseTone(name.filter { $0 != " " }[...]), let tones = Self.kinds[String(rest.prefix { $0 != "/" })] else { return nil }
        return ((root + 12) % 12, tones.contains(3))
    }

    /// Semitones above the root.
    private static let kinds: [String: [Int]] = {
        let table: [(names: String, tones: [Int])] = [
            (" maj M", [0, 4, 7]), ("m min -", [0, 3, 7]), ("5", [0, 7]),
            ("6", [0, 4, 7, 9]), ("m6 min6 -6", [0, 3, 7, 9]), ("6/9 69 6add9", [0, 4, 7, 9, 14]),
            ("7 dom7", [0, 4, 7, 10]), ("maj7 M7 ma7 Δ Δ7", [0, 4, 7, 11]), ("m7 min7 -7", [0, 3, 7, 10]), ("mM7 mmaj7 m(maj7) minmaj7", [0, 3, 7, 11]),
            ("dim ° o", [0, 3, 6]), ("dim7 °7 o7", [0, 3, 6, 9]), ("m7b5 m7♭5 min7b5 ø ø7", [0, 3, 6, 10]), ("aug +", [0, 4, 8]), ("aug7 +7 7#5 7♯5", [0, 4, 8, 10]),
            ("7b9 7♭9", [0, 4, 7, 10, 13]), ("7#9 7♯9", [0, 4, 7, 10, 15]), ("7b5 7♭5", [0, 4, 6, 10]),
            ("9", [0, 4, 7, 10, 14]), ("maj9 M9 ma9 Δ9", [0, 4, 7, 11, 14]), ("m9 min9 -9", [0, 3, 7, 10, 14]),
            ("add9 add2", [0, 4, 7, 14]), ("madd9 madd2 m(add9)", [0, 3, 7, 14]),
            ("11", [0, 7, 10, 14, 17]), ("m11 min11 -11", [0, 3, 7, 10, 17]), ("13", [0, 4, 7, 10, 21]), ("m13 min13", [0, 3, 7, 10, 21]), ("maj13 M13", [0, 4, 7, 11, 21]),
            ("sus2", [0, 2, 7]), ("sus4 sus", [0, 5, 7]), ("7sus4 7sus", [0, 5, 7, 10]), ("9sus4 9sus", [0, 5, 7, 10, 14]),
        ]
        return Dictionary(uniqueKeysWithValues: table.flatMap { row in
            row.names.split(separator: " ", omittingEmptySubsequences: false).map { (String($0), row.tones) }
        })
    }()

    /// Holds each chord until the next, all the way round a loop of so many beats.
    public static func notes(_ chords: [Chord], for beats: Double = Song.beats) -> [Note] {
        guard !chords.isEmpty, chords.allSatisfy({ $0.beats > 0 }) else { return [] }
        var notes: [Note] = [], beat = 0.0, index = 0
        while beat < beats {
            let chord = chords[index % chords.count], pitches = chord.pitches ?? [], length = min(chord.beats, beats - beat)
            for (row, pitch) in pitches.enumerated() {
                notes.append(Note(
                    beat: beat, length: max(length - 0.3, length / 2), pitch: pitch, velocity: 0.8,
                    row: Double(row) - Double(pitches.count - 1) / 2
                ))
            }
            beat += chord.beats
            index += 1
        }
        return notes
    }
}

extension [Chord] {
    /// Where another chord begins, once round a loop of so many beats.
    public func named(in length: Double) -> [(beat: Double, name: String)] {
        guard !isEmpty, allSatisfy({ $0.beats > 0 }) else { return [] }
        var changes: [(beat: Double, name: String)] = [], beat = 0.0, index = 0
        while beat < length {
            let chord = self[index % count]
            if changes.last?.name != chord.name { changes.append((beat, chord.name)) }
            beat += chord.beats
            index += 1
        }
        return changes
    }

    /// What is heard of them from one beat to another, in a loop of so many beats. They come again until it is over, and then once more
    /// from the first one.
    func heard(from: Double, to: Double, in length: Double) -> [Chord] {
        let chords = filter { $0.beats > 0 }, loop = chords.reduce(0) { $0 + $1.beats }
        guard loop > 0.001, length > 0.001 else { return [] }
        var heard: [Chord] = [], place = from
        while place < to - 0.0001 {
            var passed = place.truncatingRemainder(dividingBy: length)
            if passed < 0 { passed += length }
            if length - passed < 0.0001 { passed = 0 }
            var within = passed.truncatingRemainder(dividingBy: loop), index = 0
            while within >= chords[index].beats - 0.0001 { (within, index) = (Swift.max(within - chords[index].beats, 0), (index + 1) % chords.count) }
            let beats = Swift.min(chords[index].beats - within, length - passed, to - place)
            if within > 0.0001, let last = heard.last, last.name == chords[index].name { heard[heard.count - 1].beats += beats } else { heard.append(Chord(name: chords[index].name, beats: beats)) }
            place += beats
        }
        return heard
    }

    /// The part of them between two beats, once.
    func cut(from: Double, to: Double) -> [Chord] {
        var beat = 0.0
        return compactMap { chord in
            let begin = Swift.max(beat, from), end = Swift.min(beat + chord.beats, to)
            beat += chord.beats
            return end - begin > 0.0001 ? Chord(name: chord.name, beats: end - begin) : nil
        }
    }
}
