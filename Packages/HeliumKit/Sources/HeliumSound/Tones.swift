import Foundation
import HeliumDSP
import HeliumSong
import Synchronization

/// An instrument that real people played, note by note.
///
/// It is read when a song needs it for the first time, and then it stays until the app quits: a note may still ring on the
/// audio thread long after the song has let go of its track.
final class Tones: @unchecked Sendable {
    let list: UnsafeMutableBufferPointer<HeliumTone>

    /// Where each tone is in the file with all of them, in frames, and what the engine has to know about it.
    struct Entry: Decodable {
        var pitch: Float
        var top, start, frames, loopStart, loopEnd: Int32
    }

    /// `sides` is left and right, or only one for both.
    private init(_ entries: [Entry], _ sides: [[Float]]) {
        let kept = sides.map { side in
            let copy = UnsafeMutableBufferPointer<Float>.allocate(capacity: side.count)
            _ = copy.initialize(from: side)
            for tone in entries where tone.loopEnd > 0 { Self.close(tone, in: copy) }
            return UnsafePointer(copy.baseAddress!)
        }
        list = .allocate(capacity: entries.count)
        _ = list.initialize(from: entries.map {
            HeliumTone(left: kept[0] + Int($0.start), right: kept[kept.count - 1] + Int($0.start), frames: $0.frames, pitch: $0.pitch, top: $0.top, loopStart: $0.loopStart, loopEnd: $0.loopEnd)
        })
    }

    /// Makes the end of a loop run into its start. In the recording it does, but packing changes both a little, and smears the
    /// start of the next tone over the end of this one. Either would tick each time the loop goes round.
    private static func close(_ tone: Entry, in samples: UnsafeMutableBufferPointer<Float>) {
        let start = Int(tone.start + tone.loopStart), end = Int(tone.start + tone.loopEnd), length = min(2048, Int(tone.loopStart))
        for step in 0..<length {
            let share = Float(step + 1) / Float(length)
            samples[end - length + step] += (samples[start - length + step] - samples[end - length + step]) * share
        }
    }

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
