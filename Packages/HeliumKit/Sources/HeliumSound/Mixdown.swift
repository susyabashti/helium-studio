import AVFAudio
import HeliumSong

/// Writes a song to a file, the way it sounds in the app, plug-ins included. What is playing at the time isn't touched by it.
@MainActor
public enum Mixdown {
    public enum Kind: String, CaseIterable, Sendable {
        case wav, m4a

        var settings: [String: Any] {
            switch self {
            case .wav: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 24]
            case .m4a: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 256_000, AVEncoderAudioQualityKey: AVAudioQuality.max.rawValue]
            }
        }
    }

    nonisolated private static let rate = 48_000.0
    /// The engine gets ready before the first beat. In beats.
    nonisolated private static let countIn = 2.0

    /// Plays a song from its first beat to its last, and then until the room is quiet. `progress` goes from 0 to 1.
    public static func write(_ song: Arrangement, takes: [Take], audio: [Audio], as kind: Kind = .wav, to url: URL, shelf: Shelf = Shelf(), progress: @escaping @MainActor (Double) -> Void = { _ in }) async throws {
        let tempo = song.paces.last { $0.from <= 0 }?.tempo ?? Song.defaultTempo
        guard song.end.isFinite, song.end > 0 else { throw CocoaError(.featureUnsupported) }

        // Everything it needs is made again for this, so that it comes out the same whatever the Mac is connected to.
        let synth = Synth(sampleRate: rate), booth = Booth(rate: rate, shelf: shelf), rack = Rack(rate: rate)
        booth.keep(takes, audio)
        await booth.prepare(song)
        for plugIn in Set(song.parts.flatMap(\.track.plugIns)) where plugIn.isOn { _ = try? await rack.open(plugIn) }
        try Task.checkCancellation()
        synth.setArrangement(song, sound: booth.sound(for:), file: booth.sound(for:), insert: rack.insert(for:))
        synth.seek(to: -countIn)
        synth.play()

        let second = tempo / 60, start = Int(countIn / second * rate), frames = Int(song.end / second * rate)
        let writing = Task.detached(priority: .userInitiated) {
            do {
                try play(synth, from: start, frames: frames, as: kind, to: url) { way in Task { @MainActor in progress(way) } }
            } catch {
                try? FileManager.default.removeItem(at: url)
                throw error
            }
        }
        defer { withExtendedLifetime((booth, rack)) {} }
        try await withTaskCancellationHandler { try await writing.value } onCancel: { writing.cancel() }
        progress(1)
    }

    nonisolated private static func play(_ synth: Synth, from start: Int, frames: Int, as kind: Kind, to url: URL, progress: (Double) -> Void) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!, size = 512
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(size)), let left = buffer.floatChannelData?[0], let right = buffer.floatChannelData?[1] else { throw CocoaError(.featureUnsupported) }
        for at in stride(from: 0, to: start, by: size) { synth.render(left: left, right: right, frames: min(size, start - at), hostTime: 0) }
        let file = try AVAudioFile(forWriting: url, settings: kind.settings)
        var written = 0, quiet = 0
        // The last echo may take a while, but not forever.
        while written < frames || (quiet < Int(rate / 2) && written < frames + Int(rate * 10)) {
            synth.render(left: left, right: right, frames: size, hostTime: 0)
            buffer.frameLength = AVAudioFrameCount(size)
            try file.write(from: buffer)
            var peak: Float = 0
            for index in 0..<size { peak = max(peak, abs(left[index]), abs(right[index])) }
            quiet = peak < 0.0002 ? quiet + size : 0
            if written / size % 200 == 0 {
                try Task.checkCancellation()
                progress(min(Double(written) / Double(frames), 1))
            }
            written += size
        }
    }
}
