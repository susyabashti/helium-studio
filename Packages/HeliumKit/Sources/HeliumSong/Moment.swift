/// Where a song is at one instant.
public struct Moment: Hashable, Sendable {
    /// Beats since the song started. Negative while counting in.
    public var beat: Double
    public var beatsPerSecond: Double
    public var isPlaying: Bool

    public init(beat: Double, beatsPerSecond: Double = Song.defaultTempo / 60, isPlaying: Bool) {
        self.beat = beat
        self.beatsPerSecond = beatsPerSecond
        self.isPlaying = isPlaying
    }
}
