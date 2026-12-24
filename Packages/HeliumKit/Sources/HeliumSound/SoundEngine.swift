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
    private let engine = AVAudioEngine()
    private let source: AVAudioSourceNode
    private let latency = Latency()
    private var isPlaying = false
    private var observer: (any NSObjectProtocol)?

    public init() {
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        synth = Synth(sampleRate: rate > 0 ? rate : 48_000)
        clock = SongClock(synth: synth, latency: latency)
        source = Self.makeSource(synth)
        engine.attach(source)
        connect()

        // Headphones in, headphones out: the system stops the engine and we carry on where we were.
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.connect()
                if self.isPlaying { self.start() }
            }
        }
    }

    isolated deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        engine.stop()
    }

    public func setArrangement(_ arrangement: Arrangement) { synth.setArrangement(arrangement) }
    public func setLevel(_ level: Double, of lane: Lane) { synth.setLevel(level, of: lane) }
    public func setVolume(_ volume: Double) { synth.setVolume(volume) }
    public func seek(to beat: Double) { synth.seek(to: beat) }
    /// The music steps back while somebody talks: quieter, and as if heard from the next room.
    public func stepBack(_ isBack: Bool) { synth.setAway(isBack) }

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
            if !isPlaying { engine.pause() }
        }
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
