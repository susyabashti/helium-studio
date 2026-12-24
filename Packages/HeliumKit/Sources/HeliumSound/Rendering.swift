import HeliumSong

/// Renders a song without a speaker, faster than real time.
public enum SoundFile {
    /// The left and right channels of `beats` beats at the speed the song has at `start`, without anything that was recorded.
    public static func render(_ arrangement: Arrangement, from start: Double = 0, beats: Double, sampleRate: Double = 48_000) -> (left: [Float], right: [Float]) {
        render(arrangement, from: start, beats: beats, sampleRate: sampleRate, sound: { _ in nil })
    }

    static func render(_ arrangement: Arrangement, from start: Double = 0, beats: Double, sampleRate: Double = 48_000, sound: (Recipe) -> Sound?) -> (left: [Float], right: [Float]) {
        let tempo = arrangement.paces.last { $0.from <= start }?.tempo ?? Song.defaultTempo
        let synth = Synth(sampleRate: sampleRate), frames = Int(beats * 60 / tempo * sampleRate), block = 512
        synth.setArrangement(arrangement, sound: sound)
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
