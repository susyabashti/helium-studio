import AVFAudio
import AudioToolbox
import HeliumSong

/// Plays an instrument by somebody else note by note, faster than anybody could, and keeps what it sounds like.
///
/// From then on it is a sound like any other: it can be layered, the dials turn it, and a song with it plays on a Mac that hasn't got the plug-in.
public enum PlugInPlayer {
    /// In seconds: how long a key is held, and how long it rings after that.
    private static let held = 3.4, ring = 0.8
    private static let rate = 48_000.0
    /// The keys that are played. Helium bends each to the ones around it.
    static let keys = Array(stride(from: 28, through: 96, by: 4))

    /// What an instrument can be told to sound like, by name.
    @MainActor
    public static func presets(of model: PlugIn.Model) async throws -> [String] { try await load(model).presets.map(\.name) }

    /// `program` is for those that have the usual 128 instruments of MIDI. With a `key`, only that one is played, for as long as it sounds.
    @MainActor
    public static func play(_ model: PlugIn.Model, preset: String? = nil, program: Int? = nil, parameters: [String: Double] = [:], key: Int? = nil, shelf: Shelf = Shelf()) async throws -> (file: Audio, parts: [Snippet]) {
        let player = try await load(model)
        if let preset {
            guard let found = player.presets.first(where: { $0.name.lowercased() == preset.lowercased() }) else { throw AudioFile.Problem("\(model.name) has no preset called “\(preset)”.") }
            player.au.currentPreset = found
        }
        for (name, value) in parameters {
            guard let parameter = player.au.parameterTree?.allParameters.first(where: { $0.displayName.lowercased() == name.lowercased() && $0.flags.contains(.flag_IsWritable) }) else { throw AudioFile.Problem("\(model.name) has nothing called “\(name)”.") }
            parameter.value = AUValue(min(max(value, Double(parameter.minValue)), Double(parameter.maxValue)))
        }
        try player.start()
        let title = [model.name, preset ?? program.map { "program \($0)" }].compactMap(\.self).joined(separator: " ")
        let (place, cuts) = try await Task.detached(priority: .userInitiated) { try player.record(key.map { [$0] } ?? keys, program: program, isHit: key != nil) }.value
        defer { try? FileManager.default.removeItem(at: place) }
        guard !cuts.isEmpty else { throw AudioFile.Problem("\(title) makes no sound. Some plug-ins have to be opened and set up in another app first.") }
        let file = try await AudioFile.learn(place, name: title, source: model.maker, isMusic: false, shelf: shelf)
        return (file, cuts.map { cut in
            var part = Snippet(file: file.fileName, from: cut.from, to: min(cut.to, file.seconds), note: key == nil ? Double(cut.key) : nil)
            if cut.isHeld { part.loop = .somewhere }
            return part
        })
    }

    @MainActor
    private static func load(_ model: PlugIn.Model) async throws -> Player {
        let kind = AudioComponentDescription(componentType: model.kind.type, componentSubType: model.kind.code, componentManufacturer: model.kind.maker, componentFlags: 0, componentFlagsMask: 0)
        let au = try await AUAudioUnit.instantiate(with: kind, options: .loadOutOfProcess)
        guard au.outputBusses.count > 0 else { throw AudioFile.Problem("\(model.name) can’t be played.") }
        try au.outputBusses[0].setFormat(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!)
        au.maximumFramesToRender = AUAudioFrameCount(Player.size)
        return Player(au)
    }

    /// Where a note is in the file.
    private struct Cut: Sendable { var key: Int, from, to: Double, isHeld: Bool }

    /// Only one thread at a time uses it: the main one until the first note, and after that the one that plays.
    private final class Player: @unchecked Sendable {
        static let size = 512

        let au: AUAudioUnit
        private var time = 0.0
        private let buffer: AVAudioPCMBuffer

        init(_ au: AUAudioUnit) { (self.au, buffer) = (au, AVAudioPCMBuffer(pcmFormat: AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!, frameCapacity: AVAudioFrameCount(Self.size))!) }
        deinit { au.deallocateRenderResources() }

        var presets: [AUAudioUnitPreset] { (au.factoryPresets ?? []) + (au.supportsUserPresets ? au.userPresets : []) }

