import Foundation

/// How a sound is made from nothing: which sounds lie on top of each other, how each of them moves, and what they go through together.
///
/// An agent writes this, or somebody's hand on a dial does. It is only a recipe of a few hundred words, so a song can carry it along, and
/// it always comes out the same.
public struct Design: Hashable, Sendable {
    public var layers: [Layer]
    /// What all layers go through together.
    public var finish: [Finish: Motion] = [:]
    /// Seconds a note takes to die away after somebody lets go of it. It depends on the room if there is none.
    public var release: Double?

    public init(_ layers: [Layer], finish: [Finish: Motion] = [:], release: Double? = nil) { (self.layers, self.finish, self.release) = (layers, finish, release) }

    public static let mostLayers = 12

    /// One of the sounds that lie on top of each other.
    public struct Layer: Hashable, Sendable {
        public var source: Source
        public var values: [Knob: Motion] = [:]
        public var filter: Filter?
        /// How strong each harmonic of a wave is, from the note itself up.
        public var harmonics: [Double] = []
        /// What rings in a body: how high it is, as a multiple of the note, how strong, and for how many seconds.
        public var partials: [[Double]] = []
        /// Places in the spectrum that stand out, or that are missing: in hertz, in decibels, and how many octaves wide.
        public var peaks: [[Double]] = []

        public init(_ source: Source, _ values: [Knob: Motion] = [:], filter: Filter? = nil, harmonics: [Double] = [], partials: [[Double]] = [], peaks: [[Double]] = []) {
            // A cutoff without a filter means the usual one.
            (self.source, self.values, self.filter, self.harmonics, self.partials, self.peaks) = (source, values, filter ?? (values[.cutoff] == nil ? nil : .low), harmonics, partials, peaks)
        }

        public func value(_ knob: Knob) -> Double { values[knob]?.start ?? knob.usual }
    }

    /// Where a layer's sound comes from.
    public enum Source: Hashable, Sendable {
        case wave(Wave)
        /// An instrument that people recorded.
        case recorded(Instrument)
        /// Parts of sound files. If there are several, each is for the notes up to its top one.
        case files([Snippet])

        /// Those that have a name.
        public static let all: [Source] = Wave.allCases.map(Source.wave) + Instrument.allCases.filter { $0.isRecorded && !$0.isKit }.map(Source.recorded)

        public var name: String {
            switch self {
            case .wave(let wave): wave.rawValue
            case .recorded(let instrument): instrument.name
            case .files: "a sound file"
            }
        }
    }

    public enum Wave: String, CaseIterable, Sendable {
        case sine, triangle, square, saw, pulse, noise, string, body
    }

    public enum Filter: String, CaseIterable, Sendable {
        case low, steep, high, band, notch
    }

    /// Everything about a layer that is a number.
    public enum Knob: String, CaseIterable, CodingKeyRepresentable, Sendable {
        case octave, semitones, hertz, level, pan, players, detune, loose, width, color, ring, shape, pitch, bend, ratio, pulse, drive, cutoff, resonance, follow
        case vibrato, vibratoRate = "vibrato_rate", vibratoDelay = "vibrato_delay"

        public var range: ClosedRange<Double> {
            switch self {
            case .octave: -4...4
            case .semitones: -48...48
            case .hertz: 0...16_000
            case .level: -60...12
            case .pan: -1...1
            case .players: 1...16
            case .detune: 0...100
            case .color: 0...2
            case .ring: 0.02...20
            case .pitch: -60...60
            case .bend: 0...8
            case .ratio: 0.05...32
            case .cutoff: 20...20_000
            case .vibrato: 0...12
            case .vibratoRate: 0.05...20
            case .vibratoDelay: 0...8
            case .loose, .width, .shape, .pulse, .drive, .resonance, .follow: 0...1
            }
        }

        /// Where it stands if nobody says anything.
        public var usual: Double {
            switch self {
            case .players, .ratio, .shape: 1
            case .detune: 10
            case .loose: 0.3
            case .width: 0.6
            case .color, .pulse, .follow: 0.5
            case .ring: 2
            case .cutoff: 20_000
            case .vibratoRate: 5.2
            case .vibratoDelay: 0.4
            default: 0
            }
        }

        /// It can go somewhere while a note sounds.
        public var moves: Bool { [.shape, .pitch, .bend, .pulse, .drive, .cutoff, .resonance].contains(self) }
        /// It is heard in octaves.
        public var isFrequency: Bool { self == .cutoff }
    }

    /// What the whole sound goes through at the end, in this order.
    public enum Finish: String, CaseIterable, CodingKeyRepresentable, Sendable {
        case drive, crush, lows, mids, highs, lowpass, highpass, chorus, squeeze, echo, echoTime = "echo_time", space, spaceTime = "space_time", spaceTone = "space_tone", width

