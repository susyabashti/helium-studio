import AVFoundation
import Synchronization

/// The microphone, or a recording that stands in for it, in the format that speech recognition wants.
final class Recorder: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let source: Ear.Source
    private let format: AVAudioFormat
    private let onSound: @Sendable (AVAudioPCMBuffer, Double) -> Void
    private let queue = DispatchQueue(label: "Helium microphone", qos: .userInteractive)
    /// Only used on the queue.
    private let session = AVCaptureSession()
    private let state = Mutex((isStopped: false, isOver: false))
    /// Only used on the thread that plays it, once that has started.
    private var recording: AVAudioPCMBuffer?

    /// `onSound` also gets the time at which the sound in the buffer ended, in seconds on the clock of `CACurrentMediaTime`.
    init(_ source: Ear.Source, format: AVAudioFormat, onSound: @escaping @Sendable (AVAudioPCMBuffer, Double) -> Void) {
        self.source = source
        self.format = format
        self.onSound = onSound
    }

    static var isAllowed: Bool? {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: true
        case .notDetermined: nil
        default: false
        }
    }

    static func askToListen() async -> Bool { await AVCaptureDevice.requestAccess(for: .audio) }

    /// A recording has come to its end.
    var isOver: Bool { state.withLock { $0.isOver } }

    /// A recording can wait for its moment, and the microphone starts right away.
    func start(at time: Double? = nil) async throws {
        switch source {
        case .microphone:
            guard Self.isAllowed == true else { throw Ear.Failure.notAllowed }
            // Turning a microphone on takes a moment, and blocks for as long.
            try await withCheckedThrowingContinuation { done in
                queue.async { done.resume(with: Result { try self.open() }) }
            }
        case .file(let file):
            recording = try Self.read(file, as: format)
            // A recording that begins with some of the room is played from before that moment.
            let lead = UserDefaults.standard.double(forKey: "microphoneLead")
            Thread.detachNewThread { self.play(from: (time ?? Self.now) - lead) }
        }
    }

    /// Nothing more is heard from here on. The microphone itself takes a little longer to turn off.
    func stop() {
        state.withLock { $0.isStopped = true }
        queue.async { if self.session.isRunning { self.session.stopRunning() } }
    }

    private var isStopped: Bool { state.withLock { $0.isStopped } }

    // MARK: - Microphone

    /// Whichever microphone is chosen in System Settings at this moment.
    private func open() throws {
        guard !isStopped else { return }
        guard let microphone = AVCaptureDevice.default(for: .audio) else { throw Ear.Failure.noMicrophone }
        let input = try AVCaptureDeviceInput(device: microphone), output = AVCaptureAudioDataOutput()
        output.audioSettings = format.settings
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddInput(input), session.canAddOutput(output) else { throw Ear.Failure.noMicrophone }
        session.addInput(input)
        session.addOutput(output)
        session.startRunning()
        guard session.isRunning else { throw Ear.Failure.noMicrophone }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        let count = AVAudioFrameCount(sample.numSamples)
        guard !isStopped, count > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else { return }
        buffer.frameLength = count
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(count), into: buffer.mutableAudioBufferList) == noErr else { return }
        let clock = CMClockGetHostTimeClock(), time = CMSyncConvertTime(sample.presentationTimeStamp, from: session.synchronizationClock ?? clock, to: clock)
        onSound(buffer, (time.isNumeric ? time.seconds : Self.now) + buffer.seconds)
    }

    static var now: Double { CMClockGetTime(CMClockGetHostTimeClock()).seconds }

    // MARK: - Recording

    private static func read(_ file: URL, as format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        let file = try AVAudioFile(forReading: file)
        guard let whole = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              let sound = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(file.length) / file.processingFormat.sampleRate * format.sampleRate) + 1024),
              let converter = AVAudioConverter(from: file.processingFormat, to: format)
        else { throw CocoaError(.fileReadCorruptFile) }
        try file.read(into: whole)
        var problem: NSError?
        nonisolated(unsafe) var rest: AVAudioPCMBuffer? = whole
        converter.convert(to: sound, error: &problem) { _, status in
            defer { rest = nil }
            status.pointee = rest == nil ? .endOfStream : .haveData
            return rest
        }
        if let problem { throw problem }
        return sound
    }

    private func play(from start: Double) {
        guard let sound = recording else { return }
        let size = Int(format.sampleRate / 50), bytes = Int(format.streamDescription.pointee.mBytesPerFrame)
        for (index, first) in stride(from: 0, to: Int(sound.frameLength), by: size).enumerated() where !isStopped {
            let count = min(size, Int(sound.frameLength) - first)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)) else { break }
            buffer.frameLength = AVAudioFrameCount(count)
            for (from, to) in zip(UnsafeMutableAudioBufferListPointer(sound.mutableAudioBufferList), UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)) {
                if let from = from.mData, let to = to.mData { to.copyMemory(from: from + first * bytes, byteCount: count * bytes) }
            }
            let end = start + 0.02 * Double(index + 1)
            if end > Self.now { Thread.sleep(forTimeInterval: end - Self.now) }
            onSound(buffer, end)
        }
        state.withLock { $0.isOver = true }
    }
}

extension AVAudioPCMBuffer {
    convenience init?(silence seconds: Double, format: AVAudioFormat) {
        let count = AVAudioFrameCount(seconds * format.sampleRate)
        self.init(pcmFormat: format, frameCapacity: count)
        frameLength = count
        for buffer in UnsafeMutableAudioBufferListPointer(mutableAudioBufferList) { if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) } }
    }

    var seconds: Double { Double(frameLength) / format.sampleRate }

    /// The average over the buffer, in decibels below full scale.
    var loudness: Double {
        let count = Int(frameLength) * stride
        guard count > 0 else { return -100 }
        var sum = 0.0
        if let samples = int16ChannelData?[0] {
            for index in Swift.stride(from: 0, to: count, by: stride) { sum += pow(Double(samples[index]) / 32768, 2) }
        } else if let samples = floatChannelData?[0] {
            for index in Swift.stride(from: 0, to: count, by: stride) { sum += pow(Double(samples[index]), 2) }
        }
        return max(10 * log10(sum / Double(frameLength) + 1e-10), -100)
    }
}
