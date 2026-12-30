import HeliumSong
import HeliumStageTypes
import simd

/// The way from a look to the timeline, and back.
///
/// The ring straightens out. Every other look becomes the timeline in a way of its own, and the ring is never to be seen there: it lies
/// flat from the start, and all that comes of it are the lanes. There is one movement for both directions, so whoever turns round
/// halfway goes back the same way.
struct Passage {
    /// The look at one end of it. There is none while nobody is on the way.
    private(set) var look: Look?
    /// This runs evenly from one end to the other, and the spring behind it takes away the corners. So both directions feel the same.
    private var run = 0.0, spring = Spring(0)

    /// 0 is the look, and 1 the timeline.
    var way: Double { min(max(spring.value, 0), 1) }
    var isUnderWay: Bool { look != nil }
    /// Which way it went last.
    private(set) var goesToTimeline = false

    /// How long that takes, in seconds, and how fast the spring follows.
    private static let length = 0.9, speed = 15.0
    /// With less motion asked for, one picture dissolves into the other in this time.
    private static let dissolves = 0.5

    init() {}

    /// Somebody leaves this look, or the timeline for it.
    init(_ look: Look, fromTimeline: Bool) { (self.look, run, spring, goesToTimeline) = (look, fromTimeline ? 1 : 0, Spring(fromTimeline ? 1 : 0), !fromTimeline) }

    /// Goes on for a moment. Answers whether it has arrived.
    mutating func move(toTimeline: Bool, over seconds: Double, isCalm: Bool) -> Bool {
        let goal = toTimeline ? 1.0 : 0, step = seconds / (isCalm ? Self.dissolves : Self.length)
        goesToTimeline = toTimeline
        run = toTimeline ? min(run + step, 1) : max(run - step, 0)
        if isCalm { spring = Spring(run) } else { spring.move(to: run, speed: Self.speed, over: seconds) }
        return abs(spring.value - goal) < 0.0015 && abs(spring.velocity) < 0.03
    }
}

// MARK: - For the last step of a picture

extension StagePassage {
    /// `size` is in pixels, like everything in the picture of a look. All that comes from here is in points.
    init(_ layer: StageFrame.Layer, way: Double, layout: TimelineLayout, size: SIMD2<Double>) {
        self.init()
        let scale = size.y / Double(layout.size.height), pixel = Float(1 / scale), frame = layout.frame
        (self.way, self.pixel, self.size) = (Float(way), pixel, SIMD2<Float>(size / scale))
        (lanesMiddle, lanesReach) = ([Float(frame.midX), Float(frame.midY)], [Float(frame.width / 2), Float(frame.height / 2)])
        (middle, reach) = (self.size / 2, self.size / 4)

        var cells: [SIMD4<Float>] = []
        switch layer.picture {
        case .ring, .sheet: break
        case .orb(let picture):
            (look, middle, reach) = (Int32(PassageOrb), picture.uniforms.middle * pixel, picture.uniforms.radius * pixel)
        case .aurora(let picture):
            look = Int32(PassageAurora)
            // How far the curtain is open, seen from where somebody stands.
            reach.x = max(picture.uniforms.open, 0) / (length(picture.uniforms.eye) * picture.uniforms.lens.x) * self.size.x / 2
        case .bloom: look = Int32(PassageBloom)
        case .pixel(let picture):
            let disc = picture.uniforms.disc.1, one = picture.uniforms
            (look, square, corner) = (Int32(PassagePixel), one.cell * pixel, [one.corner * pixel, 0])
            middle = [self.size.x / 2 + disc.x * self.size.y, self.size.y * (1 - one.middle.y * one.pixel.y - disc.y)]
        case .cell(let picture):
            let one = picture.uniforms, all = [one.cells.0, one.cells.1, one.cells.2, one.cells.3].filter { $0.radius > 0 }
            look = Int32(PassageCell)
            cells = all.map { cell in SIMD4(lowHalf: (one.middle + cell.middle * SIMD2(1, -1) * one.unit) * pixel, highHalf: [cell.radius * one.unit.y * pixel, 0]) }.sorted { $0.y < $1.y }
        case .dream(let picture):
            let one = picture.uniforms
            (look, middle, square) = (Int32(PassageDream), one.middle * pixel, one.square * pixel)
            reach = one.radius * pixel * (1 - exp2(-one.open))
        }

        // The highest lane first, so that none has to cross another one.
        let rows = layout.rows
        cellCount = fill(&self.cells, with: cells)
        var lanes: [SIMD4<Float>] = [], strips: [SIMD4<Float>] = []
        for (index, row) in rows.enumerated() {
            let number = cells.isEmpty ? 0 : index * cells.count / rows.count
            var lane = SIMD4<Float>(Float(row.frame.midY), Float(row.frame.height / 2), Float(number), 0)
            if !cells.isEmpty {
                // Those in the middle go first, and every one of them goes up or down before it gets long.
                let late = 0.16 * abs((Double(index) + 0.5) / Double(rows.count) * 2 - 1), go = min(max((way - late) / 0.84, 0), 1)
                let cell = cells[number], small = SIMD2<Float>(cell.z, cell.z), goes = SIMD2<Float>(Float(smooth(0.14, 1, go)), Float(smooth(0, 0.80, go)))
                let goal = SIMD2<Float>(lanesMiddle.x, lane.x), size = SIMD2<Float>(lanesReach.x, lane.y * 0.84)
                let middle = cell.lowHalf + (goal - cell.lowHalf) * goes, reach = small + (size - small) * goes
                lane.w = min(min(reach.x, reach.y), Float(mix(Double(cell.z), 8, smooth(0.2, 1, go))))
                strips.append(SIMD4(lowHalf: middle, highHalf: reach))
            }
            lanes.append(lane)
        }
        laneCount = fill(&self.lanes, with: lanes)
        _ = fill(&self.strips, with: strips)
    }
}
