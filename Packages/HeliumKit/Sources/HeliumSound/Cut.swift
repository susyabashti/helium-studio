import Foundation
import HeliumSong

/// Everything that decides how a piece of a sound file sounds. When it plays makes no difference here.
struct Cut: Hashable, Sendable {
    var audio: Audio.ID
    /// In seconds of the file.
    var from, to: Double
    /// How much faster it goes than in the file.
    var speed: Double
    /// Semitones up or down.
    var shift: Double
    /// It starts again the moment it ends, so its end has to lead into its beginning.
    var isLoop: Bool

    /// `beats` is how long it has to be if it goes round without a gap.
    init(_ clip: Clip, tempo: Double, beats: Double? = nil) {
        (audio, from, to, shift, isLoop) = (clip.audio, clip.from, clip.to, clip.shift, beats != nil)
        speed = beats.map { (clip.to - clip.from) * tempo / 60 / $0 } ?? clip.speed(at: tempo)
    }

    /// It would do until this one is ready. It is the same moment of the file at the same time.
    func isCloseTo(_ other: Cut) -> Bool { audio == other.audio && from == other.from && to == other.to && abs(speed - other.speed) < 1e-9 }

    /// Takes away the `margin` samples that are too many on both sides, so that neither end clicks. A cut can go right through
    /// the middle of a sound.
    func trim(_ samples: [Float], margin: Int, rate: Double) -> [Float] {
        guard samples.count > 2 * margin else { return [] }
        var body = Array(samples[margin..<samples.count - margin])
        func fade(_ seconds: Double) -> Int { min(Int(seconds * rate), body.count / 2) }
        if isLoop {
            let count = min(fade(0.01), margin)
            if from > 0 {
                // It leads into what comes right before its beginning, and so its beginning can stay as it is.
                for index in 0..<count {
                    let way = Float(index + 1) / Float(count), at = body.count - count + index
                    body[at] = body[at] * (1 - way) + samples[margin - count + index] * way
                }
            } else if let last = body.last, abs(last - body[0]) > 0.02 {
                for index in 0..<fade(0.003) { body[body.count - 1 - index] *= Float(index) / Float(fade(0.003)) }
            }
        } else {
            if from > 0 { for index in 0..<fade(0.002) { body[index] *= Float(index) / Float(fade(0.002)) } }
            for index in 0..<fade(0.005) { body[body.count - 1 - index] *= Float(index) / Float(fade(0.005)) }
        }
        return body
    }
}
