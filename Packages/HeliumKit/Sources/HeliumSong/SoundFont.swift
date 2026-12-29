import Foundation

/// A SoundFont: one file with many instruments in it, often a whole orchestra. This reads which of its recordings are played by which keys, and leaves
/// out everything that shapes them further.
public struct SoundFont {
    public struct Instrument: Sendable {
        public var name: String
        public var isKit: Bool
        public var map: SampleMap
    }

    public private(set) var instruments: [Instrument] = []

    private let data: Data
    private var parts: [String: Range<Int>] = [:]
    private var samples: [Sample] = []

    private struct Sample {
        var name: String, start, end, loopStart, loopEnd: Int, rate, note, cents, kind, partner: Int
    }

    /// Nil if it isn't one, or if its recordings are packed in a way that Helium doesn't know.
    public init?(_ data: Data) {
        self.data = data.startIndex == 0 ? data : Data(data)
        guard text(0, 4) == "RIFF", text(8, 4) == "sfbk" else { return nil }
        find(in: 12..<min(8 + int(4), data.count))
        guard parts["smpl"] != nil, let heads = parts["shdr"] else { return nil }
        samples = stride(from: heads.lowerBound, through: heads.upperBound - 46, by: 46).map { at in
            Sample(name: text(at, 20), start: int(at + 20), end: int(at + 24), loopStart: int(at + 28), loopEnd: int(at + 32), rate: int(at + 36), note: Int(data[at + 40]), cents: Int(Int8(bitPattern: data[at + 41])), kind: short(at + 44), partner: short(at + 42))
        }
        guard !samples.contains(where: { $0.kind & 0x10 != 0 }) else { return nil }
        instruments = presets()
    }

    // MARK: - Reading

    private func text(_ at: Int, _ count: Int) -> String {
        guard at + count <= data.count else { return "" }
        return String(decoding: data[at..<at + count].prefix { $0 != 0 }, as: UTF8.self).trimmingCharacters(in: .whitespaces)
    }

    private func short(_ at: Int) -> Int { at + 2 <= data.count ? Int(data[at]) | Int(data[at + 1]) << 8 : 0 }
    private func int(_ at: Int) -> Int { short(at) | short(at + 2) << 16 }

    private mutating func find(in range: Range<Int>) {
        var at = range.lowerBound
        while at + 8 <= range.upperBound {
            let name = text(at, 4), size = int(at + 4), end = min(at + 8 + size, range.upperBound)
            if name == "LIST" { if at + 12 <= end { find(in: at + 12..<end) } } else { parts[name] = at + 8..<end }
            at += 8 + size + size % 2
        }
    }

    // MARK: - What is played by which keys

    /// Numbers that a zone sets, by what they are about.
    private typealias Zone = [Int: Int]

    private enum Word { static let keys = 43, loudness = 44, instrument = 41, sample = 53, loop = 54, semitones = 51, cents = 52, root = 58, scale = 56, startLoop = 2, endLoop = 3, attack = 34, hold = 35, decay = 36, fall = 37, release = 38 }

    private func zones(_ bags: String, _ words: String, _ range: Range<Int>) -> [Zone] {
        guard let bags = parts[bags], let words = parts[words] else { return [] }
        return range.compactMap { index in
            let at = bags.lowerBound + index * 4
            guard at + 8 <= bags.upperBound else { return nil }
            let first = short(at), last = short(at + 4)
            guard first <= last, words.lowerBound + last * 4 <= words.upperBound else { return nil }
            return (first..<last).reduce(into: Zone()) { zone, word in zone[short(words.lowerBound + word * 4)] = short(words.lowerBound + word * 4 + 2) }
        }
    }

    private static func range(_ zone: Zone, _ word: Int) -> ClosedRange<Int> {
        guard let value = zone[word], value & 255 <= value >> 8 else { return 0...127 }
        return value & 255...min(value >> 8, 127)
    }

    private static func signed(_ value: Int?) -> Int { Int(Int16(truncatingIfNeeded: value ?? 0)) }

    private func presets() -> [Instrument] {
        guard let heads = parts["phdr"], let inner = parts["inst"] else { return [] }
        var instruments: [(place: Int, Instrument)] = []
        for at in stride(from: heads.lowerBound, to: heads.upperBound - 38, by: 38) {
            let first = short(at + 24), last = short(at + 38 + 24)
            guard first <= last else { continue }
            var found: [(region: SampleMap.Region, distance: Int)] = [], everywhere = Zone()
            for zone in zones("pbag", "pgen", first..<last) {
                guard let index = zone[Word.instrument] else {
                    everywhere = zone
                    continue
                }
                let place = inner.lowerBound + index * 22
                guard place + 44 <= inner.upperBound else { continue }
                found += regions(zones("ibag", "igen", short(place + 20)..<max(short(place + 42), short(place + 20))), in: everywhere.merging(zone) { $1 })
            }
            // Each key has one recording: that of the best loudness, and of the first one if there are several.
            var regions: [SampleMap.Region] = []
            for (region, _) in found.enumerated().sorted(by: { ($0.element.distance, $0.offset) < ($1.element.distance, $1.offset) }).map(\.element) where !regions.contains(where: { $0.keys.overlaps(region.keys) }) { regions.append(region) }
            let bank = short(at + 22), name = text(at, 20)
            guard !regions.isEmpty, !name.isEmpty else { continue }
            instruments.append((bank * 128 + short(at + 20), Instrument(name: name, isKit: bank == 128, map: SampleMap(regions.sorted { $0.keys.lowerBound < $1.keys.lowerBound }))))
        }
        return instruments.sorted { $0.place < $1.place }.map(\.1)
    }

