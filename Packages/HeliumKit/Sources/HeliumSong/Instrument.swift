/// Everything the sound engine can play.
public enum Instrument: String, CaseIterable, Codable, Sendable {
    case discoKit = "disco kit"
    case eightOhEightKit = "808 kit"
    case acousticKit = "acoustic kit"
    case tambourine
    case shaker
    case analogBass = "analog bass"
    case subBass = "sub bass"
    case acidBass = "acid bass"
    case bassGuitar = "bass guitar"
    case polySynth = "poly synth"
    case warmPad = "warm pad"
    case strings
    case stringOrchestra = "string orchestra"
    case choir
    case brass
    case superSaw = "super saw"
    case organ
    case piano
    case housePiano = "house piano"
    case electricPiano = "electric piano"
    case acousticGuitar = "acoustic guitar"
    case electricGuitar = "electric guitar"
    case rockGuitar = "rock guitar"
    case glassPluck = "glass pluck"
    case marimba
    case bell
    case violin, trumpet, saxophone, flute
    case softLead = "soft lead"
    case brightLead = "bright lead"
    /// A recording of somebody who sings. The track says which one.
    case vocals
    /// A sound file that somebody added. The track says which one, and what it plays of it.
    case audio
    /// A sound that somebody made. The track says which one. A kit has several.
    case own = "own sound"
    case ownKit = "own kit"

    public var name: String { rawValue }

    /// Plays notes, and not something that was recorded.
    public var playsNotes: Bool { self != .vocals && self != .audio }
    /// Everything that plays notes.
    public static let played = allCases.filter { $0.playsNotes && !$0.isOwn }
    /// Helium didn't bring it. See `OwnSound`.
    public var isOwn: Bool { self == .own || self == .ownKit }

    /// What it is good for, for an agent that has to choose one. With the words that people use who don't know its name.
    public var about: String {
        switch self {
        case .discoKit: "tight house and disco drums, the usual beat to dance to"
        case .eightOhEightKit: "long, deep kick and thin hats, for hip-hop, trap and anything slow and heavy"
        case .acousticKit: "a real drum kit, played by hand, for rock, pop, jazz and folk; real drums, a live band"
        case .tambourine: "jingles, one sound"
        case .shaker: "soft shaker, one sound"
        case .analogBass: "punchy and bouncy, the usual bass, E1 to E3"
        case .subBass: "round and deep, a rumble in the chest, C1 to C3"
        case .acidBass: "squelchy and rubbery, C1 to C3"
        case .bassGuitar: "a real electric bass played with the fingers, the bass of a rock or funk band, E1 to G3"
        case .polySynth: "warm chords, from disco to the eighties"
        case .warmPad: "slow and soft like a cloud, for long chords"
        case .strings: "violins from a synthesizer, soft and wide, for long chords and lines"
        case .stringOrchestra: "a real string orchestra, violins to double basses, E1 to C7, for film music, long chords and lines"
        case .choir: "people singing “aah”, angels or a church, E2 to C6, for long chords"
        case .brass: "trumpets and horns, for bright stabs"
        case .superSaw: "huge, wide and bright, for big chords at a festival"
        case .organ: "drawbar organ, from church to soul; add rotary for a Leslie"
        case .piano: "a real grand piano, the one to take when somebody just says piano"
        case .housePiano: "bright, hard piano for happy off-beat stabs"
        case .electricPiano: "mellow, Rhodes-like, the piano for a café or late at night"
        case .acousticGuitar: "a real steel-string guitar, E2 to E6, by the campfire, picked or strummed; start the strings of a strum 0.02 to 0.04 beats apart"
        case .electricGuitar: "a real electric guitar with a clean sound, E2 to E6, for pop, soul and indie"
        case .rockGuitar: "a real electric guitar with distortion, heavy and rough, E2 to E6; roots and fifths sound best, full chords get muddy"
        case .glassPluck: "short and sparkling, twinkles and water drops, for arpeggios"
        case .marimba: "short and woody, playful and tropical"
        case .bell: "long, clear ring, a music box when it plays high"
        case .violin: "one real violin, sad and close, or a fiddle, G3 to A7"
        case .trumpet: "one real trumpet, from jazz to fanfares, E3 to D6"
        case .saxophone: "one real alto saxophone, smooth and late at night, C#3 to G#5"
        case .flute: "one real flute, light and airy, B3 to C7"
        case .softLead: "one voice that glides, like singing, whistling or a flute"
        case .brightLead: "one voice that glides, with an edge, like a laser or an old video game"
        case .vocals: "a recorded voice"
        case .audio: "a sound file"
        case .own, .ownKit: "a sound that was made here"
        }
    }

