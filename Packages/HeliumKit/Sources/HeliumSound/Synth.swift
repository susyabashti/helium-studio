import Foundation
import HeliumDSP
import HeliumSong

/// What a track goes through on the audio thread, as the engine knows it.
final class Insert: @unchecked Sendable {
    let pointer: OpaquePointer
    /// How many frames its sound comes out later than it went in.
    let delay: Int

    init(_ pointer: OpaquePointer, delay: Int) { (self.pointer, self.delay) = (pointer, delay) }
    deinit { helium_insert_destroy(pointer) }
}

extension Arrangement {
    /// A stretch of a part in which its sound stays the same.
    struct Piece {
        var from, to: Double
        /// What its voice sounds like, if somebody sings.
        var recipe: Recipe?
        /// What it needs of a sound file, if it plays one, and how that runs along.
        var cut: Cut?
        var reel: Reel?
        /// How many beats the sound takes.
        var length = Song.beats
    }

    /// The pieces of a part. A voice is sung anew where the speed changes, or what it sings along to, and a file is only
    /// stretched anew.
    func pieces(of part: Part) -> [Piece] {
        let track = part.track
        func pace(at beat: Double) -> Double { paces.last { $0.from <= beat }?.tempo ?? Song.defaultTempo }
        func split(at beats: [Double]) -> [(from: Double, to: Double)] {
            let changes = Set(beats).filter { $0 > part.from && $0 < part.to }.sorted()
            return Array(zip([part.from] + changes, changes + [part.to]))
        }
        if let vocal = track.vocal {
            // Its first beat comes round again on each of these. In a longer loop, the chords can be others each time.
            let first = part.reel.map { $0.start - $0.passed } ?? 0, begin = max(part.from, 0), turned = vocal.voice.followsSong && moods.contains { $0.origin != first || $0.length != Song.beats }
            let rounds = turned ? stride(from: first + ((begin - first) / Song.beats).rounded(.down) * Song.beats, to: min(part.to, begin + 512), by: Song.beats) : stride(from: 0, to: 0, by: 1)
            return split(at: paces.map(\.from) + moods.map(\.from) + Array(rounds)).map { from, to in
                Piece(from: from, to: to, recipe: Recipe(vocal, tempo: pace(at: from), harmony: harmony(at: from, first: first)), reel: part.reel)
            }
        }
        if let clip = track.clip, let reel = part.reel {
            return split(at: paces.map(\.from) + [reel.start]).map { from, to in
                guard to > reel.start else { return Piece(from: from, to: to) }
                // One that starts again the moment it ends is made to fit exactly.
                let tempo = pace(at: from), length = clip.length(at: tempo), isLoop = abs(reel.period - length) < 0.1
                return Piece(from: from, to: to, cut: Cut(clip, tempo: tempo, beats: isLoop ? reel.period : nil), reel: reel, length: isLoop ? reel.period : length)
            }
        }
        return [Piece(from: part.from, to: part.to)]
    }
}

/// Owns the C++ engine. The main thread controls it, the audio thread renders it, and any thread may read its clock.
/// The engine itself keeps those apart, which is what makes sharing it safe.
final class Synth: @unchecked Sendable {
    private let engine: OpaquePointer
    let sampleRate: Double

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        engine = helium_engine_create(sampleRate)
    }

    deinit {
        helium_engine_destroy(engine)
    }

    // MARK: Control thread

    /// `sound` answers with a recorded voice, or nil as long as it isn't ready, and `file` does the same for sound files.
    /// `insert` finds the plug-ins of a track, and `tones` what it plays if that was recorded, or made before.
    func setArrangement(_ arrangement: Arrangement, sound: (Recipe) -> Sound? = { _ in nil }, file: (Cut) -> Sound? = { _ in nil }, insert: (Track) -> Insert? = { _ in nil }, tones: (Track) -> Tones? = { Tones.read($0.instrument) }) {
        let paces = arrangement.paces.map { HeliumPace(from: $0.from, beatsPerSecond: $0.tempo / 60) }
        var notes: [HeliumNote] = [], parts: [(part: HeliumPart, first: Int)] = [], held: [AnyObject] = []
        // A section that comes back has the same notes again, and they are only handed over once.
        var known: [Lane: [(notes: [Note], first: Int)]] = [:]
        for part in arrangement.parts {
            let insert = insert(part.track), first = known[part.lane]?.first { $0.notes == part.track.notes }?.first ?? notes.count
            if first == notes.count {
                known[part.lane, default: []].append((part.track.notes, first))
                notes += part.track.notes.map {
                    HeliumNote(beat: $0.beat, length: $0.length, pitch: Float($0.pitch), velocity: Float($0.velocity), drum: Int32($0.drum?.rawValue ?? 0))
                }
            }
            let tones = part.track.instrument.hasTones ? tones(part.track) : nil
            for piece in arrangement.pieces(of: part) {
                var next = HeliumPart(part)
                if let tones {
                    next.bank = tones.bank
                    held.append(tones)
                }
                (next.from, next.to, next.origin, next.period) = (piece.from, piece.to, part.origin, part.period)
                if let sound = piece.recipe.flatMap(sound) ?? piece.cut.flatMap(file) {
                    (next.sound, next.soundBeats, next.soundPeriod) = (sound.pointer, piece.length, Song.beats)
                    if let reel = piece.reel { (next.soundStart, next.soundPassed, next.soundPeriod) = (reel.start, reel.passed, reel.period.isFinite ? reel.period : 0) }
                    held.append(sound)
                }
                if let insert {
                    (next.insert, next.ahead) = (insert.pointer, Int32(insert.delay))
                    held.append(insert)
                }
                parts.append((next, first))
            }
        }
        notes.withUnsafeBufferPointer { buffer in
            let parts = parts.map { part, first in
                var part = part
                part.notes = buffer.baseAddress.map { $0 + first }
                return part
            }
            withExtendedLifetime(held) { helium_engine_set_song(engine, parts, Int32(parts.count), paces, Int32(paces.count)) }
        }
    }

    func play() { helium_engine_play(engine) }
    func pause() { helium_engine_pause(engine) }
    func seek(to beat: Double) { helium_engine_seek(engine, beat) }
    func setLevel(_ level: Double, of lane: Lane) { helium_engine_set_level(engine, Int32(lane.rawValue), Float(level)) }
    func setVolume(_ volume: Double) { helium_engine_set_volume(engine, Float(volume)) }

    func setAway(_ way: Double) { helium_engine_set_away(engine, Float(way)) }
    /// Leaves out the limiter, for listening only. Then the sound of a song is the sum of the sounds of its tracks. Set it before the first note.
    func setBare() { helium_engine_set_bare(engine) }
    /// Turns the mix down before the limiter, by so many decibels.
    func setTrim(_ decibels: Double) { helium_engine_set_trim(engine, Float(pow(10, decibels / 20))) }

    // MARK: Any thread

    var clock: HeliumClock { helium_engine_clock(engine) }
    var isSilent: Bool { helium_engine_is_silent(engine) }

    // MARK: Audio thread

    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int, hostTime: UInt64) {
        helium_engine_render(engine, left, right, Int32(frames), hostTime)
    }
}
