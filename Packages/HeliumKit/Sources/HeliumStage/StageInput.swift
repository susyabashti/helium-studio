import HeliumSong

/// What the stage is asked to show. The app changes it whenever it likes; the stage reads it before every picture.
public struct StageInput: Sendable {
    public var arrangement = Arrangement()
    /// Counts up when another song takes the place of this one. The old one then fades out behind it.
    public var take = 0
    public var muted: Set<Lane> = []
    /// Turn slowly in silence, instead of following the song's clock.
    public var isIdle = true
    /// How the song is laid out.
    public var view = View.ring
    /// How it is drawn. The timeline is the ring, straightened out, whichever look there was before.
    public var look = Look.ring
    /// The song from start to end, in the place of the sixteen beats that the straight ring has room for.
    public var sheet: SongSheet?
    /// A sound that somebody works on. It is all there is to see then.
    public var sound: SoundSketch?
    /// The track that is open in the timeline.
    public var open: OpenTrack?
    /// The lanes that the timeline has room for.
    public var lanes = TimelineLayout.lanes(for: [])
    /// What was sung in the recordings that the song uses, and what there is to know about its sound files.
    public var takes: [Take.ID: Hum] = [:]
    public var audio: [Audio.ID: Audio] = [:]
    /// Where the picture hangs, if it is on a wall. Otherwise it fills the view.
    public var wall: Corners?
    /// There is a room to be seen around it, which is lit by the picture.
    public var hasRoom = false
    /// How bright the picture is, and how much it moves with the music. 1 is as designed.
    public var brightness = 1.0, motion = 1.0
    /// How far the ring has been dragged so far, in degrees across and down.
    public var drag = SIMD2<Double>.zero
    public var isDragging = false
    /// The last time somebody pressed the picture.
    public var press = Press()
    /// Who has the floor.
    public var attention = Attention.music
    /// Somebody who hums along, or did a moment ago.
    public var singer: Singer?
    /// How loud the person is right now, from 0 to 1. Read for every picture, from the drawing thread.
    public var voice: @Sendable () -> Double = { 0 }
    /// For people who asked the system for less motion.
    public var isCalm = false
    /// How much brighter than white the display can go right now.
    public var headroom: Float = 1
    /// Pixels in one point.
    public var scale = 1.0

    public init() {}

    public struct Press: Equatable, Sendable {
        /// Counts up with every press.
        public var count = 0
        /// Where in the picture that was, from 0 to 1 across and down.
        public var place = SIMD2<Double>.zero

        public init() {}
    }

    public enum View: Equatable, Sendable {
        /// The song turns around in front of you.
        case ring
        /// The same strips of glass, straightened out and facing you. The needle moves, and the notes stay where they are.
        case timeline
    }

    /// Its lane is taller than the others. Without rows it only grows, and with them every note sits on the row of its pitch.
    public struct OpenTrack: Equatable, Sendable {
        public var lane: Lane
        public var rows: NoteRows?

        public init(lane: Lane, rows: NoteRows? = nil) { (self.lane, self.rows) = (lane, rows) }
    }

    public enum Attention: Equatable, Sendable {
        case music
        /// Somebody talks. The ring stands up around their words, and a circle of light moves with their voice.
        case voice
        /// Somebody hums a line. The camera comes closer, and the glass they sing on grows so that their voice is easy to see.
        case hum
        /// The agent works. A light runs around the track it is about to change, once that is known.
        case agent(Lane?)
    }

    /// Their voice is drawn in white, just as it was sung. Once there are notes on its track, it settles onto them.
    public struct Singer: Sendable {
        public var hum: LiveHum
        public var lane: Lane
        /// The beat of the song they come in on. They sing for one loop from there.
        public var from: Double
        /// What they sing is moved by whole octaves to be close to this pitch.
        public var middle: Double

        public init(hum: LiveHum, lane: Lane, from: Double, middle: Double) {
            self.hum = hum
            self.lane = lane
            self.from = from
            self.middle = middle
        }
    }
}
