import HeliumDSP
import HeliumSong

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

    func setArrangement(_ arrangement: Arrangement) {
        let notes = arrangement.parts.flatMap(\.track.notes).map {
            HeliumNote(beat: $0.beat, length: $0.length, pitch: Float($0.pitch), velocity: Float($0.velocity), drum: Int32($0.drum?.rawValue ?? 0))
        }
        notes.withUnsafeBufferPointer { buffer in
            var first = 0
            let parts = arrangement.parts.map { part in
                defer { first += part.track.notes.count }
                return HeliumPart(
                    lane: Int32(part.lane.rawValue), voice: Int32(part.track.voice.rawValue), from: part.from, to: part.to,
                    notes: buffer.baseAddress.map { $0 + first }, noteCount: Int32(part.track.notes.count)
                )
            }
            helium_engine_set_parts(engine, parts, Int32(parts.count))
        }
    }

    func play() { helium_engine_play(engine) }
    func pause() { helium_engine_pause(engine) }
    func seek(to beat: Double) { helium_engine_seek(engine, beat) }
    func setTempo(_ beatsPerMinute: Double) { helium_engine_set_tempo(engine, beatsPerMinute) }
    func setLevel(_ level: Double, of lane: Lane) { helium_engine_set_level(engine, Int32(lane.rawValue), Float(level)) }
    func setVolume(_ volume: Double) { helium_engine_set_volume(engine, Float(volume)) }

    // MARK: Any thread

    var clock: HeliumClock { helium_engine_clock(engine) }
    var isSilent: Bool { helium_engine_is_silent(engine) }

    // MARK: Audio thread

    func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int, hostTime: UInt64) {
        helium_engine_render(engine, left, right, Int32(frames), hostTime)
    }
}