    public var isKit: Bool { self == .discoKit || self == .eightOhEightKit || self == .acousticKit || self == .ownKit }

    /// Has a single sound, so pitch means nothing to it.
    public var isPercussion: Bool { self == .tambourine || self == .shaker }

    /// Real people played it, note by note, and Helium puts the notes together. It makes all of the others itself.
    public var isRecorded: Bool {
        switch self {
        case .acousticKit, .bassGuitar, .piano, .acousticGuitar, .electricGuitar, .rockGuitar, .stringOrchestra, .choir, .violin, .trumpet, .saxophone, .flute: true
        default: false
        }
    }

    /// It plays notes that are there before the song begins, recorded or made, and doesn't make them as it goes.
    public var hasTones: Bool { isRecorded || isOwn }

    /// Plays notes that are higher and lower.
    public var hasPitch: Bool { !isKit && !isPercussion && playsNotes }

    /// Plays one note at a time.
    public var isSolo: Bool { self == .softLead || self == .brightLead }

    /// The rings it likes best.
    public var lanes: [Lane] {
        switch self {
        case .discoKit, .eightOhEightKit, .acousticKit, .ownKit: [.drums]
        case .tambourine, .shaker: [.tambourine]
        case .analogBass, .subBass, .acidBass, .bassGuitar: [.bass]
        case .polySynth, .warmPad, .strings, .stringOrchestra, .choir, .brass, .superSaw, .organ: [.chords, .piano, .arpeggiator]
        case .piano, .housePiano, .electricPiano, .acousticGuitar, .electricGuitar, .rockGuitar: [.piano, .chords, .arpeggiator]
        case .glassPluck, .marimba, .bell: [.arpeggiator, .piano, .chords]
        case .violin, .trumpet, .saxophone, .flute, .softLead, .brightLead: [.lead, .arpeggiator]
        case .vocals: [.vocals, .lead, .arpeggiator, .piano]
        case .audio: [.vocals, .arpeggiator, .piano, .chords]
        case .own: [.lead, .chords, .piano, .arpeggiator]
        }
    }

    /// The effects that belong to its sound. All but the drums breathe with the kick.
    var effects: [Effect: Double] {
        switch self {
        case .discoKit, .eightOhEightKit: [.reverb: 0.05]
        case .acousticKit: [.reverb: 0.1]
        case .tambourine, .shaker: [.reverb: 0.12]
        case .analogBass, .subBass, .acidBass: [.pump: 0.6]
        case .bassGuitar: [.pump: 0.3]
        case .polySynth, .organ: [.pump: 0.6, .reverb: 0.22]
        case .warmPad, .strings: [.pump: 0.6, .reverb: 0.4]
        // Whoever plays these is in a room with the others, and doesn't duck under the kick like a synthesizer.
        case .stringOrchestra, .choir: [.pump: 0.2, .reverb: 0.42]
        case .piano, .acousticGuitar, .electricGuitar, .rockGuitar: [.pump: 0.2, .reverb: 0.2]
        case .violin, .trumpet, .saxophone, .flute: [.pump: 0.2, .reverb: 0.36, .echo: 0.06]
        case .brass, .superSaw: [.pump: 0.6, .reverb: 0.26]
        case .housePiano, .electricPiano: [.pump: 0.6, .reverb: 0.16]
        case .glassPluck: [.pump: 0.6, .reverb: 0.28, .echo: 0.34]
        case .marimba, .bell: [.pump: 0.6, .reverb: 0.3, .echo: 0.15]
        case .softLead, .brightLead: [.pump: 0.6, .reverb: 0.34, .echo: 0.22]
        case .vocals: [.pump: 0.25, .reverb: 0.24, .echo: 0.1]
        case .audio, .ownKit: [:]                                             // somebody has mixed it already
        case .own: [.pump: 0.15]                                              // and this one comes with its own room
        }
    }
}

extension Song {
    /// A ring for one more track: one that its instrument likes, or a relative of those, or else any that is free. Nil if
    /// all of them are taken.
    public func freeLane(for instrument: Instrument) -> Lane? { freeLane(instrument.lanes) }

    /// The same for a sound that somebody made. Where it belongs depends on how low it is.
    public func freeLane(for sound: OwnSound) -> Lane? {
        guard sound.kind != .kit else { return freeLane(for: .ownKit) }
        return freeLane(sound.home < 45 ? [.bass, .chords] : sound.kind == .hit ? [.tambourine, .arpeggiator] : [.chords, .piano, .arpeggiator])
    }

    private func freeLane(_ liked: [Lane]) -> Lane? {
        // The rings for a lead draw a single line, so they are kept for the voices that sing one.
        let rest = Lane.allCases.filter { $0.family != .lead } + Lane.lead.relatives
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
