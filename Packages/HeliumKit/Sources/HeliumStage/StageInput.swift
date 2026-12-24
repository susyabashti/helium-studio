import HeliumSong

/// What the stage is asked to show. The app changes it whenever it likes; the stage reads it before every picture.
public struct StageInput: Sendable {
    public var arrangement = Arrangement()
    /// Counts up when another song takes the place of this one. The old one then fades out behind it.
    public var take = 0
    public var muted: Set<Lane> = []
    /// Turn slowly in silence, instead of following the song's clock.
    public var isIdle = true
    /// How far the ring has been dragged so far, in degrees across and down.
    public var drag = SIMD2<Double>.zero
    public var isDragging = false
    /// For people who asked the system for less motion.
    public var isCalm = false
    /// How much brighter than white the display can go right now.
    public var headroom: Float = 1

    public init() {}
}
