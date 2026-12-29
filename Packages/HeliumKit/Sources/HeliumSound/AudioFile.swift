import AVFoundation
import CryptoKit
import HeliumDSP
import HeliumSong
#if canImport(MusicUnderstanding)
import MusicUnderstanding
#endif

/// Sound files from anywhere: what there is to know about them, and how they sound in a song.
public enum AudioFile {
    /// In seconds. While a file plays, all of it is in memory.
    public static let longest = 600.0
    /// In bytes.
    static let largest = 400_000_000
    /// How the kinds that work are called.
    public static let kinds = "MP3, M4A, WAV, FLAC, AIFF, CAF and WebM"

    /// Why a file can't be used, in words for whoever brought it.
    public struct Problem: LocalizedError {
        public let errorDescription: String?
        init(_ text: String) { errorDescription = text }

        static func unreadable(_ name: String) -> Problem { Problem("Helium can’t read “\(name)”. \(kinds) work.") }
    }

    // MARK: - What it is about

    /// Finds out what there is to know about a file, and puts a copy of it on the shelf. For a whole song this takes a few seconds. Of something
    /// that isn't music, such as a single hit, nobody needs to know the beat and the key.
    public static func learn(_ original: URL, name: String? = nil, source: String? = nil, isMusic: Bool = true, shelf: Shelf = Shelf()) async throws -> Audio {
        let name = name ?? original.deletingPathExtension().lastPathComponent
        let learning = Task.detached(priority: .userInitiated) {
            let sound = try unboxed(original, name: name)
            defer { if sound != original { try? FileManager.default.removeItem(at: sound) } }
            var file = try identify(sound, name: name)
            file.source = source ?? original.lastPathComponent
            guard let place = shelf.place(of: file) else { throw Problem.unreadable(name) }
            let isNew = !shelf.has(file)
            try shelf.keep(copyOf: sound, as: file)
            do {
                try await study(&file, at: place, isMusic: isMusic)
            } catch {
                if isNew { try? FileManager.default.removeItem(at: place) }
                throw error
            }
            return file
        }
        return try await withTaskCancellationHandler { try await learning.value } onCancel: { learning.cancel() }
    }

    /// The file itself, or only its sound if macOS doesn't open files of this kind.
    private static func unboxed(_ original: URL, name: String) throws -> URL {
        guard let reader = try? FileHandle(forReadingFrom: original), let start = try? reader.read(upToCount: 4), WebM.isOne(start) else { return original }
        guard let sound = WebM.sound(in: try Data(contentsOf: original, options: .mappedIfSafe)) else { throw Problem.unreadable(name) }
        let copy = FileManager.default.temporaryDirectory.appending(path: "Helium-\(UUID().uuidString).caf")
        try sound.write(to: copy)
        return copy
    }

