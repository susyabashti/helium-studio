import Foundation
import HeliumDSP
import HeliumSong

/// How loud a sound file is, moment by moment and as a whole.
struct Meter {
    var loudness: Data
    /// In decibels.
    var gain: Double

    init(left: [Float], right: [Float], rate: Double) {
        let count = min(left.count, right.count), moments = Int((Double(count) / rate * Audio.loudnessRate).rounded(.up))
        let power = left.withUnsafeBufferPointer { left in
            right.withUnsafeBufferPointer { right in
                (0..<moments).map { moment -> Double in
                    let from = Int(Double(moment) * rate / Audio.loudnessRate), to = min(Int(Double(moment + 1) * rate / Audio.loudnessRate), count)
                    var sum: Float = 0
                    for index in from..<max(to, from) { sum += left[index] * left[index] + right[index] * right[index] }
                    return Double(sum) / Double(max(to - from, 1))
                }
            }
        }
        // 48 decibels lie between the loudest moment and what counts as nothing at all.
        let most = power.max() ?? 0
        loudness = Data(power.map { most < 1e-9 ? 0 : UInt8(min(max((10 * log10($0 / most + 1e-9) + 48) / 48, 0), 1) * 255) })
        gain = most < 1e-9 ? 0 : 20 * log10(Double(helium_sound_gain(left, right, Int32(count), rate)))
    }
}

/// How fast a piece of music goes, and where its bars begin.
struct Pulse: Equatable {
    /// Beats per minute.
    var tempo: Double
    /// Where a bar begins, in seconds: the first one in the file.
    var bar: Double

    /// Follows from the moments at which somebody heard a beat, and those that began a bar. `tempo` is what the file says about
    /// itself, and that is trusted more. Nil if the music doesn't keep time, or keeps another.
    ///
    /// A few beats can be heard in anything, even in somebody who talks. They only count in a loop, which is just as long as its
    /// bars, so `seconds` is how long the file is.
    init?(beats: [Double], bars: [Double], tempo known: Double? = nil, seconds: Double? = nil) {
        let steps = zip(beats.dropFirst(), beats).map(-).filter { $0 > 0.05 }.sorted()
        guard beats.count > 3, steps.count > 2 else { return nil }
        // Number the beats, over any that nobody heard.
        var length = steps[steps.count / 2], numbers = [0.0]
        for (next, last) in zip(beats.dropFirst(), beats) { numbers.append(numbers.last! + ((next - last) / length).rounded()) }

        // The line that goes through most of them. Those that are far from it were heard wrong.
        var heard = Array(zip(numbers, beats)), start = 0.0
        for _ in 0..<4 {
            let count = Double(heard.count), x = heard.reduce(0) { $0 + $1.0 } / count, y = heard.reduce(0) { $0 + $1.1 } / count
            let wide = heard.reduce(0) { $0 + ($1.0 - x) * ($1.0 - x) }
            guard wide > 0 else { return nil }
            length = heard.reduce(0) { $0 + ($1.0 - x) * ($1.1 - y) } / wide
            start = y - x * length
            let near = zip(numbers, beats).filter { abs($0 * length + start - $1) < length * 0.12 }
            guard length > 0.05, near.count > beats.count * 6 / 10, near.count > 3 else { return nil }
            heard = near
        }

        // Most music is made at a whole number of beats a minute, and the files that say how fast they are know best.
        let measured = 60 / length, whole = (measured * 2).rounded() / 2, said = known.flatMap { known in [known / 2, known, known * 2].first { abs($0 / measured - 1) < 0.01 } }
        guard known == nil || said != nil else { return nil }
        let exact = said ?? (abs(whole - measured) < max(0.05, 6 / heard.last!.1) ? whole : measured), middle = heard[heard.count / 2]
        if known == nil, let seconds, beats.count < 12 {
            let bars = seconds * exact / 240
            guard bars > 0.5, abs(bars - bars.rounded()) * 240 / exact < 0.1 else { return nil }
        }
        tempo = known ?? exact
        length = 60 / exact
        start = heard.reduce(0) { $0 + $1.1 - ($1.0 - middle.0) * length } / Double(heard.count) - middle.0 * length

        // Of the four beats of a bar, the one that most bars began on.
        var votes = [0, 0, 0, 0]
        for bar in bars { votes[Int((((bar - start) / length).rounded() + 4e6).truncatingRemainder(dividingBy: 4))] += 1 }
        let first = start + Double(votes.firstIndex(of: votes.max()!)!) * length, whole4 = 4 * length
        bar = first - ((first + 0.03) / whole4).rounded(.down) * whole4
    }
}
