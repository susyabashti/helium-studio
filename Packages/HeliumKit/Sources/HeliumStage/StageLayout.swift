import CoreGraphics
import HeliumSong

/// Where things are in the window. The stage draws them there, and the controls on top of it are put in the same place.
/// Everything is in points from the top left corner.
public enum StageLayout {
    /// The room for the words somebody says. The ring stands up around them, and every other look opens or makes way.
    public static func words(in size: CGSize, onWall isOnWall: Bool = false, look: Look = .ring) -> CGRect {
        if let room = look.words(in: SIMD2(size.width, size.height), onWall: isOnWall) {
            return CGRect(x: room.middle.x - room.radius, y: room.middle.y - room.radius * 0.893, width: room.radius * 2, height: room.radius * 1.786)
        }
        let pose = Pose.standing
        var camera = pose.camera
        if isOnWall { camera.hang(by: 1) }
        let seen = max(camera.height, camera.width * size.height / size.width), radius = 0.635 * size.height / seen
        let middle = CGPoint(x: size.width / 2, y: size.height * (0.5 - (pose.lift - pose.aim) / seen - camera.rise))
        return CGRect(x: middle.x - radius * 0.84, y: middle.y - radius * 0.75, width: radius * 1.68, height: radius * 1.5)
    }

    /// Wide windows have room for the list of steps next to the timeline.
    public static func hasRoomForSteps(in size: CGSize) -> Bool { size.width > 1080 }
}

/// The timeline: one lane above the other, the drums at the bottom, with room for their names on the left.
public struct TimelineLayout: Equatable, Sendable {
    /// All of the lanes together.
    public let frame: CGRect
    let size: CGSize
    /// The beats of the section that there is to see. A long one doesn't fit all at once.
    public private(set) var window: SongSheet.Window
    /// How much of the height is below each lane, by its place. The last number is what is below the top.
    private let floors: [Double]

    /// `shares` says how much of the height each lane has.
    public init(in size: CGSize, shares: [Double], window: SongSheet.Window = SongSheet.Window(start: 0, span: Song.beats)) {
        let isLow = size.height < 560, isNarrow = size.width <= 660
        let left: CGFloat = isNarrow ? 150 : size.width < 900 ? 196 : 226, right: CGFloat = StageLayout.hasRoomForSteps(in: size) ? 326 : isNarrow ? 12 : 24
        let top: CGFloat = isLow ? 134 : 160, bottom: CGFloat = isLow ? 88 : 106
        frame = CGRect(x: left, y: top, width: max(size.width - left - right, 120), height: max(size.height - top - bottom, 70))
        (self.size, self.window) = (size, window)
        floors = shares.reduce(into: [0]) { $0.append($0.last! + $1) }
    }

    /// The same, with other beats of the section.
    public func showing(_ window: SongSheet.Window) -> TimelineLayout {
        var layout = self
        layout.window = window
        return layout
    }

    /// The song from start to end, and below that the bars of the section that plays. Both are over the lanes.
    public var strip: CGRect {
        let isLow = size.height < 560
        return CGRect(x: frame.minX, y: frame.minY - (isLow ? 84 : 92), width: frame.width, height: isLow ? 30 : 38)
    }
    public var ruler: CGRect { CGRect(x: frame.minX, y: frame.minY - 46, width: frame.width, height: 30) }

    /// The lanes there is room for. Without any tracks these are the usual ones, without a voice.
    public static func lanes(for tracks: some Collection<Lane>) -> [Lane] { Lane.needed(for: tracks, usual: Lane.band) }

    /// An open track takes more than half of the room, and the others make way for it. The more there are, the more they keep.
    public static func shares(of lanes: [Lane] = lanes(for: []), open: Lane? = nil) -> [Double] {
        let lanes = Set(lanes + (open.map { [$0] } ?? [])), wide = min(max(1 - 0.026 * Double(lanes.count - 1), 0.4), 0.56)
        return Lane.allCases.map { !lanes.contains($0) ? 0 : open == nil ? 1 / Double(lanes.count) : $0 == open ? wide : (1 - wide) / Double(lanes.count - 1) }
    }

    /// How fast a lane opens: the speed of a spring that comes to rest without swinging. Whatever moves along with the
    /// lanes has to use the same one.
    public static let speed = 7.0

    public func lane(_ lane: Lane) -> CGRect {
        let below = floors[lane.place] * frame.height, height = (floors[lane.place + 1] - floors[lane.place]) * frame.height
        return CGRect(x: frame.minX, y: frame.maxY - below - height, width: frame.width, height: height)
    }

    /// All the lanes there are, the highest one first.
    var rows: [(lane: Lane, frame: CGRect)] {
        Lane.allCases.map { ($0, lane($0)) }.filter { $0.frame.height > 0.5 }.sorted { $0.frame.minY < $1.frame.minY }
    }

