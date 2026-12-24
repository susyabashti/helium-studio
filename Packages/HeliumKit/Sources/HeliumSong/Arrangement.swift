/// Which track plays in each lane, and when. The sound and the picture both read this, so they always agree.
public struct Arrangement: Hashable, Sendable {
    public struct Part: Hashable, Sendable {
        public var lane: Lane
        public var track: Track
        /// Beats since the song started. `to` is not included.
        public var from: Double
        public var to: Double
    }

    public private(set) var parts: [Part] = []

    public init() {}

    /// The whole song, playing for as long as anyone can remember.
    public init(always song: [Lane: Track]) {
        parts = song.map { Part(lane: $0.key, track: $0.value, from: -.infinity, to: .infinity) }
    }

    /// Steps that arrive one after another, `spacing` beats apart.
    public init(steps: [Step], from start: Double, spacing: Double) {
        for (index, step) in steps.enumerated() {
            change(to: Song.fold(steps.prefix(index + 1)), at: start + Double(index) * spacing)
        }
    }

    /// From `beat` on, play this song instead. Tracks that stay the same carry on untouched.
    public mutating func change(to song: [Lane: Track], at beat: Double) {
        parts.removeAll { $0.from >= beat }
        for lane in Lane.allCases {
            let playing = parts.lastIndex { $0.lane == lane && $0.to > beat }
            if let playing {
                if parts[playing].track == song[lane] {
                    parts[playing].to = .infinity
                    continue
                }
                parts[playing].to = beat
            }
            if let track = song[lane] {
                parts.append(Part(lane: lane, track: track, from: beat, to: .infinity))
            }
        }
    }

    /// The tracks heard at one moment.
    public func song(at beat: Double) -> [Lane: Track] {
        parts.reduce(into: [:]) { if $1.from <= beat, beat < $1.to { $0[$1.lane] = $1.track } }
    }

    /// The next bar line that is at least `ahead` beats away.
    public static func nextBar(after beat: Double, ahead: Double = 0.6) -> Double {
        ((beat + ahead) / Song.beatsPerBar).rounded(.up) * Song.beatsPerBar
    }
}
