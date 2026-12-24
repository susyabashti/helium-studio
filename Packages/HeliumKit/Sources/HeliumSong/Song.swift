/// What is heard: the tracks, the speed and the chords.
///
/// Nobody edits a song in place. It is the result of applying a session's steps one after another.
public struct Song: Hashable, Sendable {
    /// The loop is four bars of four beats.
    public static let beats = 16.0
    public static let beatsPerBar = 4.0
    public static let defaultTempo = 122.0
    public static let tempos = 40.0...240.0

    /// Beats per minute.
    public var tempo = defaultTempo
    public var chords: [Chord] = []
    public var tracks: [Lane: Track] = [:]

    public init() {}

    /// Changes to a track that isn't there do nothing, so any step can be left out.
    public mutating func apply(_ change: Change) {
        switch change {
        case .add(let lane, let track): tracks[lane] = track
        case .remove(let lane): tracks[lane] = nil
        case .instrument(let lane, let instrument): tracks[lane]?.instrument = instrument
        case .timbre(let lane, let timbre): tracks[lane]?.timbre = timbre
        case .write(let lane, let notes, let from, let to):
            tracks[lane]?.notes.removeAll { $0.beat >= from && $0.beat < to }
            tracks[lane]?.notes += notes
        case .effect(let lane, let effect, let amount): tracks[lane]?.effects[effect] = amount
        case .level(let lane, let level): tracks[lane]?.mix.level = level
        case .pan(let lane, let pan): tracks[lane]?.mix.pan = pan
        case .mute(let lane, let isMuted): tracks[lane]?.mix.isMuted = isMuted
        case .tempo(let tempo): self.tempo = tempo
        case .chords(let chords): self.chords = chords
        case .vocal(let lane, let vocal): if tracks[lane]?.vocal != nil { tracks[lane]?.vocal = vocal }
        case .plugIns(let lane, let plugIns): tracks[lane]?.plugIns = plugIns
        }
    }
}

/// The smallest things that can happen to a song.
public enum Change: Hashable, Codable, Sendable {
    case add(Lane, Track)
    case remove(Lane)
    case instrument(Lane, Instrument)
    case timbre(Lane, Timbre)
    /// Puts notes in the place of those that start between two beats. An empty range only adds.
    case write(Lane, [Note], from: Double, to: Double)
    case effect(Lane, Effect, Double)
    case level(Lane, Double)
    case pan(Lane, Double)
    case mute(Lane, Bool)
    case tempo(Double)
    case chords([Chord])
    /// Another recording, or another voice for the one there is.
    case vocal(Lane, Vocal)
    case plugIns(Lane, [PlugIn])

    /// The track it is about. The chords and the tempo belong to the whole song.
    public var lane: Lane? {
        switch self {
        case .add(let lane, _), .remove(let lane), .instrument(let lane, _), .timbre(let lane, _), .write(let lane, _, _, _),
             .effect(let lane, _, _), .level(let lane, _), .pan(let lane, _), .mute(let lane, _), .vocal(let lane, _), .plugIns(let lane, _): lane
        case .tempo, .chords: nil
        }
    }

    /// The other change makes no difference once this one is made after it.
    public func isLike(_ other: Change) -> Bool {
        switch (self, other) {
        case (.level(let a, _), .level(let b, _)), (.pan(let a, _), .pan(let b, _)), (.mute(let a, _), .mute(let b, _)),
             (.instrument(let a, _), .instrument(let b, _)), (.timbre(let a, _), .timbre(let b, _)),
             (.vocal(let a, _), .vocal(let b, _)), (.plugIns(let a, _), .plugIns(let b, _)): a == b
        case (.effect(let a, let x, _), .effect(let b, let y, _)): a == b && x == y
        case (.write(let a, _, let from, let to), .write(let b, _, let first, let end)): a == b && first <= from && to <= end
        case (.tempo, .tempo), (.chords, .chords): true
        default: false
        }
    }

    // What the parts are called in a song file.
    private enum AddCodingKeys: String, CodingKey { case _0 = "lane", _1 = "track" }
    private enum RemoveCodingKeys: String, CodingKey { case _0 = "lane" }
    private enum InstrumentCodingKeys: String, CodingKey { case _0 = "lane", _1 = "to" }
    private enum TimbreCodingKeys: String, CodingKey { case _0 = "lane", _1 = "to" }
    private enum WriteCodingKeys: String, CodingKey { case _0 = "lane", _1 = "notes", from, to }
    private enum EffectCodingKeys: String, CodingKey { case _0 = "lane", _1 = "effect", _2 = "to" }
    private enum LevelCodingKeys: String, CodingKey { case _0 = "lane", _1 = "to" }
    private enum PanCodingKeys: String, CodingKey { case _0 = "lane", _1 = "to" }
    private enum MuteCodingKeys: String, CodingKey { case _0 = "lane", _1 = "to" }
    private enum TempoCodingKeys: String, CodingKey { case _0 = "to" }
    private enum ChordsCodingKeys: String, CodingKey { case _0 = "to" }
    private enum VocalCodingKeys: String, CodingKey { case _0 = "lane", _1 = "to" }
    private enum PlugInsCodingKeys: String, CodingKey { case _0 = "lane", _1 = "to" }
}
