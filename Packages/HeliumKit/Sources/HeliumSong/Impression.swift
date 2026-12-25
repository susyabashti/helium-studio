import Foundation

/// What somebody hears of a loop, in numbers.
public struct Impression: Hashable, Sendable {
    /// In LUFS, the measure of broadcasters and music services.
    public var loudness: Double
    /// In decibels: how much changes from one moment to the next, against how much there is.
    public var brightness: Double
    /// How far the hits stand out of the rest, in decibels.
    public var punch: Double
    /// How much of it differs between left and right. 0 is the same on both sides.
    public var width: Double
    /// The power in each of `bands` bands as the ear takes it, lowest first, moment by moment.
    private var bands: Int
    private var levels: [Float]

    public init(loudness: Double, brightness: Double, punch: Double, width: Double = 0, bands: Int = 0, levels: [Float] = []) {
        (self.loudness, self.brightness, self.punch, self.width, self.bands, self.levels) = (loudness, brightness, punch, width, bands, levels)
    }

    /// In decibels, one list for each moment.
    private var moments: [[Float]] {
        guard bands > 0 else { return [] }
        return stride(from: 0, to: levels.count - bands + 1, by: bands).map { at in levels[at..<at + bands].map { 10 * log10($0 + 1e-14) } }
    }

    /// How different it sounds from another one, in decibels: how far their bands are apart from moment to moment, and most of all the
    /// loud ones. What is far below the loudest band goes unheard.
    public func difference(from other: Impression) -> Double {
        let mine = moments, others = other.moments, loudest = (mine + others).lazy.flatMap(\.self).max() ?? 0
        var sum = 0.0, weights = 0.0
        for (a, b) in zip(mine, others) {
            let peak = max(a.max() ?? 0, b.max() ?? 0), floor = max(peak - 25, loudest - 40)
            guard peak > loudest - 30 else { continue }
            for (x, y) in zip(a, b) {
                let x = max(x, floor), y = max(y, floor), weight = Double(max(x, y) - floor)
                sum += Double(abs(x - y)) * weight
                weights += weight
            }
        }
        return weights > 0 ? sum / weights : 0
    }

    /// How far a track comes through in the whole song, in its best moments: how much of what is heard in its own bands is the track,
    /// in decibels. 0 is all of it. Nil if the track is silent.
    public func presence(in song: Impression) -> Double? {
        let mine = moments, loudest = mine.lazy.flatMap(\.self).max() ?? -140
        guard loudest > -120 else { return nil }
        let through = zip(mine, song.moments).compactMap { track, all -> Float? in
            guard let peak = track.max(), peak > loudest - 15 else { return nil }
            return zip(track, all).filter { $0.0 > peak - 12 }.map { $0 - $1 }.max()
        }.sorted()
        return through.isEmpty ? nil : Double(through[through.count * 85 / 100])
    }
}
