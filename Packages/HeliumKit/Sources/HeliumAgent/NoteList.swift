import Foundation
import HeliumSong

/// Notes the way agents write and read them: each entry plays its pitches together at each of its beats.
enum NoteList {
    static func read(_ entries: [JSON], for instrument: Instrument, repeatEvery: Double?) throws -> [Note] {
        var notes: [Note] = []
        for (index, entry) in entries.enumerated() {
            let place = "Entry \(index + 1) of notes"
            guard case .object = entry else { throw Refusal("\(place) should be an object such as {\"beats\":[0,2],\"pitches\":[\"D2\"],\"length\":0.5}.") }
            guard let beats = entry["beats"] ?? entry["beat"] else { throw Refusal("\(place) has no beats.") }
            let length = try number(entry["length"], 0.25, 0.01...Song.beats, "\(place): length")
            var velocity = try number(entry["velocity"], 0.8, 0...127, "\(place): velocity")
            if velocity > 1 { velocity /= 127 }

            for beat in beats.list ?? [beats] {
                let limit = repeatEvery ?? Song.beats
                guard let beat = beat.number, beat >= 0, beat < limit else {
                    throw Refusal("\(place) has a beat of \(beat.text ?? "something else"). " + (repeatEvery == nil
                        ? "The loop runs from beat 0 up to, but not including, 16."
                        : "With repeat_every \(limit.plain), beats run from 0 up to, but not including, \(limit.plain)."))
                }
                for start in stride(from: beat, to: Song.beats, by: limit) {
                    notes += try pitches(entry["pitches"] ?? entry["pitch"], for: instrument, place: place).map { pitch, drum in
                        Note(beat: start, length: length, pitch: pitch, velocity: max(velocity, 0.05), drum: drum, row: drum?.row ?? (instrument.isPercussion ? 0 : nil))
                    }
                }
            }
        }
        // The same note twice at the same moment is only louder, never intended.
        var seen = Set<[Double]>()
        notes = notes.filter { seen.insert([$0.beat, Double($0.pitch)]).inserted }.sorted { ($0.beat, $0.pitch) < ($1.beat, $1.pitch) }
        guard notes.count <= 512 else { throw Refusal("That is \(notes.count) notes. A track holds up to 512.") }
        return notes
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

    private static func drum(_ name: String) -> (Int, Drum?)? {
        switch Arguments.simple(name) {
        case "kick", "bassdrum", "bd", "35", "36": (36, .kick)
        case "snare", "sd", "38", "40": (38, .snare)
        case "clap", "handclap", "39": (39, .clap)
        case "hat", "hihat", "closedhat", "closedhihat", "hh", "ch", "42", "44": (42, .hat)
        case "openhat", "openhihat", "oh", "ride", "46", "51": (46, .openHat)
        case "tom", "midtom", "45", "47": (45, .tom)
        case "lowtom", "floortom", "41", "43": (41, .tom)
        case "hightom", "48", "50": (50, .tom)
        case "rim", "rimshot", "sidestick", "37": (37, .rim)
        case "cowbell", "56": (56, .cowbell)
        case "crash", "cymbal", "49", "57": (49, .crash)
        default: nil
        }
    }

    /// The shortest list that gives these notes back.
    static func write(_ notes: [Note], for instrument: Instrument) -> String {
        struct Hit: Hashable { var beat, length, velocity: Double }
        struct Shape: Hashable { var pitches: [String]; var length, velocity: Double }
        var chords: [Hit: [Int]] = [:]
        for note in notes { chords[Hit(beat: note.beat, length: note.length, velocity: note.velocity), default: []].append(note.pitch) }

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
            return "{\"beats\":[\(beats.map(\.plain).joined(separator: ","))],\(pitches)\"length\":\(shape.length.plain),\"velocity\":\(shape.velocity.plain)}"
        }.joined(separator: ",\n")
    }
}
