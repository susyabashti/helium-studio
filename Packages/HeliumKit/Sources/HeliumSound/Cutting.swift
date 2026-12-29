import Foundation
import HeliumDSP
import HeliumSong
import Synchronization

// Parts of sound files, cut out and played as notes.

extension Tones {
    static let rate = Double(HELIUM_TONE_RATE)

    /// The last few, because somebody who turns a dial needs the same ones again.
    private static let latest = Mutex<[(key: [Snippet], home: Double, tones: Tones)]>([])

    /// `home` is the note at which something without a note of its own sounds as it is. Nil if a file is missing.
    static func cut(_ snippets: [Snippet], home: Double, shelf: Shelf = Shelf()) -> Tones? {
        if let known = latest.withLock({ $0.first { $0.key == snippets && $0.home == home }?.tones }) { return known }
        let ordered = snippets.sorted { ($0.note ?? home) < ($1.note ?? home) }
        let cuts = ordered.compactMap { snippet in shelf.place(named: snippet.file).flatMap { cut(snippet, from: $0, home: home) } }
        guard cuts.count == snippets.count else { return nil }
        // Without a top note, each is good for everything up to the middle between it and the next one.
        let tones = Tones(cuts.enumerated().map { index, tone in
            (tone, index == cuts.count - 1 ? 127 : ordered[index].top ?? Int(((tone.pitch + cuts[index + 1].pitch) / 2).rounded()))
        })
        latest.withLock { $0 = $0.suffix(15) + [(snippets, home, tones)] }
        return tones
    }

    private static func cut(_ snippet: Snippet, from place: URL, home: Double) -> Tone? {
        guard let sides = try? read(place, from: snippet.from, to: snippet.to), let count = sides.map(\.count).min(), count > 16 else { return nil }
        let copies = [sides[0], sides[sides.count - 1]].map { side in
            let copy = UnsafeMutableBufferPointer<Float>.allocate(capacity: count)
            _ = copy.initialize(from: side.prefix(count))
            return copy
        }
        // A cut in the middle of something clicks.
        let rise = min(48, count / 4), fall = min(720, count / 4)
        for side in copies {
            if snippet.from > 0 { for index in 0..<rise { side[index] *= Float(index) / Float(rise) } }
            if snippet.loop == nil { for index in 0..<fall { side[count - 1 - index] *= Float(index) / Float(fall) } }
        }
        var loop = 0..<0
        switch snippet.loop {
        case .between(let start, let end):
            let first = min(max(Int((start - snippet.from) * rate), 0), count - 2)
            loop = first..<min(max(Int((end - snippet.from) * rate), first + 1), count)
        case .somewhere:
            // It has arrived after a while, and it has begun to die away before it is over.
            var start: Int32 = 0, end: Int32 = 0
            helium_design_loop(copies[0].baseAddress, copies[1].baseAddress, Int32(Double(count) * 0.25), Int32(Double(count) * 0.92), &start, &end)
            loop = Int(start)..<Int(end)
        case nil: break
        }
        return Tone(left: copies[0], right: copies[1], pitch: snippet.note ?? home, loop: loop)
    }
}

/// Finds out how a sound file can be used in a sound.
public enum Cutter {
    /// The part that somebody means. Without a start or an end, it begins with the first thing there is to hear and ends with the last.
    public static func snippet(of file: Audio, from: Double? = nil, to: Double? = nil, shelf: Shelf = Shelf()) throws -> Snippet {
        guard let place = shelf.place(of: file) else { throw CocoaError(.fileNoSuchFile) }
        let start = max(from ?? 0, 0), end = min(to ?? .infinity, start + Snippet.longest, max(file.seconds, start + 0.01)), rate = Tones.rate
        let sides = try Tones.read(place, from: start, to: end), samples = zip(sides[0], sides[sides.count - 1]).map { ($0 + $1) / 2 }
        let loud = samples.indices.lazy.map { max(abs(sides[0][$0]), abs(sides[sides.count - 1][$0])) }, highest = loud.max() ?? 0
        var part = Snippet(file: file.fileName, from: start, to: end)
        guard highest > 0 else { return part }
        let first = from == nil ? max((loud.firstIndex { $0 > highest * 0.01 } ?? 0) - 144, 0) : 0
        let last = to == nil ? min((loud.lastIndex { $0 > highest * 0.002 } ?? samples.count) + 960, samples.count) : samples.count
        (part.from, part.to) = (start + Double(first) / rate, min(start + Double(max(last, first + 480)) / rate, end))
        part.note = note(in: Array(samples[first..<max(last, first)]))
        return part
    }

    /// The one note that is heard in it, or nil if there is none, or more than one. The samples have the rate of the engine.
    static func note(in samples: [Float]) -> Double? {
        // Every third sample is enough, and the ones around it keep out what they can't show.
        let few = stride(from: 1, to: samples.count - 1, by: 3).map { (at: Int) -> Float in (samples[at - 1] + samples[at] + samples[at + 1]) / 3 }, rate = Tones.rate / 3
        let size = 2048, longest = 640
        guard few.count >= size + longest else { return few.count >= 1200 ? note(in: few, size: few.count / 2, at: 0, rate: rate) : nil }
        // The start of a note is often still on its way, and the end too quiet to tell.
        let skip = min(800, few.count - size - longest), hop = max((few.count - size - longest - skip) / 12, 1)
        let places = Array(stride(from: skip, through: few.count - size - longest, by: hop))
        let powers = places.map { (at: Int) -> Float in few[at..<at + size].reduce(0) { $0 + $1 * $1 } }, loudest = powers.max() ?? 0
        let loud = zip(places, powers).filter { $0.1 > loudest * 0.03 }.map(\.0), heard = loud.map { (at: Int) -> Double? in note(in: few, size: size, at: at, rate: rate) }, notes = heard.compactMap { $0 }.sorted()
        guard let middle = notes.isEmpty ? nil : notes[notes.count / 2] else { return nil }
        let close = notes.filter { abs($0 - middle) < 0.6 }
        return Double(close.count) >= Double(heard.count) * 0.6 ? close.reduce(0, +) / Double(close.count) : nil
    }

    /// How far a stretch has to be moved to look like itself again.
    private static func note(in samples: [Float], size: Int, at place: Int, rate: Double) -> Double? {
        let longest = min(640, samples.count - place - size), shortest = 6
        guard longest > shortest + 2 else { return nil }
        var alike = [Float](repeating: 0, count: longest + 1)
        samples.withUnsafeBufferPointer { samples in
            for lag in 0...longest where place + size + lag <= samples.count {
                var same: Float = 0, power: Float = 1e-9
                for index in place..<place + size { same += samples[index] * samples[index + lag]; power += samples[index] * samples[index] + samples[index + lag] * samples[index + lag] }
                alike[lag] = 2 * same / power
            }
        }
        // The first hill after the one at zero that is about as high as the highest.
        guard let valley = alike.indices.first(where: { alike[$0] < 0 }) else { return nil }
        let hills = (max(valley, shortest)..<longest).filter { alike[$0] > 0.5 && alike[$0] >= alike[$0 - 1] && alike[$0] > alike[$0 + 1] }
        guard let highest = hills.map({ alike[$0] }).max(), highest > 0.88, let lag = hills.first(where: { alike[$0] > highest * 0.93 }) else { return nil }
        let (a, b, c) = (Double(alike[lag - 1]), Double(alike[lag]), Double(alike[lag + 1])), top = Double(lag) + (a - c) / (2 * (a - 2 * b + c))
        return 69 + 12 * log2(rate / top / 440)
    }
}