    public func x(of beat: Double) -> CGFloat { window.x(of: beat, in: frame) }
    public func beat(at x: CGFloat) -> Double { window.beat(at: x, in: frame) }
    public func width(of beats: Double) -> CGFloat { beats / window.span * frame.width }
    public func beats(in width: CGFloat) -> Double { width / frame.width * window.span }

    /// The part of a lane that is glass, and the part of that glass that has rows.
    static let glass = 0.80, rows = 0.95

    /// How much of an open voice's lane its controls take up, in points from the bottom.
    public static let foot: CGFloat = 54

    public func rowHeight(_ rows: NoteRows.Span, in lane: Lane) -> CGFloat { Self.rowHeight(rows, in: self.lane(lane).height) }
    public static func rowHeight(_ rows: NoteRows.Span, in height: CGFloat) -> CGFloat { height * glass * Self.rows / rows.count }

    /// The middle of a row.
    public func y(ofRow row: Double, _ rows: NoteRows.Span, in lane: Lane) -> CGFloat {
        self.lane(lane).midY - (row + 0.5 - rows.middle) * rowHeight(rows, in: lane)
    }

    public func row(at y: CGFloat, _ rows: NoteRows.Span, in lane: Lane) -> Double {
        (self.lane(lane).midY - y) / rowHeight(rows, in: lane) + rows.middle - 0.5
    }
}

/// The rows of an open track, the lowest first: one for each semitone, or one for each sound of a drum kit.
public struct NoteRows: Hashable, Sendable {
    private enum Kind: Hashable { case pitches, drums, single }

    private var kind = Kind.pitches
    /// Rows of pitches have the number of their pitch. Others count from 0.
    public private(set) var range = 0..<1

    /// Every row there could be.
    public var limits: Range<Int> { kind == .pitches ? 0..<128 : range }

    /// What part of all the rows there could be is in view.
    public struct Span: Hashable, Sendable {
        public var middle, count: Double

        public init(middle: Double, count: Double) { (self.middle, self.count) = (middle, count) }
    }

    public var span: Span { Span(middle: Double(range.lowerBound + range.upperBound) / 2, count: Double(range.count)) }

    /// The deep sounds at the bottom, like the pitches.
    private static let kit: [Drum] = [.kick, .tom, .snare, .clap, .rim, .cowbell, .hat, .openHat, .crash]
    /// Two octaves, so that there is always somewhere to go.
    private static let least = 25

    public init(for track: Track, on lane: Lane) {
        if track.instrument.isKit {
            (kind, range) = (.drums, Self.kit.indices)
        } else if track.instrument.isPercussion {
            kind = .single
        } else {
            let pitches = track.notes.map(\.pitch), usual = Int(lane.look.middle)
            show(from: pitches.min() ?? usual, to: pitches.max() ?? usual)
        }
    }

    private mutating func show(from low: Int, to high: Int) {
        let count = min(max(high - low + 5, Self.least), 128), first = min(max((low + high - count + 1) / 2, 0), 128 - count)
        range = first..<first + count
    }

    /// With more rows, if some of the notes are above or below the ones there are.
    public func holding(_ notes: [Note]) -> NoteRows {
        guard kind == .pitches, let low = notes.map(\.pitch).min(), let high = notes.map(\.pitch).max(), !range.contains(low) || !range.contains(high) else { return self }
        var more = self
        more.show(from: min(low, range.lowerBound + 2), to: max(high, range.upperBound - 3))
        return more
    }

    public func row(of note: Note) -> Int {
        switch kind {
        case .pitches: note.pitch
        case .drums: Self.kit.firstIndex { $0 == note.drum } ?? 0
        case .single: 0
        }
    }

    /// The same note on another row.
    public func moved(_ note: Note, to row: Int) -> Note {
        var note = note
        switch kind {
        case .pitches: (note.pitch, note.row) = (min(max(row, 0), 127), nil)
        case .drums:
            let drum = Self.kit[min(max(row, 0), Self.kit.count - 1)]
            note = Note(drum, beat: note.beat, length: drum.length, velocity: note.velocity)
        case .single: break
        }
        return note
    }

    /// A new note, as this instrument would play it.
    public func note(on row: Int, at beat: Double, length: Double, velocity: Double = 0.85) -> Note {
        let short = Note(beat: beat, length: 0.07, pitch: 54, velocity: velocity, row: 0)
        return kind == .single ? short : moved(Note(beat: beat, length: length, pitch: 0, velocity: velocity), to: row)
    }

    /// Whether notes can be made longer. A drum rings for as long as it does.
    public var hasLengths: Bool { kind == .pitches }

    /// What to call a row, if it is worth a name: every drum, and every C.
    public func name(of row: Int) -> String? {
        switch kind {
        case .pitches: row % 12 == 0 ? Pitch.name(row) : nil
        case .drums: Self.kit[row].name.prefix(1).uppercased() + Self.kit[row].name.dropFirst()
        case .single: nil
        }
    }

    /// The black keys of a piano.
    public func isDark(_ row: Int) -> Bool { kind == .pitches && [1, 3, 6, 8, 10].contains(row % 12) }
}
