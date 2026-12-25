import Foundation

/// A sound in one channel, for an agent to listen to. That is what agents bring a recording down to anyway.
public struct Recording: Equatable, Sendable {
    public var samples: [Int16]
    /// How many of them there are in a second.
    public var rate: Int

    public init(samples: [Int16], rate: Int) {
        self.samples = samples
        self.rate = rate
    }

    public var seconds: Double { Double(samples.count) / Double(rate) }

    /// Only what is between two moments, in seconds.
    public func part(from start: Double, to end: Double) -> Recording {
        let from = min(max(Int((start * Double(rate)).rounded()), 0), samples.count), to = min(max(Int((end * Double(rate)).rounded()), from), samples.count)
        return Recording(samples: Array(samples[from..<to]), rate: rate)
    }

    /// It as a WAV file.
    public var file: Data {
        var file = Data()
        func add(_ text: String) { file += Data(text.utf8) }
        func add<Number: FixedWidthInteger>(_ number: Number) { withUnsafeBytes(of: number.littleEndian) { file += Data($0) } }
        let bytes = samples.count * 2
        add("RIFF"); add(UInt32(36 + bytes)); add("WAVE")
        add("fmt "); add(UInt32(16)); add(UInt16(1)); add(UInt16(1)); add(UInt32(rate)); add(UInt32(rate * 2)); add(UInt16(2)); add(UInt16(16))
        add("data"); add(UInt32(bytes))
        file += samples.map(\.littleEndian).withUnsafeBytes { Data($0) }
        return file
    }
}
