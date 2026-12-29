import Foundation

/// An instrument in the SFZ format: a text file that says which sound file is played by which keys. Most free instruments on the web come like this.
///
/// Helium plays a sound with one loudness and without a player's special techniques, so it takes the files that are meant for a firm, normal note.
public struct SampleMap: Equatable, Sendable {
    public struct Region: Equatable, Sendable {
        /// Where the file is, from the folder of the map.
        public var path: String
        public var keys: ClosedRange<Int>
        /// The note that is heard in it.
        public var note: Double
        /// Where it goes round, in samples of the file.
        public var loop: ClosedRange<Int>?
        /// Where it starts, in samples of the file.
        public var offset = 0
        /// It always sounds the same, whatever key it is on.
        public var isFixed = false
        public var envelope = Envelope()
    }

    /// How loud a note is from its start to its end. A piano that goes round has to die away, which its recording doesn't do by itself.
    public struct Envelope: Hashable, Sendable {
        /// In seconds. `decay` is how long it would take to fall by 100 decibels, and `release` the same once nobody holds it any more.
        public var attack = 0.0, hold = 0.0, decay = 0.0, release: Double?
        /// Where it stops falling, in decibels below the top.
        public var fall = 0.0

        /// The same as a line for a layer, or nil if it makes no difference.
        var shape: Motion? {
            var points: [Motion.Point] = attack > 0.02 ? [.init(0, 0), .init(min(attack, 8), 1)] : [.init(0, 1)]
            if fall > 1 {
                let start = min(attack + hold, 16), pace = max(decay, 0.02) / 100
                if hold > 0.01 { points.append(.init(start, 1)) }
                for drop in [3.0, 6, 12, 20, 30, 45, 60] where drop < fall { points.append(.init(start + drop * pace, pow(10, -drop / 20))) }
                points.append(.init(start + min(fall, 70) * pace, fall >= 60 ? 0 : pow(10, -fall / 20)))
            }
            guard points.count > 1 else { return nil }
            var shape = Motion(1)
            shape.points = points
            return shape
        }
    }

    /// That of the instrument in the middle of its keys.
    var envelope: Envelope { regions.isEmpty ? Envelope() : regions[regions.count / 2].envelope }

    public var regions: [Region] = []

    public init(_ regions: [Region]) { self.regions = regions }

