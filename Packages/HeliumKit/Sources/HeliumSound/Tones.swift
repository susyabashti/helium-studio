import Foundation
import HeliumDSP
import HeliumSong
import Synchronization

/// Everything that an instrument needs to play notes from recordings, or from sounds that were made before: one tone for every few keys.
final class Tones: @unchecked Sendable {
    /// What the engine plays. It holds on to it for as long as a note rings, even after nobody else needs it any more.
    let bank: OpaquePointer
    private let memory: Memory

    /// The samples have to stay where they are until the last note has died away, and that may be long after the song has let go of its track.
    private final class Memory: Sendable {
        nonisolated(unsafe) let list: UnsafeMutableBufferPointer<HeliumTone>
        private nonisolated(unsafe) let sides: [UnsafeMutableBufferPointer<Float>]
        private let others: [Tone]

        init(_ tones: [HeliumTone], sides: [UnsafeMutableBufferPointer<Float>] = [], others: [Tone] = []) {
            list = .allocate(capacity: tones.count)
            _ = list.initialize(from: tones)
            (self.sides, self.others) = (sides, others)
        }

        deinit {
            list.deallocate()
            for side in sides { side.deallocate() }
        }
    }

    /// Where each tone is in the file with all of them, in frames, and what the engine has to know about it.
    struct Entry: Decodable {
        var pitch: Float
        var top, start, frames, loopStart, loopEnd: Int32
    }

    private init(_ memory: Memory) {
        self.memory = memory
        bank = helium_bank_create(memory.list.baseAddress, Int32(memory.list.count), Unmanaged.passRetained(memory).toOpaque()) { Unmanaged<Memory>.fromOpaque($0!).release() }
    }

    deinit { helium_bank_destroy(bank) }

    /// `sides` is left and right, or only one for both.
    private convenience init(_ entries: [Entry], _ sides: [[Float]]) {
        let kept = sides.map { side in
            let copy = UnsafeMutableBufferPointer<Float>.allocate(capacity: side.count)
            _ = copy.initialize(from: side)
            for tone in entries where tone.loopEnd > 0 { Self.close(tone, in: copy) }
            return copy
        }
        self.init(Memory(entries.map {
            HeliumTone(left: kept[0].baseAddress! + Int($0.start), right: kept[kept.count - 1].baseAddress! + Int($0.start), frames: $0.frames, pitch: $0.pitch, top: $0.top, loopStart: $0.loopStart, loopEnd: $0.loopEnd)
        }, sides: kept))
    }

    /// Tones that were made here, each with the highest note that it is good for, or the drum that it is.
    convenience init(_ tones: [(tone: Tone, top: Int)]) {
        self.init(Memory(tones.map { tone, top in
            HeliumTone(left: tone.left.baseAddress!, right: tone.right.baseAddress!, frames: Int32(tone.left.count), pitch: Float(tone.pitch), top: Int32(top), loopStart: Int32(tone.loop.lowerBound), loopEnd: Int32(tone.loop.upperBound))
        }, others: tones.map(\.tone)))
    }

    /// They are there for as long as this is.
    var list: UnsafeBufferPointer<HeliumTone> { UnsafeBufferPointer(memory.list) }

    /// Makes the end of a loop run into its start. In the recording it does, but packing changes both a little, and smears the
    /// start of the next tone over the end of this one. Either would tick each time the loop goes round.
    private static func close(_ tone: Entry, in samples: UnsafeMutableBufferPointer<Float>) {
        let start = Int(tone.start + tone.loopStart), end = Int(tone.start + tone.loopEnd), length = min(2048, Int(tone.loopStart))
        for step in 0..<length {
            let share = Float(step + 1) / Float(length)
            samples[end - length + step] += (samples[start - length + step] - samples[end - length + step]) * share
        }
    }

    /// The ones that people played. They are read when a song needs them for the first time, and then they stay until the app quits.
    private static let known = Mutex<[Instrument: Tones]>([:])

    /// The ones that are there already.
    static func ready(_ instrument: Instrument) -> Tones? { known.withLock { $0[instrument] } }

    /// Reads an instrument if it has to, which takes a moment. Nil if Helium makes the instrument itself.
    static func read(_ instrument: Instrument) -> Tones? {
        guard instrument.isRecorded else { return nil }
        if let tones = ready(instrument) { return tones }
        // The engine reads what the table says without looking, so all of it has to be there.
        guard let entries = entries[instrument.name], let sides = try? unpack(instrument.name), !sides.isEmpty,
              entries.allSatisfy({ entry in sides.allSatisfy { Int(entry.start) + Int(entry.frames) <= $0.count } }) else {
            assertionFailure("The recordings of \(instrument.name) are missing.")
            return nil
        }
        // Somebody else may have been quicker, and there must only ever be one of each.
        return known.withLock { known in
            if let other = known[instrument] { return other }
            let tones = Tones(entries, sides)
            known[instrument] = tones
            return tones
        }
    }

    private static let entries: [String: [Entry]] = (try? JSONDecoder().decode([String: [Entry]].self, from: Data(contentsOf: folder.appending(path: "tones.json")))) ?? [:]
}