    private func regions(_ zones: [Zone], in preset: Zone) -> [(SampleMap.Region, Int)] {
        var everywhere = Zone()
        return zones.compactMap { zone in
            guard let index = zone[Word.sample] else {
                everywhere = zone
                return nil
            }
            let words = everywhere.merging(zone) { $1 }, keys = Self.range(words, Word.keys).clamped(to: Self.range(preset, Word.keys))
            guard samples.indices.contains(index), Self.range(words, Word.keys).overlaps(Self.range(preset, Word.keys)) else { return nil }
            let sample = samples[index], loudness = Self.range(words, Word.loudness)
            // One side of two is enough to know: the file has both.
            guard sample.kind & 15 != 2 || !samples.indices.contains(sample.partner) || samples[sample.partner].kind & 15 != 4 else { return nil }
            let root = words[Word.root].flatMap { $0 <= 127 ? $0 : nil } ?? min(sample.note, 127)
            let shift = Double(Self.signed(words[Word.semitones]) + Self.signed(preset[Word.semitones])) + Double(Self.signed(words[Word.cents]) + Self.signed(preset[Word.cents]) + sample.cents) / 100
            var region = SampleMap.Region(path: Self.path(index), keys: keys, note: Double(root) - shift)
            region.isFixed = words[Word.scale] == 0
            // Times are in cents of a second, and what a preset says is added.
            func time(_ word: Int) -> Double { words[word] == nil && preset[word] == nil ? 0 : pow(2, Double((words[word].map(Self.signed) ?? -12_000) + Self.signed(preset[word])) / 1200) }
            region.envelope = .init(attack: time(Word.attack), hold: time(Word.hold), decay: time(Word.decay), release: words[Word.release] == nil ? nil : time(Word.release), fall: Double(min(max(Self.signed(words[Word.fall]) + Self.signed(preset[Word.fall]), 0), 1000)) / 10)
            let start = sample.loopStart - sample.start + Self.signed(words[Word.startLoop]), end = sample.loopEnd - sample.start + Self.signed(words[Word.endLoop])
            if (words[Word.loop] ?? 0) & 1 == 1, start >= 0, end > start + 8 { region.loop = start...end }
            return (region, loudness.contains(100) ? 0 : min(abs(loudness.lowerBound - 100), abs(loudness.upperBound - 100)))
        }
    }

    // MARK: - The recordings

    private static func path(_ index: Int) -> String { "\(index).wav" }

    /// Puts the recordings that are needed into a folder, for whoever reads them like any others.
    public func write(_ paths: Set<String>, to folder: URL) throws {
        for path in paths { try file(at: path)?.write(to: folder.appending(path: path)) }
    }

    /// One of its recordings as a WAV file, with both sides if it has two.
    public func file(at path: String) -> Data? {
        guard let index = Int(path.dropLast(4)), samples.indices.contains(index), let all = parts["smpl"] else { return nil }
        let sample = samples[index], count = sample.end - sample.start
        guard count > 0, sample.start >= 0, sample.rate > 0, all.lowerBound + sample.end * 2 <= all.upperBound else { return nil }
        func side(_ sample: Sample) -> Data { data[all.lowerBound + sample.start * 2..<all.lowerBound + sample.end * 2] }
        var sound = side(sample), channels = 1
        if sample.kind & 15 == 4, samples.indices.contains(sample.partner) {
            let other = samples[sample.partner]
            if other.kind & 15 == 2, other.end - other.start == count, other.start >= 0, all.lowerBound + other.end * 2 <= all.upperBound {
                let left = sound, right = side(other)
                sound = Data(capacity: count * 4)
                for frame in 0..<count {
                    let (one, two) = (left.startIndex + frame * 2, right.startIndex + frame * 2)
                    sound.append(contentsOf: [left[one], left[one + 1], right[two], right[two + 1]])
                }
                channels = 2
            }
        }
        var file = Data("RIFF".utf8)
        func add(_ value: Int, bytes: Int) { for byte in 0..<bytes { file.append(UInt8(value >> (8 * byte) & 255)) } }
        add(36 + sound.count, bytes: 4)
        file.append(Data("WAVEfmt ".utf8))
        for (value, bytes) in [(16, 4), (1, 2), (channels, 2), (sample.rate, 4), (sample.rate * channels * 2, 4), (channels * 2, 2), (16, 2)] { add(value, bytes: bytes) }
        file.append(Data("data".utf8))
        add(sound.count, bytes: 4)
        return file + sound
    }
}
