import Foundation
import HeliumSong

/// Notes the way agents write and read them. Each entry plays its pitches together at each of its beats, or a line of
/// pitches one after another.
enum NoteList {
    private static let tambourineLength = 0.07

    /// How many notes a track can have in so many beats.
    static func most(in length: Double) -> Int { max(512, Int(length) * 32) }

    /// `length` is where the section is over. Only what repeats fills it.
    static func read(_ entries: [JSON], for instrument: Instrument, repeatEvery: Double?, in length: Double = Song.beats) throws -> [Note] {
        let end = length
        var notes: [Note] = []
        for (index, entry) in entries.enumerated() {
            let place = "Entry \(index + 1) of notes"
            guard case .object = entry else { throw Refusal("\(place) should be an object such as {\"beats\":[0,2],\"pitches\":[\"D2\"],\"length\":0.5}.") }
            let length = try entry["length"].map { try number($0, 0, 0.01...end, "\(place): length") }
            let ownRepeat = try entry["repeat_every"].map { try number($0, 0, 0.25...end, "\(place): repeat_every") }
            let velocity = try velocity(entry["velocity"], "\(place): velocity") ?? 0.8
            let velocities = try (entry["velocities"]?.list ?? []).map { try Self.velocity($0, "\(place): each of velocities") }
            let accent = { (index: Int) in velocities.isEmpty ? nil : velocities[index % velocities.count] }

            var hits: [Hit] = []
            if let line = entry["line"] {
                guard entry["beats"] == nil, entry["pitches"] == nil else { throw Refusal("\(place) has a line, and beats or pitches as well. Make two entries of it.") }
                hits = try read(line, in: entry, until: end, accent: accent, for: instrument, place: place)
            } else if let beats = entry["beats"] ?? entry["beat"] {
                let pitches = try pitches(entry["pitches"] ?? entry["pitch"], for: instrument, place: place)
                hits = try (beats.list ?? [beats]).enumerated().map { index, beat in
                    guard let beat = beat.number else { throw Refusal("\(place) has a beat of \(beat.text ?? "something else").") }
                    return Hit(beat: beat, length: 0.25, velocity: accent(index), pitches: pitches)
                }
            } else {
                throw Refusal("\(place) has no beats, and no line.")
            }

            let repeatEvery = ownRepeat ?? repeatEvery, limit = repeatEvery ?? end
            for hit in hits {
                guard hit.beat >= 0, hit.beat < limit else {
                    throw Refusal("\(place) has a note on beat \(hit.beat.plain). " + (repeatEvery == nil
                        ? "The section runs from beat 0 up to, but not including, \(end.plain). To write more, make it longer first, with section_set and bars."
                        : "With repeat_every \(limit.plain), beats run from 0 up to, but not including, \(limit.plain)."))
                }
                for start in stride(from: hit.beat, to: end, by: limit) {
                    notes += hit.pitches.map { pitch, drum in
                        Note(
                            beat: start, length: drum?.length ?? (instrument.isPercussion ? tambourineLength : length ?? hit.length),
                            pitch: pitch, velocity: max(hit.velocity ?? velocity, 0.05), drum: drum, row: drum?.row ?? (instrument.isPercussion ? 0 : nil)
                        )
                    }
                }
            }
        }
        // The same note twice at the same moment is only louder, never intended.
        var seen = Set<[Double]>()
        notes = notes.filter { seen.insert([$0.beat, Double($0.pitch)]).inserted }.sorted { ($0.beat, $0.pitch) < ($1.beat, $1.pitch) }
        guard notes.count <= most(in: end) else { throw Refusal("That is \(notes.count) notes. A track holds up to \(most(in: end)) in this section.") }
        return notes
    }

    private struct Hit {
        var beat, length: Double
        var velocity: Double?
        var pitches: [(Int, Drum?)]
    }

    /// One pitch for each step of a grid. "." is a rest, and "-" holds the note before it.
    private static func read(_ line: JSON, in entry: JSON, until end: Double, accent: (Int) -> Double?, for instrument: Instrument, place: String) throws -> [Hit] {
        let grid = try number(entry["grid"], 0.25, 0.05...4, "\(place): grid"), from = try number(entry["from"], 0, 0...end, "\(place): from")
        guard let line = line.list else { throw Refusal("\(place): line should be a list, such as [\"D4\",\"-\",\".\",\"F4\"].") }
        var hits: [Hit] = [], isSounding = false
        for (index, step) in line.enumerated() {
            switch step {
            case .null, .text(""), .text("."), .text("rest"): isSounding = false
            case .text("-"): if isSounding { hits[hits.count - 1].length += grid }
            default:
                var pitches = step
                if case .text(let text) = step, !instrument.isKit { pitches = .list(text.split(separator: " ").map { .text(String($0)) }) }
                hits.append(Hit(
                    beat: from + Double(index) * grid, length: grid, velocity: accent(index),
                    pitches: try Self.pitches(pitches, for: instrument, place: "\(place), step \(index + 1) of line")
                ))
                isSounding = true
            }
        }
        return hits
    }

    /// From 0 to 1. Some agents think in MIDI, up to 127.
    private static func velocity(_ value: JSON?, _ name: String) throws -> Double? {
        guard let value else { return nil }
        guard let velocity = value.number, (0...127).contains(velocity) else { throw Refusal("\(name) should be a number from 0 to 1.") }
        return velocity > 1 ? velocity / 127 : velocity
    }

