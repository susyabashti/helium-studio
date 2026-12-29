import Foundation
import HeliumDSP
import HeliumSong

/// One note of a sound that was made here, ready to be played over and over.
final class Tone: @unchecked Sendable {
    let left, right: UnsafeMutableBufferPointer<Float>
    let pitch: Double
    /// Where it goes round while somebody holds it. Empty if it dies away by itself.
    let loop: Range<Int>

    init(left: UnsafeMutableBufferPointer<Float>, right: UnsafeMutableBufferPointer<Float>, pitch: Double, loop: Range<Int>) { (self.left, self.right, self.pitch, self.loop) = (left, right, pitch, loop) }

    deinit {
        left.deallocate()
        right.deallocate()
    }

    var seconds: Double { Double(left.count) / Double(HELIUM_TONE_RATE) }

    /// Only before anybody else has it.
    fileprivate func turn(by gain: Float) { for index in left.indices { (left[index], right[index]) = (left[index] * gain, right[index] * gain) } }
}

/// Plays a design as the C++ side of the engine does it. It takes far less time than the note lasts, but it is not for the audio thread.
final class DesignPlayer: @unchecked Sendable {
    private let pointer: OpaquePointer
    private let motions: [UnsafeMutableBufferPointer<Float>]
    private let tones: [Tones]
    private let design: Design
    /// How long a note is played, and from where on it can go round, if it does.
    private let seconds: Double, steady: Double?

    /// Something that only happens once never goes round.
    init(_ design: Design, home: Double, once: Bool) {
        self.design = design
        let longest = design.layers.flatMap { layer in Design.Knob.allCases.compactMap { layer.values[$0]?.length } }.max() ?? 0
        let slowest = (design.layers.flatMap { $0.values.values.compactMap(\.wobble?.rate) } + [1]).min()!
        if let lasts = design.lasts {
            (seconds, steady) = (min(max(lasts, 0.05), 16), nil)
        } else if once {
            (seconds, steady) = (min(max(longest + 1, 4), 16), nil)
        } else {
            // It goes round once everything has arrived, and the room is full.
            let start = min(max(longest, 0.7 + design.value(.space) * min(design.value(.spaceTime), 4) * 0.35), 9)
            (seconds, steady) = (start + min(max(3, 2.4 / slowest), 6), start)
        }

        var motions: [UnsafeMutableBufferPointer<Float>] = [], tones: [Tones] = []
        let step = Double(HELIUM_STEP) / Double(HELIUM_TONE_RATE), count = Int(seconds / step) + 2
        func way(of motion: Motion?, _ isFrequency: Bool, _ range: ClosedRange<Double>) -> HeliumMotion {
            guard let motion else { return HeliumMotion(values: nil, count: 0) }
            let values = motion.values(every: step, count: count, isFrequency: isFrequency, in: range), copy = UnsafeMutableBufferPointer<Float>.allocate(capacity: values.count)
            _ = copy.initialize(from: values)
            motions.append(copy)
            return HeliumMotion(values: copy.baseAddress, count: Int32(copy.count))
        }
        let layers = design.layers.map { layer in
            func motion(_ knob: Design.Knob) -> HeliumMotion { way(of: layer.values[knob], knob.isFrequency, knob.range) }
            func value(_ knob: Design.Knob) -> Float { Float(layer.value(knob)) }
            var next = HeliumLayer()
            let (kind, gain, partials) = Self.source(of: layer)
            next.source = Int32(kind.rawValue)
            next.partialCount = Int32(partials.count / (kind == HeliumSourceBody ? 3 : 1))
            withUnsafeMutableBytes(of: &next.partials) { bytes in
                for (index, value) in partials.enumerated() { bytes.bindMemory(to: Float.self)[index] = Float(value) }
            }
            if case .recorded(let instrument) = layer.source, let recorded = Tones.read(instrument) {
                tones.append(recorded)
                (next.tones, next.toneCount) = (recorded.list.baseAddress, Int32(recorded.list.count))
            }
            if case .files(let snippets) = layer.source, let cut = Tones.cut(snippets, home: home) {
                tones.append(cut)
                (next.tones, next.toneCount) = (cut.list.baseAddress, Int32(cut.list.count))
            }
            (next.colour, next.ring) = (value(.color), value(.ring))
            (next.shift, next.hertz) = (value(.octave) * 12 + value(.semitones), value(.hertz))
            (next.players, next.detune, next.loose, next.width, next.pan) = (Int32(layer.value(.players)), value(.detune), value(.loose), value(.width), value(.pan))
            next.gain = Float(gain * pow(10, layer.value(.level) / 20))
            (next.pitch, next.level, next.bend, next.ratio) = (motion(.pitch), motion(.shape), motion(.bend), value(.ratio))
            (next.narrow, next.drive) = (motion(.pulse), motion(.drive))
            next.filter = Int32((layer.filter.map { Design.Filter.allCases.firstIndex(of: $0)! + 1 }) ?? 0)
            (next.cutoff, next.resonance, next.follow) = (motion(.cutoff), motion(.resonance), value(.follow))
            (next.vibrato, next.vibratoRate, next.vibratoDelay) = (value(.vibrato), value(.vibratoRate), value(.vibratoDelay))
            next.peakCount = Int32(layer.peaks.count)
            withUnsafeMutableBytes(of: &next.peaks) { bytes in
                for (index, peak) in layer.peaks.enumerated() { bytes.bindMemory(to: HeliumPeak.self)[index] = HeliumPeak(hertz: Float(peak[0]), decibels: Float(peak[1]), width: Float(peak[2])) }
            }
            return next
        }
        func value(_ knob: Design.Finish) -> Float { Float(design.value(knob)) }
        var finish = HeliumFinish()
        (finish.drive, finish.crush, finish.squeeze, finish.chorus, finish.width) = (value(.drive), value(.crush), value(.squeeze), value(.chorus), value(.width))
        (finish.lows, finish.mids, finish.highs) = (value(.lows), value(.mids), value(.highs))
        (finish.echo, finish.echoTime) = (value(.echo), value(.echoTime))
        (finish.space, finish.spaceTime, finish.spaceTone) = (value(.space), value(.spaceTime), value(.spaceTone))
        finish.lowpass = way(of: design.finish[.lowpass], true, Design.Finish.lowpass.range)
        finish.highpass = way(of: design.finish[.highpass], true, Design.Finish.highpass.range)
        pointer = helium_design_create(layers, Int32(layers.count), &finish)
        (self.motions, self.tones) = (motions, tones)
    }

