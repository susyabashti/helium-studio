import AVFAudio
import HeliumSong

/// Renders a song without a speaker, faster than real time.
public enum SoundFile {
    /// The left and right channels of `beats` beats at the speed the song has at `start`.
    public static func render(_ arrangement: Arrangement, from start: Double = 0, beats: Double, sampleRate: Double = 48_000, takes: [Take] = []) -> (left: [Float], right: [Float]) {
        let tempo = arrangement.paces.last { $0.from <= start }?.tempo ?? Song.defaultTempo
        let synth = Synth(sampleRate: sampleRate), frames = Int(beats * 60 / tempo * sampleRate), block = 512
        synth.setArrangement(arrangement, sound: { recipe in
            takes.first { $0.id == recipe.vocal.take }.flatMap { take in
                guard var samples = try? TakeFile.convert(TakeFile.unpack(take.sound), from: TakeFile.rate, to: sampleRate) else { return nil }
                if recipe.vocal.isClean { samples = (try? TakeFile.withoutMusic(samples, rate: sampleRate)) ?? samples }
                return take.sing(recipe, samples: samples, rate: sampleRate)
            }
        })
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

    public static func write(_ sound: (left: [Float], right: [Float]), to url: URL, sampleRate: Double = 48_000) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 24,
        ])
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sound.left.count))!
        buffer.frameLength = buffer.frameCapacity
        for (channel, samples) in [sound.left, sound.right].enumerated() {
            samples.withUnsafeBufferPointer { buffer.floatChannelData![channel].update(from: $0.baseAddress!, count: samples.count) }
        }
        try file.write(from: buffer)
    }
}
