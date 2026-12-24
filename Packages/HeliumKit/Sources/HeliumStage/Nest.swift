import Foundation
import HeliumSong

/// Where every ring lies inside the others.
///
/// Each family has a place of its own, also while nobody plays there. When more tracks than that want to be seen, the rings move
/// closer together, and what is on them gets a little smaller.
struct Nest {
    /// The outermost first. Those that lie next to each other light each other up.
    private(set) var lanes = Lane.families
    private var radii = Lane.allCases.map { Spring(Double($0.look.radius)) }
    /// How much room a ring has, compared to when there is one of each family.
    private var room = Spring(1)

    /// Without `seconds` everything is in its place at once.
    mutating func hold(_ tracks: Set<Lane>, over seconds: Double?) {
        let old = lanes
        lanes = Lane.needed(for: tracks, usual: Lane.families)
        let step = Double(Lane.families.count - 1) / Double(lanes.count - 1)
        for (index, lane) in lanes.enumerated() {
            let place = Double(index) * step, outer = min(Int(place), Lane.families.count - 2), from = Double(Lane.families[outer].look.radius), to = Double(Lane.families[outer + 1].look.radius)
            let goal = from + (to - from) * (place - Double(outer))
            if let seconds, old.contains(lane) { radii[lane.place].move(to: goal, speed: 4, over: seconds) } else { radii[lane.place] = Spring(goal) }
        }
        if let seconds { room.move(to: step, speed: 4, over: seconds) } else { room = Spring(step) }
    }

    func index(of lane: Lane) -> Int { lanes.firstIndex(of: lane) ?? max(lanes.count { $0.place < lane.place } - 1, 0) }

    /// How a lane looks in here.
    func look(_ look: LaneLook, on lane: Lane) -> LaneLook {
        var look = look
        let size = Float(pow(room.value, 0.85))
        look.radius = Float(radii[lane.place].value)
        look.halfHeight *= size
        look.rowHeight *= size
        return look
    }

    /// How thick the glass is, and the notes and lines in it.
    var thickness: Float { Float(pow(room.value, 0.7)) }

    /// How far it is to the middle from the innermost of these.
    func innermost(of lanes: some Sequence<Lane>) -> Double { lanes.map { radii[$0.place].value }.min() ?? 1 }
}
