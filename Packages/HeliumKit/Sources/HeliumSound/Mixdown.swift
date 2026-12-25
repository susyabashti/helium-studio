import AVFAudio
import HeliumSong

/// Writes a song to a file, the way it sounds in the app, plug-ins included. What is playing at the time isn't touched by it.
@MainActor
public enum Mixdown {
    nonisolated fileprivate static let rate = 48_000.0
    /// The engine gets ready before the first beat. In beats.
    nonisolated private static let countIn = 2.0

    /// Plays a song from its first beat to its last, without the tracks that are `silenced`, and then until the room is quiet.
    /// One that is nothing but a loop is there once, and can be repeated without a gap. `progress` goes from 0 to 1.
    public static func write(
        _ song: SongForm, without silenced: Set<Lane> = [], takes: [Take], audio: [Audio], as kind: SoundKind = .wav, to url: URL, shelf: Shelf = Shelf(),
        progress: @escaping @MainActor (Double) -> Void = { _ in }
    ) async throws {
        // The second time round a loop, the end of the first one is still to be heard.
        let song = song.whole, arrangement = song.isLoop ? Arrangement(always: song.sections[0].loop) : Arrangement(song), before = countIn + (song.isLoop ? Song.beats : 0)

        // Everything it needs is made again for this, so that it comes out the same whatever the Mac is connected to.
        let synth = Synth(sampleRate: rate), booth = Booth(rate: rate, shelf: shelf), rack = Rack(rate: rate)
        booth.keep(takes, audio)
        await booth.prepare(arrangement)
        for plugIn in Set(arrangement.parts.flatMap(\.track.plugIns)) where plugIn.isOn { _ = try? await rack.open(plugIn) }
        try Task.checkCancellation()
        synth.setArrangement(arrangement, sound: booth.sound(for:), file: booth.sound(for:), insert: rack.insert(for:), tones: booth.tones(for:))
        for lane in silenced { synth.setLevel(0, of: lane) }
        synth.setTrim(await Hearing(rate: rate, sources: booth.finished).trim(for: silenced.reduce(into: song) { $0.apply(.mute($1, true)) }))
        synth.seek(to: -countIn)
        synth.play()

        let beat = 60 / song.tempo * rate, start = Int((before * beat).rounded()), frames = Int((song.beats * beat).rounded()), endsAtOnce = song.isLoop
        let writing = Task.detached(priority: .userInitiated) {
            // It only takes the place of another file when all of it is there.
            let files = FileManager.default, room = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true), draft = room.appending(path: url.lastPathComponent)
            defer { try? files.removeItem(at: room) }
            try play(synth, from: start, frames: frames, endsAtOnce: endsAtOnce, as: kind, to: draft) { way in Task { @MainActor in progress(way) } }
            if files.fileExists(atPath: url.path) { _ = try files.replaceItemAt(url, withItemAt: draft) } else { try files.moveItem(at: draft, to: url) }
        }
        defer { withExtendedLifetime((booth, rack)) {} }
        try await withTaskCancellationHandler { try await writing.value } onCancel: { writing.cancel() }
        progress(1)
    }

    nonisolated private static func play(_ synth: Synth, from start: Int, frames: Int, endsAtOnce: Bool, as kind: SoundKind, to url: URL, progress: (Double) -> Void) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!, size = 512
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(size)), let left = buffer.floatChannelData?[0], let right = buffer.floatChannelData?[1] else { throw CocoaError(.featureUnsupported) }
        for at in stride(from: 0, to: start, by: size) { synth.render(left: left, right: right, frames: min(size, start - at), hostTime: 0) }
        let file = try AVAudioFile(forWriting: url, settings: kind.settings)
        var written = 0, quiet = 0
        // The last echo may take a while, but not forever.
        while written < frames || !endsAtOnce && quiet < Int(rate / 2) && written < frames + Int(rate * 10) {
            synth.render(left: left, right: right, frames: size, hostTime: 0)
            buffer.frameLength = AVAudioFrameCount(endsAtOnce ? min(size, frames - written) : size)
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

private extension SoundKind {
    var settings: [String: Any] {
        switch self {
        case .wav: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Mixdown.rate, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 24]
        case .m4a: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Mixdown.rate, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 256_000, AVEncoderAudioQualityKey: AVAudioQuality.max.rawValue]
        }
    }
}
