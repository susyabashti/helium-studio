import Foundation

/// What becomes of a folder full of samples, as producers give them away: every file is a sound, and the drums among them are a kit as well.
///
/// All there is to go by are the names, and what Helium hears in the files. Most packs say what is what in one of the two.
public struct PackPlan {
    /// A sound file in the pack.
    public struct Item: Sendable {
        /// Where it is in the pack, such as Drums/Kicks/Kick 01.wav.
        public var path: String
        public var file: Audio
        public var part: Snippet

        public init(path: String, file: Audio, part: Snippet) { (self.path, self.file, self.part) = (path, file, part) }
    }

    /// An instrument in the pack that says itself which key plays which file.
    public struct Instrument: Sendable {
        public var path: String
        public var map: SampleMap
        public var isKit: Bool

        public init(path: String, map: SampleMap, isKit: Bool? = nil) { (self.path, self.map, self.isKit) = (path, map, isKit ?? map.isKit) }

        var name: String { path.split(separator: "/").last.map { $0.replacing(/\.[sS][fF][zZ]$/, with: "").replacing(/[-_ ]\d{8}$/, with: "").replacing("_", with: " ").trimmingCharacters(in: .whitespaces) } ?? path }
    }

    /// As many files as one pack can have, and as many instruments.
    public static let most = 600, mostInstruments = 300
    /// Anything longer is a piece of music and not a sound.
    static let longest = 20.0

    public static func pack(named name: String, _ items: [Item]) -> Pack {
        let sorted = items.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        var names: Set<String> = [], sounds: [OwnSound] = [], hits: [Drum: OwnSound] = [:]
        for item in sorted where item.file.seconds <= longest {
            var sound = sound(item)
            sound.name = free(sound.name, &names)
            sounds.append(sound)
            if let drum = drum(in: item.path), !isLoop(item), hits[drum] == nil { hits[drum] = sound }
        }
        if hits.count > 1, hits[.kick] != nil || hits[.snare] != nil {
            var kit = OwnSound(name: free("\(name) kit", &names), about: "The first drum of each kind in this pack", kind: .kit, Drum.allCases.compactMap { drum in
                hits[drum].map { OwnSound.Hit(name: $0.name, drum: drum, $0.hits[0].design) }
            })
            kit.files = Drum.allCases.compactMap { hits[$0]?.files.first }
            sounds.insert(kit, at: 0)
        }
        return Pack(name: name, sounds)
    }

    /// A pack of instruments. `files` has what they need, by where it is in the pack.
    public static func pack(named name: String, _ instruments: [Instrument], _ files: [String: Audio], rate: (Audio) -> Double) -> Pack {
        var names: Set<String> = [], sounds: [OwnSound] = []
        for instrument in instruments {
            let title = instrument.name, folder = instrument.path.split(separator: "/").dropLast().last.map(String.init)
            var sound = OwnSound(name: free(title.isEmpty ? "Sound" : title, &names), about: folder ?? (instrument.isKit ? "Drums" : "Plays notes"), kind: .notes, Design([]))
            func snippet(_ region: SampleMap.Region) -> Snippet? {
                guard let file = files[region.path] else { return nil }
                let rate = rate(file), start = min(Double(region.offset) / rate, max(file.seconds - 0.05, 0)), end = min(file.seconds, start + Snippet.longest)
                guard end > start else { return nil }
                var part = Snippet(file: file.fileName, from: start, to: end)
                if let loop = region.loop, Double(loop.lowerBound) / rate >= start, Double(loop.upperBound) / rate <= end { part.loop = .between(Double(loop.lowerBound) / rate, Double(loop.upperBound) / rate) }
                return part
            }
            if instrument.isKit {
                var hits: [Drum: Snippet] = [:]
                for region in instrument.map.regions {
                    // Its name is more to be trusted than the key it is on.
                    guard let drum = drum(in: region.path) ?? region.keys.lazy.compactMap(SampleMap.drum).first, hits[drum] == nil, var part = snippet(region) else { continue }
                    part.loop = nil
                    hits[drum] = part
                }
                guard !hits.isEmpty else { continue }
                sound.kind = .kit
                sound.hits = Drum.allCases.compactMap { drum in hits[drum].map { OwnSound.Hit(name: drum.name.prefix(1).uppercased() + drum.name.dropFirst(), drum: drum, Design([.init(.files([$0]))])) } }
            } else {
                var parts = instrument.map.regions.compactMap { region -> Snippet? in
                    guard var part = snippet(region) else { return nil }
                    (part.note, part.top) = (min(max(region.note, 0), 127), region.keys.upperBound)
                    return part
                }
                // Helium plays every third note once, so it can't use more than that.
                while parts.count > 48 { parts = parts.enumerated().filter { $0.offset % 2 == 1 || $0.offset == parts.count - 1 }.map(\.element) }
                guard !parts.isEmpty else { continue }
                let notes = parts.compactMap(\.note).sorted()
                sound.home = min(max(Int(notes[notes.count / 2].rounded()), 12), 108)
                let envelope = instrument.map.envelope
                sound.hits = [OwnSound.Hit(name: sound.name, Design([.init(.files(parts), envelope.shape.map { [.shape: $0] } ?? [:])], release: envelope.release.flatMap { $0 > 0.05 ? min($0 * 0.4, 6) : nil }))]
            }
            let needed = sound.fileNames
            var seen: Set<Audio.ID> = []
            sound.files = instrument.map.regions.compactMap { files[$0.path] }.filter { needed.contains($0.fileName) && seen.insert($0.id).inserted }
            sounds.append(sound)
        }
        return Pack(name: name, sounds)
    }