    deinit {
        helium_design_destroy(pointer)
        for motion in motions { motion.deallocate() }
    }

    /// Which of the engine's sources a layer is, how loud that is to be as loud as the others, and what it is made of.
    private static func source(of layer: Design.Layer) -> (HeliumSource, Double, [Double]) {
        if !layer.harmonics.isEmpty, layer.source != .wave(.body) { return (HeliumSourceWave, 0.3, layer.harmonics) }
        switch layer.source {
        case .wave(.sine): return (HeliumSourceWave, 0.3, [1])
        case .wave(.triangle): return (HeliumSourceWave, 0.3, triangle)
        case .wave(.square): return (HeliumSourceSquare, 0.3, [])
        case .wave(.saw): return (HeliumSourceSaw, 0.3, [])
        case .wave(.pulse): return (HeliumSourcePulse, 0.3, [])
        case .wave(.noise): return (HeliumSourceNoise, 0.5, [])
        case .wave(.string): return (HeliumSourceString, 0.8, [])
        case .wave(.body): return (HeliumSourceBody, 0.4, layer.partials.flatMap(\.self))
        case .recorded, .files: return (HeliumSourceTones, 0.9, [])
        }
    }

    /// Every other harmonic, turned around each time.
    private static let triangle: [Double] = (1...64).map { number in
        let strength = 1 / Double(number * number)
        return number % 4 == 1 ? strength : number % 4 == 3 ? -strength : 0
    }

    /// One note, from its first moment until it has died away, or can go round.
    func play(_ pitch: Double) -> Tone {
        var frames = Int(seconds * Double(HELIUM_TONE_RATE))
        let left = UnsafeMutableBufferPointer<Float>.allocate(capacity: frames), right = UnsafeMutableBufferPointer<Float>.allocate(capacity: frames)
        helium_design_play(pointer, Float(pitch), Int32(frames), left.baseAddress, right.baseAddress)
        var loop = 0..<0
        if let steady {
            var start: Int32 = 0, end: Int32 = 0
            helium_design_loop(left.baseAddress, right.baseAddress, Int32(steady * Double(HELIUM_TONE_RATE)), Int32(frames), &start, &end)
            loop = Int(start)..<Int(end)
        } else {
            // It can be over long before that, and what nobody hears only takes up room.
            while frames > 9600, (frames - 4800..<frames).allSatisfy({ abs(left[$0]) + abs(right[$0]) < 1e-5 }) { frames -= 4800 }
            let fall = min(Int(0.25 * Double(HELIUM_TONE_RATE)), frames / 4)
            for index in 0..<fall {
                let share = Float(fall - index) / Float(fall)
                left[frames - fall + index] *= share * share
                right[frames - fall + index] *= share * share
            }
        }
        return Tone(left: .init(rebasing: left[..<frames]), right: .init(rebasing: right[..<frames]), pitch: pitch, loop: loop)
    }
}

