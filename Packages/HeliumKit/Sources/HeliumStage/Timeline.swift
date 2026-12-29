import Foundation
import HeliumSong
import HeliumStageTypes

/// The lanes of the timeline as they open and close, and how far the ring has straightened out into them.
struct Timeline {
    /// 0 is a ring, and 1 is a straight timeline.
    private(set) var flat: Float = 0
    private(set) var layout = TimelineLayout(in: CGSize(width: 1280, height: 800), shares: TimelineLayout.shares())
    private var size = CGSize(width: 1280, height: 800)

    /// How much of the height each lane has, how open it is, and which of its rows are in view.
    private var shares = TimelineLayout.shares().map(Spring.init)
    private var openness = Lane.allCases.map { _ in Spring(0) }
    /// The controls of an open voice stand at the bottom of its lane, and the line keeps clear of them.
    private var feet = Lane.allCases.map { _ in Spring(0) }
    private var lanes = TimelineLayout.lanes(for: [])
    private var views: [Lane: RowView] = [:]

    private struct RowView {
        var rows: NoteRows
        var middle, count: Spring

        init(_ rows: NoteRows) { (self.rows, middle, count) = (rows, Spring(rows.span.middle), Spring(rows.span.count)) }
        var span: NoteRows.Span { NoteRows.Span(middle: middle.value, count: count.value) }
    }

    /// How much of the world one point covers, once the timeline faces you.
    private var unit: Float { Float(Camera.seen(height: Pose.timeline.height) / size.height) }
    /// The length of the timeline in the world.
    var length: Float { Float(layout.frame.width) * unit }

    /// How far the strips reach from side to side when they are half unrolled, the lowest one the furthest.
    var widest: Double {
        let radius = 2 * Double(STAGE_RADIUS), turn = (.pi * Double(STAGE_RADIUS) + Double(length) / 2) / radius
        let lowest = (Double(Lane.drums.look.radius - STAGE_RADIUS) + (layout.lane(lanes.first ?? .drums).midY - size.height / 2) * Double(unit)) / 2
        return 2 * (radius + lowest) * sin(min(turn / 2, .pi / 2))
    }

    /// Without `seconds` it is there at once.
    mutating func move(to open: StageInput.OpenTrack?, lanes: [Lane], flat: Double, in size: CGSize, over seconds: Double?) {
        self.flat = Float(flat)
        (self.size, self.lanes) = (size, lanes)
        func move(_ spring: inout Spring, to goal: Double) {
            if let seconds { spring.move(to: goal, speed: TimelineLayout.speed, over: seconds) } else { spring = Spring(goal) }
        }
        for (index, share) in TimelineLayout.shares(of: lanes, open: open?.lane).enumerated() { move(&shares[index], to: share) }
        for lane in Lane.allCases {
            move(&openness[lane.place], to: open?.lane == lane && open?.rows != nil ? 1 : 0)
            move(&feet[lane.place], to: open?.lane == lane && open?.rows == nil ? 1 : 0)
        }
        if let open, let goal = open.rows {
            // A track that opens shows its own rows from the start. Later, the view glides to the ones that are added.
            var view = views[open.lane] ?? RowView(goal)
            if openness[open.lane.place].value < 0.02 { view = RowView(goal) }
            view.rows = goal
            move(&view.middle, to: goal.span.middle)
            move(&view.count, to: goal.span.count)
            views[open.lane] = view
        }
        layout = TimelineLayout(in: size, shares: shares.map(\.value))
    }

    /// How much of a lane's open self is to be seen.
    func openness(of lane: Lane) -> Float { min(max(Float(openness[lane.place].value), 0), 1) * flat }

    /// The rows of a lane, while there are any to be seen.
    func rows(of lane: Lane) -> NoteRows? { openness[lane.place].value > 0.001 ? views[lane]?.rows : nil }

    /// The row in the middle of a lane, and how high each one is, in points.
    func view(of lane: Lane) -> (middle: Double, row: Double) {
        guard let view = views[lane] else { return (0, 1) }
        return (view.span.middle, layout.rowHeight(view.span, in: lane))
    }

    /// How much smaller the notes on a lane are than usual, because others have more of the room.
    func squeeze(of lane: Lane) -> Float { min(0.35 + 0.65 * Float(layout.lane(lane).height / layout.frame.height) * Float(min(lanes.count, Lane.families.count)), 1) }

    /// The part of a lane's glass that the controls of an open voice take up.
    func foot(of lane: Lane) -> Float {
        let share = (TimelineLayout.foot / max(layout.lane(lane).height, 1) - (1 - TimelineLayout.glass) / 2) / TimelineLayout.glass
        return Float(min(max(feet[lane.place].value, 0), 1) * min(max(share, 0), 0.5)) * flat
    }

    /// Where a lane is, on the way from a ring with this radius to its place in the timeline.
    func place(_ look: LaneLook, on lane: Lane, radius: Float, thickness: Float) -> LanePlace {
        let frame = layout.lane(lane), height = Float(frame.height) * unit, open = min(max(Float(openness[lane.place].value), 0), 1)
        var place = LanePlace(look: look, flat: flat, offset: radius - STAGE_RADIUS, halfHeight: look.halfHeight, flatRow: look.flatRow * height, thickness: thickness)
        place.offset += (Float(frame.midY - size.height / 2) * unit - place.offset) * flat
        place.halfHeight += (height * Float(TimelineLayout.glass) / 2 - place.halfHeight) * flat
        place.squeeze = squeeze(of: lane)
        if open > 0, let view = views[lane] {
            place.open = LanePlace.Open(way: open, rows: view.rows, middle: Float(view.span.middle), row: Float(layout.rowHeight(view.span, in: lane)) * unit)
        }
        return place
    }
}

/// Where the glass and the notes of one lane are.
struct LanePlace {
    var look: LaneLook
    let flat: Float
    /// How far from the middle of the strips, and half of the height of its glass.
    var offset, halfHeight: Float
    /// The height of a row in the timeline, while the lane is closed.
    let flatRow: Float
    /// How thick things are on the ring. With many rings they are smaller.
    let thickness: Float
    /// How much smaller the notes are while another lane is open.
    var squeeze: Float = 1
    /// The part at the bottom that a voice keeps clear of.
    var foot: Float = 0
    var open: Open?

    struct Open {
        var way: Float
        var rows: NoteRows
        var middle, row: Float
    }

    /// How high up the strip to draw a note.
    func height(of note: Note) -> Float {
        height(look.height(of: note), row: open.map { Float($0.rows.row(of: note)) })
    }

    func height(of pitch: Double) -> Float {
        height(look.height(of: pitch), row: open?.rows.hasLengths == true ? Float(pitch) : nil)
    }

    private func height(_ bent: Float, row: Float?) -> Float {
        guard flat > 0 else { return bent }
        var straight = bent / look.rowHeight * flatRow
        if let open, let row { straight += ((row + 0.5 - open.middle) * open.row - straight) * open.way }
        straight += (halfHeight - straight) * foot
        return bent + (straight - bent) * flat
    }

    /// How thick to draw something that is this thick on the ring. In an open lane it has to fit its row.
    func radius(_ radius: Float) -> Float {
        var straight = radius * 1.25 * squeeze
        if let open { straight += (min(straight, open.row * 0.42) - straight) * open.way }
        return radius * thickness + (straight - radius * thickness) * flat
    }

    /// How thick a sound file is at its loudest. In the timeline there is room to see how it swells.
    var swell: Float { 0.015 * thickness + (halfHeight * (1 - foot) * 0.8 - 0.015 * thickness) * flat }
}
