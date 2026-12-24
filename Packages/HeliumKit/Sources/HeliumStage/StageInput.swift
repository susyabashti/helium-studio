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
    /// Who has the floor.
    public var attention = Attention.music
    /// How loud the person is right now, from 0 to 1. Read for every picture, from the drawing thread.
    public var voice: @Sendable () -> Double = { 0 }
    /// For people who asked the system for less motion.
    public var isCalm = false
    /// How much brighter than white the display can go right now.
    public var headroom: Float = 1

    public init() {}

    public enum Attention: Equatable, Sendable {
        case music
        /// Somebody talks. The ring stands up around their words, and a circle of light moves with their voice.
        case voice
        /// The agent works. A light runs around the track it is about to change, once that is known.
        case agent(Lane?)
    }
}