    /// `include` reads another file that is named in this one.
    public init(_ text: String, include: (String) -> String? = { _ in nil }) {
        var words: [String: String] = [:], folder = "", levels: [[String: String]] = [[:], [:], [:], [:], [:]], all: [[String: String]] = [], level = 0, isControl = false
        func close() { if level == 4 { all.append(levels.reduce(into: [:]) { $0.merge($1) { $1 } }) } }
        func read(_ text: String, depth: Int) {
            let text = text.replacing(/\/\*(?s:.*?)\*\//, with: " ")
            for var line in text.split(whereSeparator: \.isNewline).map(String.init) {
                if let comment = line.range(of: "//") { line = String(line[..<comment.lowerBound]) }
                line = line.trimmingCharacters(in: .whitespaces)
                if let found = line.firstMatch(of: /^#define\s+(\$\w+)\s+(\S+)/) {
                    words[String(found.1)] = String(found.2)
                    continue
                }
                if line.contains("$") { for word in words.keys.sorted(by: { $0.count > $1.count }) { line = line.replacing(word, with: words[word]!) } }
                if let found = line.firstMatch(of: /^#include\s+"([^"]+)"/) {
                    if depth < 8, let more = include(String(found.1).replacing("\\", with: "/")) { read(more, depth: depth + 1) }
                    continue
                }
                // A name can have spaces, so a value ends where the next word with a “=” begins, or a new part.
                for found in line.matches(of: /<(\w+)>|(\w+)=(.*?)(?=\s+\w+=|\s*<\w+>|\s*$)/) {
                    if let header = found.1 {
                        close()
                        isControl = header == "control"
                        level = ["global": 1, "master": 2, "group": 3, "region": 4][String(header)] ?? 0
                        for index in max(level, 1)..<5 where level > 0 { levels[index] = [:] }
                    } else if let key = found.2, let value = found.3 {
                        if isControl {
                            if key == "default_path" { folder = String(value) }
                        } else if level > 0 {
                            levels[level][String(key)] = key == "sample" && !value.hasPrefix("*") ? folder + value : String(value)
                        }
                    }
                }
            }
        }
        read(text, depth: 0)
        close()
        regions = Self.choose(all)
    }

    private static func choose(_ all: [[String: String]]) -> [Region] {
        func number(_ words: [String: String], _ key: String) -> Double? { words[key].flatMap(Double.init) }
        func key(_ words: [String: String], _ name: String) -> Int? { words[name].flatMap { Int($0) ?? Pitch.parse($0) } }
        // The way it is played when nobody asks for anything else.
        let usual = all.lazy.compactMap { key($0, "sw_default") }.first ?? all.lazy.compactMap { key($0, "sw_last") }.min()
        let some = all.filter { words in
            guard let sample = words["sample"], !sample.hasPrefix("*"), ["attack", nil].contains(words["trigger"]) else { return false }
            if let technique = key(words, "sw_last"), technique != usual { return false }
            return (number(words, "seq_position") ?? 1) == 1 && (number(words, "lorand") ?? 0) == 0
        }
        guard !some.isEmpty else { return [] }
        /// Firm, but not as hard as somebody can play.
        func distance(_ words: [String: String]) -> Double {
            let low = number(words, "lovel") ?? 0, high = number(words, "hivel") ?? 127
            return low <= 100 && high >= 100 ? 0 : min(abs(low - 100), abs(high - 100))
        }
        var regions: [Region] = []
        for words in some.enumerated().sorted(by: { (distance($0.element), $0.offset) < (distance($1.element), $1.offset) }).map(\.element) {
            let one = key(words, "key"), low = max(key(words, "lokey") ?? one ?? 0, 0), high = min(key(words, "hikey") ?? one ?? 127, 127)
            // Each key has one file: that of the best loudness, and of the first one if there are several.
            guard low <= high, !regions.contains(where: { $0.keys.overlaps(low...high) }) else { continue }
            let center = Double(key(words, "pitch_keycenter") ?? one ?? 60), shift = (number(words, "transpose") ?? 0) + (number(words, "tune") ?? number(words, "pitch") ?? 0) / 100
            var region = Region(path: words["sample"]!.replacing("\\", with: "/"), keys: low...high, note: center - shift)
            region.offset = Int(number(words, "offset") ?? 0)
            region.isFixed = number(words, "pitch_keytrack") == 0
            // Here the time is how long it takes to get to where it stays, in percent.
            let stays = min(max(number(words, "ampeg_sustain") ?? 100, 0), 100), fall = stays > 0.1 ? -20 * log10(stays / 100) : 60, time = number(words, "ampeg_decay") ?? 0
            region.envelope = Envelope(attack: number(words, "ampeg_attack") ?? 0, hold: number(words, "ampeg_hold") ?? 0, decay: fall > 1 ? time / fall * 100 : 0, release: number(words, "ampeg_release").map { $0 * 1.6 }, fall: fall)
            if ["loop_continuous", "loop_sustain"].contains(words["loop_mode"] ?? words["loopmode"] ?? ""), let start = number(words, "loop_start") ?? number(words, "loopstart"), let end = number(words, "loop_end") ?? number(words, "loopend"), end > start, start >= 0 {
                region.loop = Int(start)...Int(end)
            }
            regions.append(region)
        }
        return regions.sorted { $0.keys.lowerBound < $1.keys.lowerBound }
    }

    /// Every key has something else on it, as with drums.
    public var isKit: Bool {
        regions.count > 1 && (regions.allSatisfy(\.isFixed) || regions.allSatisfy { $0.keys.count == 1 } && Set(regions.compactMap { PackPlan.drum(in: $0.path) }).count > 1)
    }

    /// The drum that a key plays, as everybody has agreed on for MIDI.
    static func drum(on key: Int) -> Drum? {
        switch key {
        case 35, 36: .kick
        case 37: .rim
        case 38, 40: .snare
        case 39: .clap
        case 42, 44: .hat
        case 46: .openHat
        case 41, 43, 45, 47, 48, 50: .tom
        case 49, 51, 52, 55, 57, 59: .crash
        case 56: .cowbell
        default: nil
        }
    }
}
