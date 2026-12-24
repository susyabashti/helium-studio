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
    /// The pieces of a part, and what its voice sounds like in each. It is sung anew where the speed changes, or what it sings along to.
    func recipes(for part: Part) -> [(from: Double, to: Double, recipe: Recipe?)] {
        guard let vocal = part.track.vocal else { return [(part.from, part.to, nil)] }
        let changes = Set(paces.map(\.from) + moods.map(\.from)).filter { $0 > part.from && $0 < part.to }.sorted()
        return zip([part.from] + changes, changes + [part.to]).map { from, to in
            let pace = paces.last { $0.from <= from }?.tempo ?? Song.defaultTempo, harmony = moods.last { $0.from <= from }?.harmony ?? Harmony()
            return (from, to, Recipe(vocal, tempo: pace, harmony: harmony))
        }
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

    /// `sound` answers with a recorded voice, or nil as long as it isn't ready. `insert` finds the plug-ins of a track.
    func setArrangement(_ arrangement: Arrangement, sound: (Recipe) -> Sound? = { _ in nil }, insert: (Track) -> Insert? = { _ in nil }) {
        let paces = arrangement.paces.map { HeliumPace(from: $0.from, beatsPerSecond: $0.tempo / 60) }
        var notes: [HeliumNote] = [], parts: [(part: HeliumPart, first: Int)] = [], held: [AnyObject] = []
        for part in arrangement.parts {
            let first = notes.count, insert = insert(part.track)
            notes += part.track.notes.map {
                HeliumNote(beat: $0.beat, length: $0.length, pitch: Float($0.pitch), velocity: Float($0.velocity), drum: Int32($0.drum?.rawValue ?? 0))
            }
            for (from, to, recipe) in arrangement.recipes(for: part) {
                var next = HeliumPart(part)
                (next.from, next.to) = (from, to)
                if let recipe, let sound = sound(recipe) {
                    next.sound = sound.pointer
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

    // MARK: Any thread

    var clock: HeliumClock { helium_engine_clock(engine) }
    var isSilent: Bool { helium_engine_is_silent(engine) }

    // MARK: Audio thread

    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int, hostTime: UInt64) {
        helium_engine_render(engine, left, right, Int32(frames), hostTime)
    }
}
