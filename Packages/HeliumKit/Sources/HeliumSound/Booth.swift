import AVFAudio
import HeliumSong

/// Makes the sound of recorded voices, away from the main thread, and keeps the last ones.
@MainActor
final class Booth {
    /// Another voice is ready to be heard.
    var onReady: () -> Void = {}

    private let rate: Double
    private var takes: [Take.ID: Take] = [:]
    private var recordings: [Take.ID: Recording] = [:]
    /// The one that was used last is at the end.
    private var ready: [(recipe: Recipe, sound: Sound)] = []
    private var making: [Recipe: Task<Void, Never>] = [:]

    /// A recording without its packaging, and the same with nothing but the voice.
    private struct Recording {
        var plain, clean: Task<[Float], any Error>?
    }

    init(rate: Double) { self.rate = rate }

    func keep(_ all: [Take]) {
        takes = Dictionary(all.map { ($0.id, $0) }) { $1 }
        recordings = recordings.filter { takes[$0.key] != nil }
    }

    /// One that was recorded just now, so that nobody has to unpack it again.
    func keep(_ take: Take, samples: [Float], clean: [Float]?) {
        takes[take.id] = take
        let rate = rate
        func ready(_ samples: [Float]) -> Task<[Float], any Error> { Task.detached(priority: .userInitiated) { try TakeFile.convert(samples, from: TakeFile.rate, to: rate) } }
        recordings[take.id] = Recording(plain: ready(samples), clean: clean.map(ready))
    }

    /// Nil as long as it isn't there. Then it is on its way, unless the recording is gone.
    func sound(for recipe: Recipe) -> Sound? {
        if let index = ready.firstIndex(where: { $0.recipe == recipe }) {
            ready.append(ready.remove(at: index))
            return ready.last?.sound
        }
        if making[recipe] == nil, let task = make(recipe) { making[recipe] = task }
        return ready.last { $0.recipe.isCloseTo(recipe) }?.sound
    }

    /// Returns once the sound is there.
    func prepare(_ recipe: Recipe) async {
        _ = sound(for: recipe)
        await making[recipe]?.value
    }

    private func make(_ recipe: Recipe) -> Task<Void, Never>? {
        guard let take = takes[recipe.vocal.take] else { return nil }
        let samples = samples(of: take, isClean: recipe.vocal.isClean), rate = rate
        return Task {
            let singing = Task.detached(priority: .userInitiated) { take.sing(recipe, samples: try await samples.value, rate: rate) }
            let sound = try? await singing.value
            making[recipe] = nil
            guard let sound else { return }
            ready = ready.suffix(15) + [(recipe, sound)]
            onReady()
        }
    }

    private func samples(of take: Take, isClean: Bool) -> Task<[Float], any Error> {
        var recording = recordings[take.id] ?? Recording()
        defer { recordings[take.id] = recording }
        let rate = rate, plain = recording.plain ?? Task.detached(priority: .userInitiated) { try TakeFile.convert(TakeFile.unpack(take.sound), from: TakeFile.rate, to: rate) }
        recording.plain = plain
        guard isClean else { return plain }
        let clean = recording.clean ?? Task.detached(priority: .userInitiated) {
            let samples = try await plain.value
            return (try? TakeFile.withoutMusic(samples, rate: rate)) ?? samples
        }
        recording.clean = clean
        return clean
    }
}

/// How a recording is kept in a song: as a FLAC file with a single channel, which takes about half of the room and loses nothing.
public enum TakeFile {
    public static let rate = 48_000.0

