/// The rings of the stage, outermost first. Each one holds a single track.
public enum Lane: Int, CaseIterable, Codable, Sendable {
    case drums, bass, chords, piano, tambourine, arpeggiator, lead
}

/// The sounds of a drum kit.
public enum Drum: Int, CaseIterable, Codable, Sendable {
    case kick = 1, clap, openHat, snare, hat, rim, tom, cowbell, crash

    public var name: String { self == .openHat ? "open hat" : "\(self)" }

    /// The same sound in the General MIDI drum map.
    public var pitch: Int {
        switch self {
        case .kick: 36
        case .rim: 37
        case .snare: 38
        case .clap: 39
        case .hat: 42
        case .tom: 45
        case .openHat: 46
        case .crash: 49
        case .cowbell: 56
        }
    }

    /// Where to draw it, in rows from the middle of its track.
    public var row: Double {
        switch self {
        case .kick: 0
        case .clap, .snare, .crash: 1
        case .rim, .cowbell: 0.5
        case .tom: -0.5
        case .hat, .openHat: -1
        }
    }

    /// How long to draw it, in beats. It always rings for as long as it does.
    public var length: Double {
        switch self {
        case .kick: 0.34
        case .crash: 0.5
        case .tom: 0.24
        case .clap, .snare: 0.16
        case .openHat, .hat, .rim, .cowbell: 0.12
        }
    }
}

public struct Note: Hashable, Codable, Sendable {
    /// Beats from the start of the loop.
    public var beat: Double
    public var length: Double
    /// MIDI note number.
    public var pitch: Int
    public var velocity: Double
    public var drum: Drum?
    /// Where to draw it, in rows from the middle of its track. Notes without one are drawn by pitch.
    public var row: Double?

    public init(beat: Double, length: Double, pitch: Int, velocity: Double = 1, drum: Drum? = nil, row: Double? = nil) {
        self.beat = beat
        self.length = length
        self.pitch = pitch
        self.velocity = velocity
        self.drum = drum
        self.row = row
    }

    public init(_ drum: Drum, beat: Double, length: Double, velocity: Double = 1) {
        self.init(beat: beat, length: length, pitch: drum.pitch, velocity: velocity, drum: drum, row: drum.row)
    }
}

/// One instrument and what it plays.
public struct Track: Hashable, Codable, Sendable {
    public var name: String
    public var instrument: Instrument
    public var notes: [Note]
    public var timbre = Timbre()
    public var mix = Mix()
    /// Only what somebody asked for. An instrument has some of its own; see `amount(of:)`.
    public var effects: [Effect: Double] = [:]

    public init(name: String, instrument: Instrument, notes: [Note] = []) {
        self.name = name
        self.instrument = instrument
        self.notes = notes
    }

    /// How much of an effect is heard, from 0 to 1.
    public func amount(of effect: Effect) -> Double {
        effects[effect] ?? instrument.effects[effect] ?? 0
    }
}

/// How an instrument's sound is bent away from the way it was made.
public struct Timbre: Hashable, Codable, Sendable {
    /// From -1, dark, to 1, bright.
    public var brightness = 0.0
    /// How long a note takes to start and to die away, in seconds. The instrument decides when there is none.
    public var attack: Double?
    public var release: Double?

    public init(brightness: Double = 0, attack: Double? = nil, release: Double? = nil) {
        self.brightness = brightness
        self.attack = attack
        self.release = release
    }
}

public struct Mix: Hashable, Codable, Sendable {
    /// In decibels.
    public var level = 0.0
    /// From -1, left, to 1, right.
    public var pan = 0.0
    public var isMuted = false

    public init(level: Double = 0, pan: Double = 0, isMuted: Bool = false) {
        self.level = level
        self.pan = pan
        self.isMuted = isMuted
    }
}
