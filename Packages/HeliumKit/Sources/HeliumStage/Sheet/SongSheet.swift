import CoreGraphics
import Foundation
import HeliumSong

/// The whole song, or a part of it, laid out from left to right: every block on its track.
public struct SongSheet: Sendable {
    public var sheet: Sheet
    /// How each track sounds, for its light and its rows.
    public var tracks: [Lane: Track]
    /// What voices sing along to in each part.
    public var harmonies: [Harmony]
    /// Which beats are to be seen. Read for every picture, from the drawing thread.
    public var window: @Sendable () -> Window
    /// The blocks that somebody has picked, and the one under the pointer.
    public var picked: Set<Sheet.Spot> = [], touched: Sheet.Spot?
    /// Somebody is moving things around right now.
    public var isHeld = false
    /// Nobody has made a song of it yet. This is what it could become, behind what there is.
    public var idea: Sheet?

    public init(_ form: SongForm, window: @escaping @Sendable () -> Window) {
        self.init(Sheet(form), form, window: window)
    }

    /// The same song, while somebody moves things around in it.
    public init(_ sheet: Sheet, _ form: SongForm, window: @escaping @Sendable () -> Window) {
        self.sheet = sheet
        self.window = window
        tracks = form.sections.reduce(into: [:]) { tracks, section in tracks.merge(section.loop.tracks) { $0.hasContent ? $0 : $1 } }
        harmonies = form.order.indices.map { form.section(in: $0).loop.harmony }
    }

    /// From one beat to another.
    public struct Window: Hashable, Sendable {
        public var start, span: Double

        public init(start: Double, span: Double) { (self.start, self.span) = (start, span) }

        public var end: Double { start + span }
        public func x(of beat: Double, in frame: CGRect) -> CGFloat { frame.minX + (beat - start) / span * frame.width }
        public func beat(at x: CGFloat, in frame: CGRect) -> Double { start + (x - frame.minX) / frame.width * span }

        /// It opens or closes at an even pace, however much wider the other one is.
        public func moved(toward other: Window, by way: Double) -> Window {
            let wider = other.span / span, way = abs(wider - 1) < 0.01 ? way : (pow(wider, way) - 1) / (wider - 1)
            let start = start + (other.start - start) * way, end = end + (other.end - end) * way
            return Window(start: start, span: max(end - start, 0.01))
        }
    }

    /// A window on its way to another one. Where it is follows from the time alone, so the picture and the controls on top of it
    /// always agree.
    public struct Glide: Hashable, Sendable {
        public private(set) var from: Window, to: Window
        private var began: TimeInterval

        /// It has been there all along.
        public init(_ window: Window) { (from, to, began) = (window, window, -.infinity) }

        /// Goes somewhere else, from where it is at that time.
        public mutating func move(to window: Window, at time: TimeInterval) {
            guard window != to else { return }
            (from, to, began) = (self.window(at: time), window, time)
        }

        public func window(at time: TimeInterval) -> Window {
            guard began.isFinite else { return to }
            let pace = Self.speed * max(time - began, 0)
            return pace > 14 ? to : from.moved(toward: to, by: 1 - (1 + pace) * exp(-pace))
        }

        public func isMoving(at time: TimeInterval) -> Bool { began.isFinite && Self.speed * (time - began) < 14 }

        private static let speed = 9.0
    }
}