    public static func pack(_ samples: [Float]) throws -> Data {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let peak = max(samples.lazy.map(abs).max() ?? 0, 1e-6), format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)), let channel = buffer.floatChannelData?[0] else { throw CocoaError(.fileWriteUnknown) }
        buffer.frameLength = buffer.frameCapacity
        for (index, sample) in samples.enumerated() { channel[index] = sample / peak * 0.9 }            // a quiet recording uses all of the bits too
        do {
            let writer = try AVAudioFile(forWriting: file, settings: [AVFormatIDKey: kAudioFormatFLAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVEncoderBitDepthHintKey: 16])
            try writer.write(from: buffer)
        }
        return try Data(contentsOf: file)
    }

    public static func unpack(_ sound: Data) throws -> [Float] {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        try sound.write(to: file)
        let reader = try AVAudioFile(forReading: file)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: reader.processingFormat, frameCapacity: AVAudioFrameCount(reader.length)) else { throw CocoaError(.fileReadCorruptFile) }
        try reader.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }

    private static func temporaryFile() -> URL { FileManager.default.temporaryDirectory.appending(path: "Helium-\(UUID().uuidString).flac") }

    /// The same sound with another number of samples in a second.
    public static func convert(_ samples: [Float], from: Double, to: Double) throws -> [Float] {
        guard from != to else { return samples }
        let input = AVAudioFormat(standardFormatWithSampleRate: from, channels: 1)!, output = AVAudioFormat(standardFormatWithSampleRate: to, channels: 1)!
        let count = Int((Double(samples.count) * to / from).rounded())
        guard let converter = AVAudioConverter(from: input, to: output), let whole = buffer(samples, input),
              let result = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: AVAudioFrameCount(count + 1024))
        else { throw CocoaError(.featureUnsupported) }
        var problem: NSError?
        nonisolated(unsafe) var rest: AVAudioPCMBuffer? = whole
        converter.convert(to: result, error: &problem) { _, status in
            defer { rest = nil }
            status.pointee = rest == nil ? .endOfStream : .haveData
            return rest
        }
        if let problem { throw problem }
        return Array(UnsafeBufferPointer(start: result.floatChannelData![0], count: min(count, Int(result.frameLength))))
    }

    private static func buffer(_ samples: [Float], _ format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))
        buffer?.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { buffer?.floatChannelData?[0].update(from: $0.baseAddress!, count: samples.count) }
        return buffer
    }

    /// The voice alone. macOS can tell a voice from everything else, which is how calls sound clear in a loud room.
    public static func withoutMusic(_ samples: [Float], rate: Double) throws -> [Float] {
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!, engine = AVAudioEngine(), player = AVAudioPlayerNode()
        let isolation = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
            componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_AUSoundIsolation, componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0
        ))
        guard let buffer = buffer(samples, format) else { throw CocoaError(.featureUnsupported) }
        engine.attach(player)
        engine.attach(isolation)
        engine.connect(player, to: isolation, format: format)
        engine.connect(isolation, to: engine.mainMixerNode, format: format)
        let block: AVAudioFrameCount = 4096
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: block)
        AudioUnitSetParameter(isolation.audioUnit, AudioUnitParameterID(kAUSoundIsolationParam_WetDryMixPercent), kAudioUnitScope_Global, 0, 100, 0)
        AudioUnitSetParameter(isolation.audioUnit, AudioUnitParameterID(kAUSoundIsolationParam_SoundToIsolate), kAudioUnitScope_Global, 0, Float(kAUSoundIsolationSoundType_HighQualityVoice), 0)
        try engine.start()
        defer { engine.stop() }
        player.scheduleBuffer(buffer)
        player.play()

        // It looks ahead, so what comes out is late by this much.
        let late = Int((isolation.auAudioUnit.latency * rate).rounded())
        guard let part = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: block) else { throw CocoaError(.featureUnsupported) }
        var clean: [Float] = []
        while clean.count < samples.count + late {
            guard try engine.renderOffline(min(block, AVAudioFrameCount(samples.count + late - clean.count)), to: part) == .success else { throw CocoaError(.featureUnsupported) }
            clean += UnsafeBufferPointer(start: part.floatChannelData![0], count: Int(part.frameLength))
        }
        return Array(clean.dropFirst(late))
    }
}
