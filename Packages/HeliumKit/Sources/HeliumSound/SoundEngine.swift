import AVFAudio
import CoreAudio
import HeliumSong
import Synchronization

/// Plays the song through the Mac's output.
@MainActor
public final class SoundEngine {
    /// Reads where the song is, as it is heard. Safe to use from any thread.
    public let clock: SongClock

    /// Set when the output could not be started. The song then stands still.
    public private(set) var failure: (any Error)?

    private let synth: Synth
    private let booth: Booth
    private let hearing: Hearing
    /// The plug-ins that tracks go through.
    public let rack: Rack
    private var arrangement = Arrangement()
    private let engine = AVAudioEngine()
    private let source: AVAudioSourceNode
    private let latency = Latency()
    private var isPlaying = false
    /// Plays sounds on their own, while the song is silent.
    private let soloist = AVAudioPlayerNode()
    private var isSolo = false { didSet { synth.setVolume(isSolo ? 0 : volume) } }
    private var volume = 1.0
    private var observer: (any NSObjectProtocol)?

    public init() {
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        synth = Synth(sampleRate: rate > 0 ? rate : 48_000)
        clock = SongClock(synth: synth, latency: latency)
        booth = Booth(rate: synth.sampleRate)
        rack = Rack(rate: synth.sampleRate)
        hearing = Hearing(rate: synth.sampleRate, sources: booth.finished)
        source = Self.makeSource(synth)
        engine.attach(source)
        engine.attach(soloist)
        connect()
        booth.onReady = { [weak self] in
            self?.apply()
            self?.balance()
        }
        rack.onChange = { [weak self] in self?.apply() }

        // Headphones in, headphones out: the system stops the engine and we carry on where we were.
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.soloist.stop()
                self.connect()
                if self.isPlaying { self.start() }
            }
        }
    }

    isolated deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        engine.stop()
    }

    public func setArrangement(_ arrangement: Arrangement) {
        self.arrangement = arrangement
        apply()
    }

    private func apply() {
        synth.setArrangement(arrangement, sound: booth.sound(for:), file: booth.sound(for:), insert: rack.insert(for:), tones: { [booth] in booth.tones(for: $0) })
        booth.tidy()
    }

    // MARK: - Listening to the song

    private var form: SongForm?
    private var balancing: Task<Void, Never>?

    /// Turns the song down as a whole, as far as it needs, so that the limiter doesn't have to press down the drums.
    public func balance(_ form: SongForm) {
        guard form != self.form else { return }
        self.form = form
        balance()
    }

    private func balance() {
        guard let form else { return }
        balancing?.cancel()
        balancing = Task {
            try? await Task.sleep(for: .milliseconds(150))                   // more may follow at once, such as from a hand on a fader
            guard !Task.isCancelled else { return }
            let trim = await hearing.trim(for: form)
            if !Task.isCancelled { synth.setTrim(trim) }
        }
    }

    /// What a loop sounds like. Nobody hears it meanwhile. A voice or an instrument that has only just come into the song may still be on its
    /// way, and most are there in a moment.
    public func listen(to song: Song) async -> Impression {
        await booth.prepare(Arrangement(always: song), within: .seconds(2))
        return await hearing.listen(to: song)
    }

    // MARK: - Recorded voices and sound files

    /// All of the recordings and files that can be heard from now on. The booth forgets any others.
    public func keep(_ takes: [Take], _ audio: [Audio]) { booth.keep(takes, audio) }

    /// One more, which was recorded just now. `clean` is the same without the music.
    public func keep(_ take: Take, samples: [Float], clean: [Float]?) { booth.keep(take, samples: samples, clean: clean) }

    /// One more file, before the song has it.
    public func keep(_ file: Audio) { booth.keep(file) }

    /// Returns once every voice and file in an arrangement can be heard without a gap.
    public func prepare(_ arrangement: Arrangement) async { await booth.prepare(arrangement) }

    /// Whether the person hears the music without anybody else hearing it, such as a microphone.
    public var isPrivate: Bool {
        let device = engine.outputNode.auAudioUnit.deviceID
        func read(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> UInt32 {
            var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain), value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
            return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr ? value : 0
        }
        return switch read(kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal) {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: true
        case kAudioDeviceTransportTypeBuiltIn: read(kAudioDevicePropertyDataSource, kAudioDevicePropertyScopeOutput) == Self.headphones
        default: false
        }
    }

    private static let headphones = UInt32(0x6864_706E)                       // “hdpn”

    // MARK: - Playing

    public func setLevel(_ level: Double, of lane: Lane) { synth.setLevel(level, of: lane) }
    public func setVolume(_ volume: Double) {
        self.volume = volume
        synth.setVolume(isSolo ? 0 : volume)
        soloist.volume = Float(volume)
    }
    public func seek(to beat: Double) { synth.seek(to: beat) }
    /// The music steps back while somebody talks: quieter, and as if heard from the next room. 1 is all the way.
    public func stepBack(_ way: Double) { synth.setAway(way) }

    public func play() {
        isPlaying = true
        synth.play()
        start()
    }

    /// Fades out, then lets the audio hardware sleep. The task ends once nothing can be heard any more; quitting any
    /// sooner would click.
    @discardableResult
    public func pause() -> Task<Void, Never> {
        isPlaying = false
        synth.pause()
        return Task {
            guard engine.isRunning else { return }
            for _ in 0..<40 where !synth.isSilent { try? await Task.sleep(for: .milliseconds(25)) }
            guard !isPlaying, !isSolo else { return }
            engine.pause()
            rack.fallSilent()
        }
    }

    // MARK: - Sounds on their own

    /// Plays something in place of the song, which goes on in silence, and returns once it is over. What was heard like this before makes way.
    public func audition(_ taste: Tryout.Taste) async {
        let frames = min(taste.left.count, taste.right.count)
        guard frames > 0, let format = AVAudioFormat(standardFormatWithSampleRate: Tryout.rate, channels: 2), let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else { return }
        // As loud as a song is, as far as that goes.
        let highest = max(taste.left.reduce(0) { max($0, abs($1)) }, taste.right.reduce(0) { max($0, abs($1)) }, 1e-4), gain = min(1.8, 0.9 / highest)
        buffer.frameLength = buffer.frameCapacity
        for (channel, samples) in [taste.left, taste.right].enumerated() { for index in 0..<frames { buffer.floatChannelData![channel][index] = samples[index] * gain } }
        isSolo = true
        if soloist.isPlaying {
            soloist.volume = 0                                               // a sound that stops at once clicks
            try? await Task.sleep(for: .milliseconds(30))
            soloist.stop()
            soloist.volume = Float(volume)
            guard !Task.isCancelled else { return }
        }
        start()
        guard engine.isRunning else { return }
        soloist.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        soloist.play()
        try? await Task.sleep(for: .seconds(taste.seconds))
    }

    /// The song is heard again, if it is playing.
    public func endAudition() {
        guard isSolo else { return }
        Task {
            soloist.volume = 0
            try? await Task.sleep(for: .milliseconds(30))
            guard !isSolo else { return }                                    // somebody tries the next one already
            soloist.stop()
            soloist.volume = Float(volume)
            if !isPlaying { engine.pause() }
        }
        isSolo = false
    }

    private func start() {
        guard !engine.isRunning else { return }
        do {
            useSmallBuffers()
            try engine.start()
            latency.seconds = engine.outputNode.presentationLatency
            failure = nil
        } catch {
            failure = error
        }
    }

    private func connect() {
        let format = AVAudioFormat(standardFormatWithSampleRate: synth.sampleRate, channels: 2)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        engine.connect(soloist, to: engine.mainMixerNode, format: AVAudioFormat(standardFormatWithSampleRate: Tryout.rate, channels: 2))
    }

    /// 128 frames is 2.7 ms at 48 kHz. Outputs that can't go that low keep their own size.
    private func useSmallBuffers() {
        var frames: UInt32 = 128
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyBufferFrameSize, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectSetPropertyData(engine.outputNode.auAudioUnit.deviceID, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &frames)
    }

    // Built outside the main actor, because the audio thread calls it.
    private nonisolated static func makeSource(_ synth: Synth) -> AVAudioSourceNode {
        let format = AVAudioFormat(standardFormatWithSampleRate: synth.sampleRate, channels: 2)!
        return AVAudioSourceNode(format: format) { _, timestamp, frames, list in
            let buffers = UnsafeMutableAudioBufferListPointer(list)
            guard buffers.count == 2,
                  let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = buffers[1].mData?.assumingMemoryBound(to: Float.self)
            else { return kAudioUnitErr_FormatNotSupported }
            let time = timestamp.pointee
            synth.render(left: left, right: right, frames: Int(frames), hostTime: time.mFlags.contains(.hostTimeValid) ? time.mHostTime : mach_absolute_time())
            return noErr
        }
    }
}

