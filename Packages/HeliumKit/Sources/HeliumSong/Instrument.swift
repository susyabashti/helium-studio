/// Everything the sound engine can play.
public enum Instrument: String, CaseIterable, Codable, Sendable {
    case discoKit = "disco kit"
    case eightOhEightKit = "808 kit"
    case tambourine
    case shaker
    case analogBass = "analog bass"
    case subBass = "sub bass"
    case acidBass = "acid bass"
    case polySynth = "poly synth"
    case warmPad = "warm pad"
    case strings
    case brass
    case superSaw = "super saw"
    case organ
    case housePiano = "house piano"
    case electricPiano = "electric piano"
    case glassPluck = "glass pluck"
    case marimba
    case bell
    case softLead = "soft lead"
    case brightLead = "bright lead"
    /// A recording of somebody who sings. The track says which one.
    case vocals
    /// A sound file that somebody added. The track says which one, and what it plays of it.
    case audio

    public var name: String { rawValue }

    /// Plays notes, and not something that was recorded.
    public var playsNotes: Bool { self != .vocals && self != .audio }
    /// Everything that plays notes.
    public static let played = allCases.filter(\.playsNotes)

    /// What it is good for, for an agent that has to choose one.
    public var about: String {
        switch self {
        case .discoKit: "tight house and disco drums"
        case .eightOhEightKit: "long, deep kick and thin hats, for hip-hop and trap"
        case .tambourine: "jingles, one sound"
        case .shaker: "soft shaker, one sound"
        case .analogBass: "punchy, E1 to E3"
        case .subBass: "round and deep, C1 to C3"
        case .acidBass: "squelchy, C1 to C3"
        case .polySynth: "warm disco chords"
        case .warmPad: "slow and soft, for long chords"
        case .strings: "string section, for long chords and lines"
        case .brass: "bright stabs"
        case .superSaw: "wide and bright, for big chords"
        case .organ: "drawbar organ; add rotary for a Leslie"
        case .housePiano: "bright piano for off-beat stabs"
        case .electricPiano: "mellow, Rhodes-like"
        case .glassPluck: "short and sparkling, for arpeggios"
        case .marimba: "short and woody"
        case .bell: "long, clear ring"
        case .softLead: "one voice that glides, like singing"
        case .brightLead: "one voice that glides, with an edge"
        case .vocals: "a recorded voice"
        case .audio: "a sound file"
        }
    }

    public var isKit: Bool { self == .discoKit || self == .eightOhEightKit }

    /// Has a single sound, so pitch means nothing to it.
    public var isPercussion: Bool { self == .tambourine || self == .shaker }

    /// Plays notes that are higher and lower.
    public var hasPitch: Bool { !isKit && !isPercussion && playsNotes }

    /// Plays one note at a time.
    public var isSolo: Bool { self == .softLead || self == .brightLead }

    /// The rings it likes best.
    public var lanes: [Lane] {
        switch self {
        case .discoKit, .eightOhEightKit: [.drums]
        case .tambourine, .shaker: [.tambourine]
        case .analogBass, .subBass, .acidBass: [.bass]
        case .polySynth, .warmPad, .strings, .brass, .superSaw, .organ: [.chords, .piano, .arpeggiator]
        case .housePiano, .electricPiano: [.piano, .chords, .arpeggiator]
        case .glassPluck, .marimba, .bell: [.arpeggiator, .piano, .chords]
        case .softLead, .brightLead: [.lead, .arpeggiator]
        case .vocals: [.vocals, .lead, .arpeggiator, .piano]
        case .audio: [.vocals, .arpeggiator, .piano, .chords]
        }
    }

    /// The effects that belong to its sound. All but the drums breathe with the kick.
    var effects: [Effect: Double] {
        switch self {
        case .discoKit, .eightOhEightKit: [.reverb: 0.05]
        case .tambourine, .shaker: [.reverb: 0.12]
        case .analogBass, .subBass, .acidBass: [.pump: 0.6]
        case .polySynth, .organ: [.pump: 0.6, .reverb: 0.22]
        case .warmPad, .strings: [.pump: 0.6, .reverb: 0.4]
        case .brass, .superSaw: [.pump: 0.6, .reverb: 0.26]
        case .housePiano, .electricPiano: [.pump: 0.6, .reverb: 0.16]
        case .glassPluck: [.pump: 0.6, .reverb: 0.28, .echo: 0.34]
        case .marimba, .bell: [.pump: 0.6, .reverb: 0.3, .echo: 0.15]
        case .softLead, .brightLead: [.pump: 0.6, .reverb: 0.34, .echo: 0.22]
        case .vocals: [.pump: 0.25, .reverb: 0.24, .echo: 0.1]
        case .audio: [:]                                                      // somebody has mixed it already
        }
    }
}

extension Song {
    /// A ring for one more track: one that its instrument likes, or a relative of those, or else any that is free. Nil if
    /// all of them are taken.
    public func freeLane(for instrument: Instrument) -> Lane? {
        // The rings for a lead draw a single line, so they are kept for the voices that sing one.
        let liked = instrument.lanes, rest = Lane.allCases.filter { $0.family != .lead } + Lane.lead.relatives
        return (liked + liked.flatMap(\.relatives) + rest).first { tracks[$0] == nil }
    }
}

/// What a track's sound can be sent through. Each has one amount, from 0 to 1.
public enum Effect: String, CaseIterable, Codable, CodingKeyRepresentable, Sendable {
    case reverb, echo, chorus, phaser, rotary, tremolo, drive, lowpass, highpass, pump

    public var about: String {
        switch self {
        case .reverb: "a room around it"
        case .echo: "repeats every three quarters of a beat"
        case .chorus: "wide and doubled"
        case .phaser: "a slow sweep"
        case .rotary: "a Leslie, the turning speaker of an organ"
        case .tremolo: "volume that wavers"
        case .drive: "warmth, then distortion"
        case .lowpass: "darker, 1 leaves only the lowest notes"
        case .highpass: "thinner, 1 leaves only the highest"
        case .pump: "ducks under every kick"
        }
    }
}
