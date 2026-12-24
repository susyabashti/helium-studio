import AVFAudio
import HeliumSong

extension SoundFile {
    /// The same with everybody who sings in it.
    public static func render(_ arrangement: Arrangement, from start: Double = 0, beats: Double, sampleRate: Double = 48_000, takes: [Take]) -> (left: [Float], right: [Float]) {
        render(arrangement, from: start, beats: beats, sampleRate: sampleRate, sound: { recipe in
            takes.first { $0.id == recipe.vocal.take }.flatMap { take in
                guard var samples = try? TakeFile.convert(TakeFile.unpack(take.sound), from: TakeFile.rate, to: sampleRate) else { return nil }
                if recipe.vocal.isClean { samples = (try? TakeFile.withoutMusic(samples, rate: sampleRate)) ?? samples }
                return take.sing(recipe, samples: samples, rate: sampleRate)
            }
        })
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