final class Latency: Sendable {
    private let bits = Atomic<UInt64>(0)
    var seconds: Double {
        get { Double(bitPattern: bits.load(ordering: .relaxed)) }
        set { bits.store(newValue.bitPattern, ordering: .relaxed) }
    }
}

/// The song's position as it leaves the speakers, which is a little behind what is being rendered.
public struct SongClock: Sendable {
    let synth: Synth
    let latency: Latency

    private static let secondsPerTick: Double = {
        var info = mach_timebase_info()
        mach_timebase_info(&info)
        return Double(info.numer) / Double(info.denom) * 1e-9
    }()

    public var now: Moment { read(at: Double(mach_absolute_time()) * Self.secondsPerTick) }

    /// `time` is in seconds on the clock that `CACurrentMediaTime` reads. For a picture, use the moment it appears on screen.
    public func read(at time: Double) -> Moment {
        let clock = synth.clock
        var beat = clock.beat
        if clock.playing, clock.hostTime > 0 {
            let ahead = time - Double(clock.hostTime) * Self.secondsPerTick - latency.seconds
            beat += min(max(ahead, -1), 1) * clock.beatsPerSecond
        }
        return Moment(beat: beat, beatsPerSecond: clock.beatsPerSecond, isPlaying: clock.playing)
    }

    /// When a beat will be heard, or was, if the song goes on as it does now. In seconds on the same clock.
    public func time(of beat: Double) -> Double {
        let time = Double(mach_absolute_time()) * Self.secondsPerTick, moment = read(at: time)
        return time + (beat - moment.beat) / moment.beatsPerSecond
    }
}
