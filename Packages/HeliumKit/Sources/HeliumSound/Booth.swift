import AVFAudio
import HeliumSong

/// Makes the sound of recorded voices and sound files, unpacks recorded instruments and bakes the sounds that somebody made, away from
/// the main thread, and keeps what the song needs.
@MainActor
final class Booth {
    /// Something that has to be made before anybody can hear it.
    enum Order: Hashable {
        case voice(Recipe), cut(Cut)

        /// The other one would do until this one is ready.
        func isCloseTo(_ other: Order) -> Bool {
            switch (self, other) {
            case (.voice(let a), .voice(let b)): a.isCloseTo(b)
            case (.cut(let a), .cut(let b)): a.isCloseTo(b)
            default: false
            }
        }
    }

    /// Something else is ready to be heard.
    var onReady: () -> Void = {}

    private let rate: Double, shelf: Shelf
    private var takes: [Take.ID: Take] = [:]
    private var recordings: [Take.ID: Recording] = [:]
    private var files: [Audio.ID: Audio] = [:]
    /// The one that was used last is at the end.
    private var ready: [(order: Order, sound: Sound)] = []
    private var making: [Order: Task<Void, Never>] = [:]
    private var unpacking: [Instrument: Task<Void, Never>] = [:]
    /// What was asked for since the booth was tidied up.
    private var wanted: Set<Order> = []

    /// The sounds that somebody made.
    private let pantry = Pantry()

    /// A recording without its packaging, and the same with nothing but the voice.
    private struct Recording {
        var plain, clean: Task<[Float], any Error>?
    }

    init(rate: Double, shelf: Shelf = Shelf()) {
        (self.rate, self.shelf) = (rate, shelf)
        pantry.onReady = { [weak self] in self?.onReady() }
    }

    func keep(_ all: [Take], _ audio: [Audio]) {
        takes = Dictionary(all.map { ($0.id, $0) }) { $1 }
        recordings = recordings.filter { takes[$0.key] != nil }
        files = Dictionary(audio.map { ($0.id, $0) }) { $1 }
    }

    /// One that was recorded just now, so that nobody has to unpack it again.
    func keep(_ take: Take, samples: [Float], clean: [Float]?) {
        takes[take.id] = take
        let rate = rate
        func ready(_ samples: [Float]) -> Task<[Float], any Error> { Task.detached(priority: .userInitiated) { try TakeFile.convert(samples, from: TakeFile.rate, to: rate) } }
        recordings[take.id] = Recording(plain: ready(samples), clean: clean.map(ready))
    }

    func keep(_ file: Audio) { files[file.id] = file }

    func sound(for recipe: Recipe) -> Sound? { sound(for: .voice(recipe)) }
    func sound(for cut: Cut) -> Sound? { sound(for: .cut(cut)) }

    /// What is there already, for somebody who only listens. Nothing is made for them.
    var finished: Hearing.Sources {
        func find(_ order: Order) -> Sound? { ready.last { $0.order == order }?.sound }
        return Hearing.Sources { find(.voice($0)) } file: { find(.cut($0)) } tones: { track in track.sound.map { self.pantry.finished(Batch($0, notes: track.notes)) } ?? self.tones(for: track.instrument) }
    }

    /// Nil as long as it isn't there. Then it is on its way, unless the recording or the file is gone.
    private func sound(for order: Order) -> Sound? {
        wanted.insert(order)
        if let index = ready.firstIndex(where: { $0.order == order }) {
            ready.append(ready.remove(at: index))
            return ready.last?.sound
        }
        if making[order] == nil, let task = make(order) { making[order] = task }
        return ready.last { $0.order.isCloseTo(order) }?.sound
    }

    /// What a track plays its notes from. Nil as long as there is nothing, and then it is on its way.
    func tones(for track: Track) -> Tones? { track.sound.map { pantry.tones(for: $0, notes: track.notes) } ?? tones(for: track.instrument) }

    /// What people recorded of an instrument, or nil as long as it isn't unpacked.
    private func tones(for instrument: Instrument) -> Tones? {
        if let tones = Tones.ready(instrument) { return tones }
        if unpacking[instrument] == nil {
            unpacking[instrument] = Task {
                if await Task.detached(priority: .userInitiated, operation: { Tones.read(instrument) }).value != nil { onReady() }
            }
        }
        return nil
    }

    /// Returns once everything in an arrangement can be heard without a gap.
    func prepare(_ arrangement: Arrangement) async {
        let pieces = arrangement.parts.flatMap(arrangement.pieces(of:)), orders = pieces.compactMap { $0.recipe.map(Order.voice) ?? $0.cut.map(Order.cut) }
        for order in orders { _ = sound(for: order) }
        let recorded = Set(arrangement.parts.map(\.track.instrument).filter(\.isRecorded))
        for instrument in recorded { _ = tones(for: instrument) }
        for order in orders { await making[order]?.value }
        for instrument in recorded { await unpacking[instrument]?.value }
        await pantry.prepare(arrangement)
    }

    /// The same, for somebody who can't wait any longer than this.
    func prepare(_ arrangement: Arrangement, within limit: Duration) async {
        let (waiting, end) = AsyncStream<Never>.makeStream()
        Task {
            await prepare(arrangement)
            end.finish()
        }
        let alarm = Task {
            try? await Task.sleep(for: limit)
            end.finish()
        }
        for await _ in waiting {}
        alarm.cancel()
    }

    /// The song has asked for all it needs, and that stays, however much it is. Of the rest only the last few are kept, for
    /// somebody who changes their mind.
    func tidy() {
        let others = ready.filter { !wanted.contains($0.order) }.suffix(8), minutes = 60 * Int(rate)
        var room = 11 * minutes, kept = Set<Order>()                          // the longest file there can be fits into this
        for other in others.reversed() where other.sound.length < room {
            room -= other.sound.length
            kept.insert(other.order)
        }
        ready.removeAll { !wanted.contains($0.order) && !kept.contains($0.order) }
        wanted = []
        pantry.tidy()
    }

    private func make(_ order: Order) -> Task<Void, Never>? {
        guard let work = work(for: order) else { return nil }
        return Task {
            let sound = try? await work.value
            making[order] = nil
            guard let sound else { return }
            ready.append((order, sound))
            onReady()
        }
    }

    private func work(for order: Order) -> Task<Sound, any Error>? {
        let rate = rate
        switch order {
        case .voice(let recipe):
            guard let take = takes[recipe.vocal.take] else { return nil }
            let samples = samples(of: take, isClean: recipe.vocal.isClean)
            return Task.detached(priority: .userInitiated) { take.sing(recipe, samples: try await samples.value, rate: rate) }
        case .cut(let cut):
            guard let file = files[cut.audio], let place = shelf.place(of: file), shelf.has(file) else { return nil }
            return Task.detached(priority: .userInitiated) { try AudioFile.sound(of: cut, in: file, at: place, rate: rate) }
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