/// A sound that somebody made, as it is played: some of its notes, or the hits of a kit.
struct Batch: Hashable, Sendable {
    /// The same for everything that sounds the same, whatever it is called.
    struct Key: Hashable, Sendable {
        var kind: OwnSound.Kind, home: Int, hits: [OwnSound.Hit]

        init(_ sound: OwnSound) {
            (kind, home) = (sound.kind, sound.home)
            hits = sound.played.map { hit in
                var hit = hit
                hit.name = ""
                return hit
            }
        }
    }

    var key: Key
    /// The notes that are played, or the places of the hits.
    var places: Set<Int>

    /// The tones that a track needs. A note can be moved a little, so not every one has its own.
    init(_ sound: OwnSound, notes: [Note]) {
        key = Key(sound)
        switch sound.kind {
        case .kit: places = Set(key.hits.indices)
        case .hit: places = [sound.home]
        case .notes: places = Set(notes.map { Self.place(of: $0.pitch) })
        }
    }

    /// The place that a note belongs to is a function of its pitch alone, so more notes of a sound never change those that are there.
    /// Every third key. Moved by one, a note still sounds like itself.
    static func place(of pitch: Int) -> Int { min(max((pitch + 1) / 3 * 3, 12), 120) }
}

extension Batch.Key {
    /// What the engine plays: each tone up to the middle between it and the next one.
    func bank(of tones: [Int: Tone]) -> Tones {
        guard kind != .kit else { return Tones(hits.indices.compactMap { index in tones[index].map { ($0, hits[index].drum?.rawValue ?? 0) } }) }
        let places = tones.keys.sorted()
        return Tones(places.enumerated().map { index, place in (tones[place]!, index + 1 < places.count ? (place + places[index + 1]) / 2 : 127) })
    }
}

/// Makes the notes of sounds, and keeps what it needs for more of them.
actor Bakery {
    private struct Oven {
        var players: [DesignPlayer]
        /// For each player: how much louder it has to be, and the note that told so.
        var firsts: [Task<(gain: Float, tone: Tone), Never>]
    }
    private var ovens: [Batch.Key: Task<Oven, Never>] = [:]

    /// Sounds are made to be about as loud as Helium's own instruments, in LUFS, and never louder than a drum at their highest point.
    private static let loudness: Float = -21, peak: Float = 0.7

    /// All of these notes, side by side. One of them tells how loud the sound is, and the others wait for that only at their end.
    func bake(_ batch: Batch, without done: Set<Int>) async -> [Int: Tone] {
        let oven = await oven(for: batch.key).value, places = batch.places.subtracting(done), isKit = batch.key.kind == .kit
        return await withTaskGroup(of: (Int, Tone).self) { group in
            for place in places {
                group.addTask {
                    let first = oven.firsts[isKit ? place : 0]
                    if isKit || place == batch.key.home { return (place, await first.value.tone) }
                    let tone = oven.players[0].play(Double(place))
                    tone.turn(by: await first.value.gain)
                    return (place, tone)
                }
            }
            return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
    }

    private func oven(for key: Batch.Key) -> Task<Oven, Never> {
        if let oven = ovens[key] { return oven }
        let once = key.kind != .notes
        let task = Task.detached(priority: .userInitiated) {
            let players = key.hits.map { DesignPlayer($0.design, home: Double(key.home), once: once) }
            return Oven(players: players, firsts: players.map { player in
                Task.detached(priority: .userInitiated) {
                    let tone = player.play(Double(key.home)), gain = Self.gain(of: tone, once: once)
                    tone.turn(by: gain)
                    return (gain, tone)
                }
            })
        }
        ovens[key] = task
        return task
    }

    /// Lets go of all others.
    func keep(_ keys: Set<Batch.Key>) { ovens = ovens.filter { keys.contains($0.key) } }

    private static func gain(of tone: Tone, once: Bool) -> Float {
        let count = tone.left.count, heard = helium_listen(tone.left.baseAddress, tone.right.baseAddress, Int32(count), Double(HELIUM_TONE_RATE), nil)
        let highest = max(tone.left.lazy.map(abs).max() ?? 0, tone.right.lazy.map(abs).max() ?? 0)
        guard highest > 1e-5, heard.loudness > HELIUM_SILENCE else { return 1 }
        return min(pow(10, ((once ? loudness + 5 : loudness) - heard.loudness) / 20), (once ? peak * 1.25 : peak) / highest)
    }
}
