// A session is a list of steps. Each step is something a person said and the change that was made.
// The song is never edited in place: it is the result of folding the steps, so undo is "leave one out".

/// The tracks, outermost ring first.
public enum Lane: Int, CaseIterable, Codable, Sendable {
    case drums, bass, chords, piano, tambourine, arpeggiator, lead

    public var name: String {
        switch self {
        case .drums: "Drums"
        case .bass: "Bass"
        case .chords: "Chords"
        case .piano: "Piano"
        case .tambourine: "Tambourine"
        case .arpeggiator: "Arpeggiator"
        case .lead: "Lead"
        }
    }
}

/// The instruments the sound engine can play.
public enum Voice: Int, Codable, Sendable {
    case kit, synth, organ, bass, piano, tambourine, arpeggiator, lead
}

public enum Drum: Int, Codable, Sendable {
    case kick = 1, clap, hat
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
}

public struct Track: Hashable, Codable, Sendable {
    public var instrument: String
    public var voice: Voice
    public var notes: [Note]

    public init(instrument: String, voice: Voice, notes: [Note]) {
        self.instrument = instrument
        self.voice = voice
        self.notes = notes
    }
}

public struct Step: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    /// The words that asked for it.
    public var said: String
    /// What changed, in a few words.
    public var did: String
    public var tracks: [Lane: Track]
    public var removed: Set<Lane>

    public init(id: String, said: String, did: String, tracks: [Lane: Track] = [:], removed: Set<Lane> = []) {
        self.id = id
        self.said = said
        self.did = did
        self.tracks = tracks
        self.removed = removed
    }
}

public enum Song {
    /// The loop is four bars of four beats.
    public static let beats = 16.0
    public static let beatsPerBar = 4.0
    public static let tempo = 122.0

    /// The tracks that result from a list of steps.
    public static func fold(_ steps: some Sequence<Step>) -> [Lane: Track] {
        steps.reduce(into: [:]) { song, step in
            for lane in step.removed { song[lane] = nil }
            song.merge(step.tracks) { $1 }
        }
    }
}
