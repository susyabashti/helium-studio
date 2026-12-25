import HeliumSong

/// Renders a song without a speaker, faster than real time.
public enum SoundFile {
    /// The left and right channels of `beats` beats at the speed the song has at `start`, without anything that was recorded. `trim` is how
    /// far the mix is turned down before the limiter, in decibels.
    public static func render(_ arrangement: Arrangement, from start: Double = 0, beats: Double, sampleRate: Double = 48_000, trim: Double = 0) -> (left: [Float], right: [Float]) {
        render(arrangement, from: start, beats: beats, sampleRate: sampleRate, trim: trim, sound: { _ in nil })
    }

    static func render(_ arrangement: Arrangement, from start: Double = 0, beats: Double, sampleRate: Double = 48_000, trim: Double = 0, sound: (Recipe) -> Sound?) -> (left: [Float], right: [Float]) {
        let synth = Synth(sampleRate: sampleRate)
        synth.setArrangement(arrangement, sound: sound)
        return render(synth, from: start, beats: beats, tempo: arrangement.paces.last { $0.from <= start }?.tempo ?? Song.defaultTempo, trim: trim)
    }

    /// The same with an engine that has its song already.
    static func render(_ synth: Synth, from start: Double = 0, beats: Double, tempo: Double, trim: Double = 0) -> (left: [Float], right: [Float]) {
        let frames = Int(beats * 60 / tempo * synth.sampleRate), block = 512
        synth.setTrim(trim)
        synth.seek(to: start)
        synth.play()
        var left = [Float](repeating: 0, count: frames), right = left
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                for at in stride(from: 0, to: frames, by: block) {
                    synth.render(left: l.baseAddress! + at, right: r.baseAddress! + at, frames: min(block, frames - at), hostTime: 0)
                }
            }
        }
        return (left, right)
    }
}