        func start() throws {
            // Nobody listens, so it may take as long as it needs for every sample.
            au.isRenderingOffline = true
            try au.allocateRenderResources()
        }

        private func send(_ bytes: [UInt8]) { au.scheduleMIDIEventBlock?(AUEventSampleTimeImmediate, 0, bytes.count, bytes) }

        /// The next moments of what it plays, one side after the other.
        private func render(_ seconds: Double) -> [[Float]] {
            var sides: [[Float]] = [[], []]
            let block = au.renderBlock, count = Int(seconds * rate) / Self.size
            for index in 0..<2 { sides[index].reserveCapacity(count * Self.size) }
            for _ in 0..<count {
                var flags = AudioUnitRenderActionFlags(), stamp = AudioTimeStamp()
                (stamp.mSampleTime, stamp.mFlags) = (time, .sampleTimeValid)
                buffer.frameLength = AVAudioFrameCount(Self.size)
                time += Double(Self.size)
                let isFine = block(&flags, &stamp, AUAudioFrameCount(Self.size), 0, buffer.mutableAudioBufferList, nil) == noErr
                for index in 0..<2 {
                    // It may have put its own memory in there.
                    let data = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)[index].mData?.assumingMemoryBound(to: Float.self)
                    if isFine, let data { sides[index].append(contentsOf: UnsafeBufferPointer(start: data, count: Self.size)) } else { sides[index].append(contentsOf: repeatElement(0, count: Self.size)) }
                }
            }
            return sides
        }

        func record(_ keys: [Int], program: Int?, isHit: Bool) throws -> (place: URL, cuts: [Cut]) {
            if let program { send([0xC0, UInt8(min(max(program, 0), 127))]) }
            // Some are still reading their samples from the disk.
            for _ in 0..<20 {
                send([0x90, UInt8(keys[keys.count / 2]), 100])
                let sound = render(0.3)
                send([0x80, UInt8(keys[keys.count / 2]), 0])
                _ = render(0.5)
                if sound[0].contains(where: { abs($0) > 0.001 }) { break }
                Thread.sleep(forTimeInterval: 0.25)
            }
            au.reset()

            var all: [[Float]] = [[], []], cuts: [Cut] = []
            for key in keys {
                try Task.checkCancellation()
                send([0x90, UInt8(key), 100])
                var note = render(isHit ? 6 : held)
                send([0x80, UInt8(key), 0])
                let end = note[0].count, after = render(ring)
                for index in 0..<2 { note[index] += after[index] }
                _ = render(1)
                au.reset()
                let loud = zip(note[0], note[1]).map { max(abs($0), abs($1)) }, highest = loud.max() ?? 0
                guard highest > 0.001, let first = loud.firstIndex(where: { $0 > highest * 0.01 }) else { continue }
                // What is still there when the key comes up goes on for as long as somebody holds it.
                let isHeld = !isHit && (loud[max(0, end - 14_400)..<end].max() ?? 0) > highest * 0.1
                let start = max(first - 96, 0), last = isHeld ? end : min((loud.lastIndex { $0 > highest * 0.002 } ?? loud.count - 1) + 960, loud.count)
                guard last > start + 480 else { continue }
                cuts.append(Cut(key: key, from: Double(all[0].count) / rate, to: Double(all[0].count + last - start) / rate, isHeld: isHeld))
                for index in 0..<2 { all[index] += note[index][start..<last] + [Float](repeating: 0, count: 2400) }
            }
            return (try write(all), cuts)
        }

        private func write(_ sides: [[Float]]) throws -> URL {
            let place = FileManager.default.temporaryDirectory.appending(path: "Helium-\(UUID().uuidString).flac"), count = max(sides[0].count, 1)
            let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!, all = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count))!
            // Some are louder than a file can be.
            let highest = sides.joined().reduce(Float(0)) { max($0, abs($1)) }, gain = highest > 0.98 ? 0.98 / highest : 1
            all.frameLength = AVAudioFrameCount(count)
            for index in 0..<2 { for frame in 0..<count { all.floatChannelData![index][frame] = frame < sides[index].count ? sides[index][frame] * gain : 0 } }
            let file = try AVAudioFile(forWriting: place, settings: [AVFormatIDKey: kAudioFormatFLAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 24])
            try file.write(from: all)
            return place
        }
    }
}
