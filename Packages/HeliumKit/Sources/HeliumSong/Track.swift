import Foundation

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
    /// Audio Units that its sound goes through, one after the other.
    public var plugIns: [PlugIn] = []
    /// The recording it plays, if it is somebody's voice.
    public var vocal: Vocal?
    /// What it plays of a sound file, if it does.
    public var clip: Clip?
    /// What it sounds like, if it isn't one of Helium's instruments.
    public var sound: OwnSound?
    /// It is left out for now, but keeps what it has to play.
    public var isResting = false

    public init(name: String, instrument: Instrument, notes: [Note] = []) {
        self.name = name
        self.instrument = instrument
        self.notes = notes
    }

    public init(name: String, _ vocal: Vocal) {
        self.init(name: name, instrument: .vocals)
        self.vocal = vocal
    }

    public init(name: String, _ clip: Clip) {
        self.init(name: name, instrument: .audio)
        self.clip = clip
    }

    public init(name: String, _ sound: OwnSound, notes: [Note] = []) {
        self.init(name: name, instrument: sound.instrument, notes: notes)
        self.sound = sound
    }

    /// Another instrument, or a sound that somebody made, plays the same notes.
    mutating func take(_ instrument: Instrument, _ sound: OwnSound? = nil) { (self.instrument, self.sound) = (instrument, sound) }

    /// What people call the thing that plays it.
    public var instrumentName: String { sound?.name ?? instrument.name }

    private enum CodingKeys: CodingKey { case name, instrument, notes, timbre, mix, effects, plugIns, vocal, clip, sound, isResting }

    /// Songs from before there were plug-ins say nothing about them, and the same goes for what came later.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decode(String.self, forKey: .name)
        instrument = try values.decode(Instrument.self, forKey: .instrument)
        notes = try values.decode([Note].self, forKey: .notes)
        timbre = try values.decode(Timbre.self, forKey: .timbre)
        mix = try values.decode(Mix.self, forKey: .mix)
        effects = try values.decode([Effect: Double].self, forKey: .effects)
        plugIns = try values.decodeIfPresent([PlugIn].self, forKey: .plugIns) ?? []
        vocal = try values.decodeIfPresent(Vocal.self, forKey: .vocal)
        clip = try values.decodeIfPresent(Clip.self, forKey: .clip)
        sound = try values.decodeIfPresent(OwnSound.self, forKey: .sound)
        isResting = try values.decodeIfPresent(Bool.self, forKey: .isResting) ?? false
    }

    /// And songs without them still say nothing.
    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(name, forKey: .name)
        try values.encode(instrument, forKey: .instrument)
        try values.encode(notes, forKey: .notes)
        try values.encode(timbre, forKey: .timbre)
        try values.encode(mix, forKey: .mix)
        try values.encode(effects, forKey: .effects)
        if !plugIns.isEmpty { try values.encode(plugIns, forKey: .plugIns) }
        try values.encodeIfPresent(vocal, forKey: .vocal)
        try values.encodeIfPresent(clip, forKey: .clip)
        try values.encodeIfPresent(sound, forKey: .sound)
        if isResting { try values.encode(isResting, forKey: .isResting) }
    }

    /// It has something to play, even if it rests.
    public var hasContent: Bool { !notes.isEmpty || vocal != nil || clip != nil }
    /// It has something to play, and does.
    public var isPlaying: Bool { hasContent && !isResting }

    /// The same track with nothing to play.
    public var silent: Track {
        var track = self
        (track.notes, track.vocal, track.clip, track.isResting) = ([], nil, nil, false)
        return track
    }

    /// What there is to hear of it: nothing, while it rests.
    var heard: Track {
        guard isResting else { return self }
        var track = silent
        track.isResting = true
        return track
    }

    /// How much of an effect is heard, from 0 to 1.
    public func amount(of effect: Effect) -> Double {
        effects[effect] ?? instrument.effects[effect] ?? 0
    }
}

/// An effect that somebody else made: an Audio Unit that is installed on this Mac.
public struct PlugIn: Identifiable, Hashable, Codable, Sendable {
    /// Its type, its own code and the one of its maker. This is how macOS tells Audio Units apart.
    public struct Kind: Hashable, Codable, Sendable {
        public var type, code, maker: UInt32

        public init(type: UInt32, code: UInt32, maker: UInt32) { (self.type, self.code, self.maker) = (type, code, maker) }
    }

    /// One that is installed on this Mac.
    public struct Model: Hashable, Sendable {
        public var kind: Kind
        public var name, maker: String

        public init(kind: Kind, name: String, maker: String) { (self.kind, self.name, self.maker) = (kind, name, maker) }
    }

    /// Something that can be turned in it, and where it stands.
    public struct Knob: Hashable, Sendable {
        public var name, unit: String
        public var value: Double
        public var range: ClosedRange<Double>
        /// What its values are called, if they are a list to choose from. The first one is at the start of the range.
        public var choices: [String]

        public init(name: String, unit: String = "", value: Double, range: ClosedRange<Double>, choices: [String] = []) {
            (self.name, self.unit, self.value, self.range, self.choices) = (name, unit, value, range, choices)
        }
    }

    public var id: UUID
    public var kind: Kind
    public var name: String
    /// Everything that is set in it, as it wants to have it back.
    public var settings: Data?
    public var isOn = true

    public init(_ model: Model) { (id, kind, name) = (UUID(), model.kind, model.name) }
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