    private static func sound(_ item: Item) -> OwnSound {
        let folders = item.path.split(separator: "/").dropLast(), name = item.file.name.replacing("_", with: " ").trimmingCharacters(in: .whitespaces)
        let isHit = isLoop(item) || drum(in: item.path) != nil || said(in: item.file.name) == nil && item.part.note == nil
        var part = item.part, home = 60
        if isHit {
            part.note = nil
        } else {
            // What the name says has no octave most of the time, and what Helium hears can be an octave off, so they help each other.
            let heard = part.note
            if let (tone, octave) = said(in: item.file.name) {
                let near = heard ?? Double(octave.map { tone + ($0 + 1) * 12 } ?? tone + 60), key = Int(near.rounded()), off = ((tone - key) % 12 + 18) % 12 - 6
                part.note = abs(off) <= 1 && heard != nil ? heard : Double(octave.map { tone + ($0 + 1) * 12 } ?? key + off)
            }
            home = min(max(Int((part.note ?? 60).rounded()), 12), 108)
        }
        var sound = OwnSound(name: name.isEmpty ? "Sound" : name, about: about(item, folders.last.map(String.init), isHit: isHit), kind: isHit ? .hit : .notes, home: home, Design([.init(.files([part]))]))
        sound.files = [item.file]
        return sound
    }

    private static func about(_ item: Item, _ folder: String?, isHit: Bool) -> String {
        let tempo = item.file.tempo ?? Audio.tempo(in: item.file.name)
        if isLoop(item) { return tempo.map { "A loop at \(Int($0.rounded())) beats per minute" } ?? "A loop" }
        if let drum = drum(in: item.path) { return drum.name.prefix(1).uppercased() + drum.name.dropFirst() }
        return folder ?? (isHit ? "One hit" : "Plays notes")
    }

    static func isLoop(_ item: Item) -> Bool {
        let words = words(in: item.path)
        return words.contains("loop") || words.contains("loops") || Audio.tempo(in: item.file.name) != nil && item.file.seconds > 1.5
    }

    private static func words(in path: String) -> [String] {
        // “KickHard01” is three words as well.
        var text = "", last: Character = " "
        for letter in path {
            if letter.isUppercase && last.isLowercase || letter.isNumber != last.isNumber { text.append(" ") }
            text.append(letter.isLetter || letter.isNumber ? letter : " ")
            last = letter
        }
        return text.lowercased().split(separator: " ").map(String.init)
    }

    /// Which drum a file is. Its own name says more than that of its folder.
    static func drum(in path: String) -> Drum? {
        for part in path.split(separator: "/").reversed() {
            let words = words(in: String(part).replacing(/\.[A-Za-z0-9]{1,5}$/, with: "")), all = Set(words.map { $0.count > 3 && $0 != "bass" && $0.hasSuffix("s") ? String($0.dropLast()) : $0 })
            func has(_ names: String...) -> Bool { !all.isDisjoint(with: names) }
            if has("bass"), !has("drum") { return nil }
            if has("openhat", "ohat", "oh") || has("open") && has("hat", "hihat", "hh") { return .openHat }
            if has("hat", "hihat", "hh", "ch", "closedhat") { return .hat }
            if has("kick", "bd", "kik") || has("bass") && has("drum") { return .kick }
            if has("rim", "rimshot", "sidestick") { return .rim }
            if has("snare", "sd", "snr") { return .snare }
            if has("clap", "clp", "snap") { return .clap }
            if has("cowbell") { return .cowbell }
            if has("crash", "cymbal", "ride", "splash") { return .crash }
            if has("tom") { return .tom }
        }
        return nil
    }

    /// The note that a name ends with or has in it, such as “Pluck C#3” or “Bass_F”.
    static func said(in name: String) -> (tone: Int, octave: Int?)? {
        guard let found = name.matches(of: /(?:^|[\s_\-(\[])([A-G])([#♯b♭]?)(-?\d)?(?:m|min|maj)?(?=$|[\s_\-.)\]])/).last, let (tone, _) = Pitch.parseTone(Substring(String(found.1) + String(found.2))) else { return nil }
        // “Plan A” and “Take B” are no notes, and neither is a lone letter at the start.
        if found.2.isEmpty, found.3 == nil, found.range.lowerBound == name.startIndex || name[..<found.range.lowerBound].lowercased().hasSuffix("take") { return nil }
        return ((tone % 12 + 12) % 12, found.3.flatMap { Int($0) })
    }

    private static func free(_ name: String, _ taken: inout Set<String>) -> String {
        let base = String(name.prefix(48)), one = sequence(first: 1) { $0 + 1 }.lazy.map { $0 == 1 ? base : "\(base) \($0)" }.first { !taken.contains(Sounds.simple($0)) }!
        taken.insert(Sounds.simple(one))
        return one
    }
}