    private static func number(_ value: JSON?, _ fallback: Double, _ range: ClosedRange<Double>, _ name: String) throws -> Double {
        guard let value else { return fallback }
        guard let number = value.number, range.contains(number) else { throw Refusal("\(name) should be a number from \(range.lowerBound.plain) to \(range.upperBound.plain).") }
        return number
    }

    private static func pitches(_ value: JSON?, for instrument: Instrument, place: String) throws -> [(Int, Drum?)] {
        if instrument.isPercussion { return [(54, nil)] }
        guard let value else { throw Refusal("\(place) has no pitches.") }
        return try (value.list ?? [value]).map { value in
            let name = value.text ?? ""
            if instrument.isKit {
                guard let drum = drum(name) else {
                    throw Refusal("\(place): there is no drum called \(name). The kit has kick, snare, clap, hat, open hat, tom, low tom, high tom, rim, cowbell and crash.")
                }
                return drum
            }
            guard let pitch = Pitch.parse(name) else { throw Refusal("\(place): \(name) is not a pitch. Write a note name with its octave, such as D2, F#3 or Bb4.") }
            return (pitch, nil)
        }
    }

    static func drum(_ name: String) -> (Int, Drum?)? {
        switch Arguments.simple(name) {
        case "kick", "bassdrum", "bd", "35", "36": (36, .kick)
        case "snare", "sd", "38", "40": (38, .snare)
        case "clap", "handclap", "39": (39, .clap)
        case "hat", "hihat", "closedhat", "closedhihat", "hh", "ch", "42", "44": (42, .hat)
        case "openhat", "openhihat", "oh", "46": (46, .openHat)
        case "tom", "midtom", "45", "47": (45, .tom)
        case "lowtom", "floortom", "41", "43": (41, .tom)
        case "hightom", "48", "50": (50, .tom)
        case "rim", "rimshot", "sidestick", "37": (37, .rim)
        case "cowbell", "56": (56, .cowbell)
        case "crash", "cymbal", "49", "57": (49, .crash)
        default: nil
        }
    }

    /// A short list that gives these notes back.
    static func write(_ notes: [Note], for instrument: Instrument, in length: Double = Song.beats) -> String {
        if let line = line(notes, for: instrument, in: length) { return line }
        struct Hit: Hashable { var beat, length, velocity: Double }
        struct Shape: Hashable { var pitches: [String]; var length, velocity: Double }
        var chords: [Hit: [Int]] = [:]
        for note in notes { chords[Hit(beat: note.beat, length: instrument.isKit || instrument.isPercussion ? 0 : note.length, velocity: note.velocity), default: []].append(note.pitch) }

        var entries: [Shape: [Double]] = [:]
        for (hit, pitches) in chords {
            let names = pitches.sorted().map { pitch in
                guard instrument.isKit else { return Pitch.name(pitch) }
                return pitch == 41 ? "low tom" : pitch == 50 ? "high tom" : Drum.allCases.first { $0.pitch == pitch }?.name ?? "\(pitch)"
            }
            entries[Shape(pitches: instrument.isPercussion ? [] : names, length: hit.length, velocity: hit.velocity), default: []].append(hit.beat)
        }
        return entries.map { ($0, $1.sorted()) }.sorted { ($0.1[0], $0.0.pitches.joined()) < ($1.1[0], $1.0.pitches.joined()) }.map { shape, beats in
            let pitches = shape.pitches.isEmpty ? "" : "\"pitches\":[\(shape.pitches.map { "\"\($0)\"" }.joined(separator: ","))],"
            let length = instrument.isKit || instrument.isPercussion ? "" : "\"length\":\(shape.length.plain),"
            return "{\"beats\":[\(beats.map(\.plain).joined(separator: ","))],\(pitches)\(length)\"velocity\":\(shape.velocity.plain)}"
        }.joined(separator: ",\n")
    }

    /// A single voice reads best as a line. There is none if notes overlap, or don't sit on a grid.
    private static func line(_ notes: [Note], for instrument: Instrument, in length: Double) -> String? {
        guard !instrument.isKit, !instrument.isPercussion, notes.count > 1 else { return nil }
        let fits = { (time: Double, grid: Double) in abs(time / grid - (time / grid).rounded()) < 0.001 }
        guard notes.allSatisfy({ $0.beat + $0.length <= length }) else { return nil }
        guard let grid = [1, 0.5, 0.25, 0.125].first(where: { grid in notes.allSatisfy { fits($0.beat, grid) && fits($0.length, grid) } }) else { return nil }

        var steps: [String] = [], velocities: [Double] = []
        for note in notes.sorted(by: { $0.beat < $1.beat }) {
            let start = Int((note.beat / grid).rounded()), length = Int((note.length / grid).rounded())
            guard start >= steps.count else { return nil }
            let rests = start - steps.count
            steps += Array(repeating: ".", count: rests) + [Pitch.name(note.pitch)] + Array(repeating: "-", count: length - 1)
            velocities += Array(repeating: velocities.last ?? note.velocity, count: rests) + Array(repeating: note.velocity, count: length)
        }
        let loudness = Set(velocities).count == 1 ? "\"velocity\":\(velocities[0].plain)" : "\"velocities\":[\(velocities.map(\.plain).joined(separator: ","))]"
        return "{\"line\":[\(steps.map { "\"\($0)\"" }.joined(separator: ","))],\"grid\":\(grid.plain),\(loudness)}"
    }
}
