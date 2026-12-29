import Foundation
import HeliumDSP
import HeliumSong

extension Portrait {
    /// `from` is where the part begins that goes round, if there is one.
    init(left: UnsafeBufferPointer<Float>, right: UnsafeBufferPointer<Float>, rate: Double = Double(HELIUM_TONE_RATE), isHeld: Bool) {
        let count = min(left.count, right.count), bands = Int(HELIUM_BANDS), steps = max(count / Int(rate / Double(HELIUM_MOMENTS)), 1)
        var levels = [Float](repeating: 0, count: steps * bands)
        // Helium listens in twentieths of a second. Something shorter is drawn out with silence.
        var heard = HeliumImpression()
        let whole = Int(rate / Double(HELIUM_MOMENTS))
        if count >= whole { heard = helium_listen(left.baseAddress, right.baseAddress, Int32(count), rate, &levels) }

        var shape = [Float](repeating: 0, count: Self.moments), brightness = shape, power = shape
        for moment in 0..<Self.moments {
            let from = count * moment / Self.moments, to = max(count * (moment + 1) / Self.moments, from + 1)
            var most: Float = 0
            for index in from..<min(to, count) {
                most = max(most, abs(left[index]), abs(right[index]))
                power[moment] += left[index] * left[index] + right[index] * right[index]
            }
            shape[moment] = most
            let step = min(from / whole, steps - 1) * bands, powers = levels[step..<(step + bands)], sum = powers.reduce(0, +)
            brightness[moment] = sum > 0 ? zip(powers, 0...).reduce(0) { $0 + $1.0 * Float($1.1) } / sum / Float(bands - 1) : moment > 0 ? brightness[moment - 1] : 0
        }
        let highest = max(shape.max() ?? 0, 1e-6)
        // It is there once it is about as loud as it is for most of the time.
        let usual = power.sorted()[Self.moments * 3 / 4], start = power.firstIndex { $0 > usual * 0.5 } ?? 0
        var octaves = [Double](repeating: 0, count: bands / 2)
        for (index, power) in levels.enumerated() { octaves[index % bands / 2] += Double(power) }
        let sum = max(octaves.reduce(0, +), 1e-12)
        self.init(
            shape: shape.map { $0 / highest }, brightness: brightness, seconds: Double(count) / rate, isHeld: isHeld,
            attack: Double(start) / Double(Self.moments) * Double(count) / rate, width: Double(heard.width), octaves: octaves.map { 10 * log10($0 / sum + 1e-9) }
        )
    }

    init(_ tone: Tone) { self.init(left: UnsafeBufferPointer(tone.left), right: UnsafeBufferPointer(tone.right), isHeld: !tone.loop.isEmpty) }

    /// Of something that somebody recorded, all of it together.
    public init(_ recording: Recording) {
        let samples = recording.samples.map { Float($0) / 32_768 }
        self = samples.withUnsafeBufferPointer { Portrait(left: $0, right: $0, rate: Double(recording.rate), isHeld: false) }
    }
}

extension Recording {
    /// On one side and with every second sample, which is how agents listen.
    public init(_ taste: Tryout.Taste) {
        // Keeps out what can't be written with so few samples and would come back as something else.
        let reach = 24, weights = (-reach...reach).map { (at: Int) -> Float in
            let x = Double(at) * 0.46, fade = 0.5 + 0.5 * cos(.pi * Double(at) / Double(reach + 1))
            return Float((at == 0 ? 1 : sin(.pi * x) / (.pi * x)) * 0.46 * fade)
        }
        let count = min(taste.left.count, taste.right.count)
        let samples = stride(from: 0, to: count, by: 2).map { at -> Int16 in
            var sum: Float = 0
            for index in max(at - reach, 0)...min(at + reach, count - 1) { sum += (taste.left[index] + taste.right[index]) * weights[index - at + reach] }
            return Int16((max(-1, min(sum / 2, 1)) * 32_767).rounded())
        }
        self.init(samples: samples, rate: Int(HELIUM_TONE_RATE) / 2)
    }
}

/// Sounds on their own, without a song around them.
public enum Tryout {
    /// Samples in a second.
    public static let rate = Double(HELIUM_TONE_RATE)

    /// What one of them sounds like, and what it looks like: one picture for each hit.
    public struct Taste: Sendable {
        public var left, right: [Float]
        public var portraits: [Portrait]
        public var seconds: Double { Double(left.count) / Tryout.rate }
    }

    /// Plays a sound the way that shows what it can do: three notes, the one hit, or all hits of a kit one after another. With `key` it is
    /// that note alone.
    public static func taste(_ sound: OwnSound, key: Int? = nil) async -> Taste {
        let notes = notes(for: sound, key: key), batch = Batch(sound, notes: notes)
        let tones = await Bakery().bake(batch, without: []), bank = batch.key.bank(of: tones)
        var song = Song()
        song.tempo = 120
        var track = Track(name: "", sound, notes: notes)
        track.effects = [.pump: 0]
        song.tracks[.lead] = track
        let synth = Synth(sampleRate: Double(HELIUM_TONE_RATE))
        synth.setArrangement(Arrangement(always: song), tones: { _ in bank })
        // As long as it takes for the last note to die away.
        let end = notes.last.map { note in note.beat / 2 + (sound.kind == .notes ? note.length / 2 + Double(HeliumPatch(track).release) * 5 : tones.values.map(\.seconds).max() ?? 2) } ?? 1
        let (left, right) = SoundFile.render(synth, beats: min(end, 7.9) * 2, tempo: 120)
        let first = sound.kind == .kit ? sound.hits.indices.compactMap { tones[$0] } : [tones[key.map(Batch.place(of:)) ?? sound.home] ?? tones[Batch.place(of: sound.home)] ?? tones.values.first].compactMap(\.self)
        return Taste(left: left, right: right, portraits: first.map(Portrait.init))
    }

    private static func notes(for sound: OwnSound, key: Int?) -> [Note] {
        if let key { return [Note(beat: 0, length: 2.4, pitch: key, drum: sound.kind == .kit ? sound.hits.first { $0.drum?.pitch == key }?.drum : nil)] }
        switch sound.kind {
        case .hit: return [Note(beat: 0, length: 1, pitch: sound.home)]
        case .kit: return sound.hits.enumerated().compactMap { index, hit in hit.drum.map { Note($0, beat: Double(index), length: 0.5) } }
        case .notes: return [Note(beat: 0, length: 3, pitch: sound.home), Note(beat: 3, length: 1.5, pitch: sound.home + 7), Note(beat: 4.5, length: 3.5, pitch: sound.home + 12)]
        }
    }
}
