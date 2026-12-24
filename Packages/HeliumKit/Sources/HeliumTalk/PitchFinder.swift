import Foundation

/// Finds the pitch of a single voice, a hundred times a second. This is the YIN method: it looks for the shortest time
/// after which the sound repeats itself.
public struct PitchFinder: Sendable {
    /// What a voice needs, and no more.
    static let rate = 16_000.0
    /// From a low hum to a high whistle, in hertz.
    static let low = 70.0, high = 1100.0
    /// How long it listens for one reading. The reading belongs to the middle of it.
    static let window = 0.064, step = 0.010

    private let rate: Double
    private var samples: [Float] = []
    private var time = 0.0
    /// How much it has heard so far, in seconds.
    var heard: Double { time + Double(samples.count) / rate }

    init(rate: Double) { self.rate = rate }

    /// Hands it the next piece of sound, and gets a reading for each hundredth of a second that is complete.
    /// `loudness` is in decibels below full scale, and only of the middle, so that it shows short breaks.
    public mutating func hear(_ sound: some Collection<Float>) -> [(seconds: Double, pitch: Double?, loudness: Double)] {
        samples += sound
        let count = Int(Self.window * rate), step = Int(Self.step * rate)
        var readings: [(Double, Double?, Double)] = [], start = 0
        samples.withUnsafeBufferPointer { samples in
            while start + count <= samples.count {
                let middle = samples[(start + (count - step) / 2)..<(start + (count + step) / 2)], power = middle.reduce(0) { $0 + $1 * $1 } / Float(step)
                readings.append((time + Self.window / 2, Self.pitch(UnsafeBufferPointer(rebasing: samples[start..<(start + count)]), rate: rate), Double(10 * log10(power + 1e-10))))
                start += step
                time += Double(step) / rate
            }
        }
        samples.removeFirst(start)
        return readings
    }

    /// A MIDI note number with everything between the keys. Nil when there is no clear tone.
    static func pitch(_ x: UnsafeBufferPointer<Float>, rate: Double) -> Double? {
        var energy: Float = 0
        for sample in x { energy += sample * sample }
        guard (energy / Float(x.count)).squareRoot() > 0.004 else { return nil }

        let first = Int(rate / high), last = min(Int(rate / low), x.count / 2), width = x.count - last
        var difference = [Float](repeating: 1, count: last + 1), sum: Float = 0
        for lag in 1...last {
            var total: Float = 0
            for index in 0..<width {
                let gap = x[index] - x[index + lag]
                total += gap * gap
            }
            sum += total
            difference[lag] = sum > 0 ? total * Float(lag) / sum : 1
        }
        guard var lag = (first..<last).first(where: { difference[$0] < 0.16 }) else { return nil }
        while lag + 1 < last, difference[lag + 1] < difference[lag] { lag += 1 }
        let a = difference[lag - 1], b = difference[lag], c = difference[lag + 1], bend = 2 * (a - 2 * b + c)
        let period = Double(lag) + (bend == 0 ? 0 : Double((a - c) / bend))
        return 69 + 12 * log2(rate / period / 440)
    }
}
