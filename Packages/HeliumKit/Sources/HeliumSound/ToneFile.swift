import AVFAudio

extension Tones {
    static let folder = Bundle.module.resourceURL!.appending(path: "Tones", directoryHint: .isDirectory)

    /// The samples of all tones of an instrument, one after the other, for each side.
    static func unpack(_ name: String) throws -> [[Float]] {
        let file = try AVAudioFile(forReading: folder.appending(path: "\(name).m4a"))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else { throw CocoaError(.fileReadCorruptFile) }
        try file.read(into: buffer)
        return (0..<Int(file.processingFormat.channelCount)).map { Array(UnsafeBufferPointer(start: buffer.floatChannelData![$0], count: Int(buffer.frameLength))) }
    }

    /// A stretch of any sound file, on two sides.
    static func read(_ place: URL, from: Double, to: Double) throws -> [[Float]] { try AudioFile.read(place, from: from, to: to, rate: rate) }
}