        public var range: ClosedRange<Double> {
            switch self {
            case .lows, .mids, .highs: -18...18
            case .lowpass, .highpass: 20...20_000
            case .echoTime: 0.02...2
            case .spaceTime: 0.1...12
            case .width: 0...2
            default: 0...1
            }
        }

        public var usual: Double {
            switch self {
            case .lowpass: 20_000
            case .highpass: 20
            case .echoTime: 0.35
            case .spaceTime: 2
            case .spaceTone: 0.5
            case .width: 1
            default: 0
            }
        }

        public var moves: Bool { isFrequency }
        public var isFrequency: Bool { self == .lowpass || self == .highpass }
    }

    public func value(_ knob: Finish) -> Double { finish[knob]?.start ?? knob.usual }
}

/// How a number moves while a note sounds. Most stay where they are.
public struct Motion: Hashable, Sendable {
    /// Where it is, and when, in seconds from the start of the note. It goes from one to the next in a straight line.
    public var points: [Point]
    /// It goes back and forth on top of that.
    public var wobble: Wobble?

    public struct Point: Hashable, Sendable {
        public var time, value: Double
        public init(_ time: Double, _ value: Double) { (self.time, self.value) = (time, value) }
    }

    public struct Wobble: Hashable, Sendable {
        /// How far it goes to each side, in the same unit. For a frequency that is in octaves.
        public var depth: Double
        /// Times a second.
        public var rate: Double
        public var shape = Shape.sine
        /// Seconds until it is all there.
        public var delay = 0.0

        public init(depth: Double, rate: Double, shape: Shape = .sine, delay: Double = 0) { (self.depth, self.rate, self.shape, self.delay) = (depth, rate, shape, delay) }
    }

    public enum Shape: String, CaseIterable, Sendable { case sine, triangle, square, up, down }

    public init(_ value: Double) { points = [Point(0, value)] }
    public init(_ points: [(Double, Double)], wobble: Wobble? = nil) { (self.points, self.wobble) = (points.map { Point($0.0, $0.1) }, wobble) }

    public static let mostPoints = 32

    public var start: Double { points.first?.value ?? 0 }
    public var end: Double { points.last?.value ?? 0 }
    public var isStill: Bool { wobble == nil && points.allSatisfy { $0.value == start } }
    /// The last moment at which it goes anywhere, apart from a wobble.
    public var length: Double { points.last?.time ?? 0 }
    public var highest: Double { points.map(\.value).max() ?? 0 }

    /// The same with every value turned into another one.
    public func map(_ change: (Double) -> Double) -> Motion {
        var motion = self
        for index in points.indices { motion.points[index].value = change(points[index].value) }
        return motion
    }

    /// The same in more time, or less.
    public func stretched(by factor: Double) -> Motion {
        var motion = self
        for index in points.indices { motion.points[index].time *= factor }
        return motion
    }

    /// Its value at so many moments, one after the other.
    public func values(every step: Double, count: Int, isFrequency: Bool, in range: ClosedRange<Double>) -> [Float] {
        guard !isStill else { return [Float(min(max(start, range.lowerBound), range.upperBound))] }
        var values: [Float] = [], next = 0
        values.reserveCapacity(count)
        for index in 0..<count {
            let time = Double(index) * step
            while next < points.count, points[next].time <= time { next += 1 }
            var value = next == 0 ? start : points[next - 1].value
            if next > 0, next < points.count {
                let from = points[next - 1], to = points[next], share = (time - from.time) / max(to.time - from.time, 1e-6)
                value = isFrequency ? from.value * pow(to.value / from.value, share) : from.value + (to.value - from.value) * share
            }
            if let wobble {
                let way = wobble.shape.value(at: time * wobble.rate) * wobble.depth * (wobble.delay > 0 ? min(time / wobble.delay, 1) : 1)
                value = isFrequency ? value * exp2(way) : value + way
            }
            values.append(Float(min(max(value, range.lowerBound), range.upperBound)))
        }
        return values
    }
}

extension Motion.Shape {
    /// From -1 to 1. `turns` is how often it has gone round.
    func value(at turns: Double) -> Double {
        let phase = turns - turns.rounded(.down)
        switch self {
        case .sine: return sin(2 * .pi * phase)
        case .triangle: return phase < 0.25 ? 4 * phase : phase < 0.75 ? 2 - 4 * phase : 4 * phase - 4
        case .square: return phase < 0.5 ? 1 : -1
        case .up: return 2 * phase - 1
        case .down: return 1 - 2 * phase
        }
    }
}

extension Motion: ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral, ExpressibleByArrayLiteral {
    public init(arrayLiteral points: (Double, Double)...) { self.init(points) }
    public init(floatLiteral value: Double) { self.init(value) }
    public init(integerLiteral value: Int) { self.init(Double(value)) }
}