    /// What is in a file decides what it is called, so the same file is always the same.
    private static func identify(_ url: URL, name: String) throws -> Audio {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), size.isRegularFile == true, let reader = try? FileHandle(forReadingFrom: url) else {
            throw Problem("There is no file at \(url.path), or Helium may not read it.")
        }
        guard (size.fileSize ?? 0) <= largest else { throw Problem("“\(name)” is larger than \(largest / 1_000_000) MB. Helium can’t take files like that.") }
        defer { try? reader.close() }
        var hash = SHA256(), start: Data?
        while let part = try reader.read(upToCount: 1 << 20), !part.isEmpty {
            if start == nil { start = part.prefix(16) }
            hash.update(data: part)
            try Task.checkCancellation()
        }
        return Audio(id: Self.name(of: hash), name: name, kind: Audio.kind(of: start ?? Data()) ?? url.pathExtension.lowercased(), seconds: 0)
    }

    private static func name(of hash: SHA256) -> Audio.ID { hash.finalize().map { String(format: "%02x", $0) }.joined() }

    /// Takes the files out of a song that came from somewhere else, and puts them on the shelf. One that isn't what it says it
    /// is stays out.
    public static func unpack(_ session: Session, shelf: Shelf = Shelf()) -> Session {
        var session = session
        for var file in session.audio {
            guard let sound = file.file else { continue }
            var hash = SHA256()
            hash.update(data: sound)
            if name(of: hash) == file.id, !shelf.has(file) { try? shelf.keep(sound, as: file) }
            file.file = nil
            session.keep(file)
        }
        return session
    }

    /// The same for a pack that somebody else has made.
    static func unpack(_ pack: Pack, shelf: Shelf = Shelf()) -> Pack {
        var pack = pack
        for index in pack.sounds.indices {
            pack.sounds[index].files = pack.sounds[index].files.map { file in
                guard let sound = file.file else { return file }
                var hash = SHA256(), plain = file
                hash.update(data: sound)
                if name(of: hash) == file.id, !shelf.has(file) { try? shelf.keep(sound, as: file) }
                plain.file = nil
                return plain
            }
        }
        return pack
    }

    private static func study(_ file: inout Audio, at place: URL, isMusic: Bool) async throws {
        guard let sound = try? AVAudioFile(forReading: place), sound.length > 0 else { throw Problem.unreadable(file.name) }
        let rate = sound.processingFormat.sampleRate
        file.seconds = Double(sound.length) / rate
        guard file.seconds <= longest else { throw Problem("“\(file.name)” is \(Int(file.seconds / 60)) minutes long. Helium can take files of up to \(Int(longest / 60)) minutes.") }
        let sides = try read(place, from: 0, to: file.seconds, rate: rate), meter = Meter(left: sides[0], right: sides[1], rate: rate)
        guard meter.loudness.contains(where: { $0 > 0 }) else { throw Problem("There is nothing to hear in “\(file.name)”.") }
        (file.loudness, file.gain) = (meter.loudness, meter.gain)
        try Task.checkCancellation()
        guard isMusic else { return }

        // What the file says about itself is trusted more than what a computer hears in it.
        let said = await tags(place), heard = await listen(to: sides, rate: rate), tempo = Audio.tempo(in: file.name) ?? said.tempo
        let pulse = Pulse(beats: heard.beats, bars: heard.bars, tempo: tempo, seconds: file.seconds)
        (file.tempo, file.bar, file.key) = (tempo ?? pulse?.tempo, pulse?.bar, Audio.key(in: file.name) ?? said.key ?? heard.key)
    }

    /// What somebody wrote into it.
    private static func tags(_ place: URL) async -> (tempo: Double?, key: String?) {
        let items = (try? await AVURLAsset(url: place).load(.metadata)) ?? []
        func item(_ names: [AVMetadataIdentifier]) -> AVMetadataItem? { names.lazy.compactMap { AVMetadataItem.metadataItems(from: items, filteredByIdentifier: $0).first }.first }
        var tempo: Double?, key: String?
        if let item = item([.id3MetadataBeatsPerMinute, .iTunesMetadataBeatsPerMin]) {
            tempo = (try? await item.load(.numberValue))??.doubleValue
            if tempo == nil { tempo = (try? await item.load(.stringValue))??.trimmingCharacters(in: .whitespaces).components(separatedBy: " ").first.flatMap(Double.init) }
        }
        if let item = item([.id3MetadataInitialKey]) { key = (try? await item.load(.stringValue))?.flatMap { Audio.key(in: $0) } }
        return (tempo.flatMap { Song.tempos.contains($0) ? $0 : nil }, key)
    }

    /// What macOS hears in it: the beats, the bars and the key. It has only been able to do that since macOS 27.
    private static func listen(to sides: [[Float]], rate: Double) async -> (beats: [Double], bars: [Double], key: String?) {
        #if canImport(MusicUnderstanding)
        if #available(macOS 27, *) {
            // It gets to hear what will be played, because not everybody agrees on where an MP3 begins.
            let copy = FileManager.default.temporaryDirectory.appending(path: "Helium-\(UUID().uuidString).wav"), asset = AVURLAsset(url: copy)
            defer { try? FileManager.default.removeItem(at: copy) }
            try? SoundFile.write((sides[0], sides[1]), to: copy, sampleRate: rate)
            guard let session = try? await MusicUnderstandingSession(asset: asset), let result = try? await session.analyze(for: [.rhythm, .key]) else { return ([], [], nil) }
            let key = result.key?.ranges.max { $0.range.duration < $1.range.duration }?.value
            return (result.rhythm?.beats.map(\.seconds) ?? [], result.rhythm?.bars.map(\.seconds) ?? [], key.map(name(of:)))
        }
        #endif
        return ([], [], nil)
    }

    #if canImport(MusicUnderstanding)
    @available(macOS 27, *)
    private static func name(of key: KeyResult.KeySignature) -> String {
        let tonic = "\(key.tonic)".lowercased(), sign = tonic.hasSuffix("flat") ? "♭" : tonic.hasSuffix("sharp") ? "♯" : ""
        return "\(tonic.prefix(1).uppercased())\(sign) \("\(key.mode)".lowercased())"
    }
    #endif

    /// The whole file for an agent to listen to. Agents hear in one channel, and this rate keeps all that matters about the notes.
    public static func recording(of file: Audio, shelf: Shelf = Shelf()) async throws -> Recording {
        guard let place = shelf.place(of: file) else { throw Problem.unreadable(file.name) }
        return try await Task.detached(priority: .userInitiated) {
            let rate = 24_000.0, sides = try read(place, from: 0, to: file.seconds, rate: rate)
            return Recording(samples: zip(sides[0], sides[1]).map { Int16((max(-1, min(($0 + $1) / 2, 1)) * 32_767).rounded()) }, rate: Int(rate))
        }.value
    }

    // MARK: - How it sounds

    /// A stretch of a file on two sides, with `rate` samples in a second. It may reach over both ends, where there is silence.
    static func read(_ place: URL, from: Double, to: Double, rate: Double) throws -> [[Float]] {
        let file = try AVAudioFile(forReading: place), format = file.processingFormat, channels = min(Int(format.channelCount), 2)
        let first = Int((from * format.sampleRate).rounded()), count = max(Int(((to - from) * format.sampleRate).rounded()), 0)
        var sides = [[Float]](repeating: [Float](repeating: 0, count: count), count: channels), at = max(first, 0)
        let end = min(first + count, Int(file.length))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1 << 16) else { throw CocoaError(.featureUnsupported) }
        if at < end { file.framePosition = AVAudioFramePosition(at) }
        while at < end {
            try file.read(into: buffer, frameCount: AVAudioFrameCount(min(end - at, 1 << 16)))
            let frames = Int(buffer.frameLength)
            guard frames > 0, let data = buffer.floatChannelData else { break }        // some files are shorter than they say
            for channel in 0..<channels {
                sides[channel].withUnsafeMutableBufferPointer { $0.baseAddress!.advanced(by: at - first).update(from: data[channel], count: min(frames, end - at)) }
            }
            at += frames
        }
        sides = try sides.map { try TakeFile.convert($0, from: format.sampleRate, to: rate) }
        return sides.count == 1 ? [sides[0], sides[0]] : sides
    }

    /// The same sound at another speed, and higher or lower. Neither changes the other.
    static func stretch(_ sides: [[Float]], rate: Double, speed: Double, shift: Double) throws -> [[Float]] {
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!, engine = AVAudioEngine(), player = AVAudioPlayerNode(), stretcher = AVAudioUnitTimePitch()
        let count = Int((Double(sides[0].count) / speed).rounded()), block: AVAudioFrameCount = 4096
        guard count > 0, let whole = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sides[0].count)), let part = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: block) else { throw CocoaError(.featureUnsupported) }
        whole.frameLength = whole.frameCapacity
        for (channel, samples) in sides.enumerated() { samples.withUnsafeBufferPointer { whole.floatChannelData![channel].update(from: $0.baseAddress!, count: samples.count) } }
        stretcher.pitch = Float(shift * 100)
        engine.attach(player)
        engine.attach(stretcher)
        engine.connect(player, to: stretcher, format: format)
        engine.connect(stretcher, to: engine.mainMixerNode, format: format)
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: block)
        try engine.start()
        defer { engine.stop() }
        player.scheduleBuffer(whole)
        player.play()

        // It looks ahead, so what comes out is late by this much. It also goes through a file in whole samples, so many for every 512 that
        // come out. What it would lose or gain by that is made up for in the next block, or else a long file runs away from its song.
        let late = Int((stretcher.auAudioUnit.latency * rate).rounded()), step = 512.0
        var result = [[Float]](repeating: [], count: 2), owed = 0.0
        for side in 0..<2 { result[side].reserveCapacity(count + late) }
        while result[0].count < count + late {
            let frames = min(block, AVAudioFrameCount(count + late - result[0].count)), steps = Double(frames) / step, way = (speed * step + owed / steps).rounded()
            owed += (speed * step - way) * steps
            stretcher.rate = Float(way / step)
            guard try engine.renderOffline(frames, to: part) == .success, part.frameLength > 0 else { throw CocoaError(.featureUnsupported) }
            for side in 0..<2 { result[side] += UnsafeBufferPointer(start: part.floatChannelData![side], count: Int(part.frameLength)) }
            try Task.checkCancellation()
        }
        return result.map { Array($0.dropFirst(late)) }
    }

    /// What a song needs of a file, ready to be played.
    static func sound(of cut: Cut, in file: Audio, at place: URL, rate: Double) throws -> Sound {
        // A little more than is needed, so that the ends sound like the rest.
        let more = 0.25, gain = Float(pow(10, file.gain / 20)), isAsItWas = abs(cut.speed - 1) < 1e-6 && cut.shift == 0
        var sides = try read(place, from: cut.from - more, to: cut.to + more, rate: rate)
        if !isAsItWas { sides = try stretch(sides, rate: rate, speed: cut.speed, shift: cut.shift) }
        let margin = Int((more / cut.speed * rate).rounded()), ready = sides.map { cut.trim($0, margin: margin, rate: rate).map { $0 * gain } }
        guard !ready[0].isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        return Sound(helium_sound_create(ready[0], ready[1], Int32(ready[0].count)))
    }
}
