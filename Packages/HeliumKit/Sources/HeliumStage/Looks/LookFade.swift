import HeliumSong

/// One look gives way to another. There are never more than two at once, because each of them costs as much as the whole stage.
struct LookFade {
    private(set) var from = Look.ring, to = Look.ring
    private var way = 1.0

    /// How long it takes, in seconds. With another look already waiting, it hurries.
    private static let length = 0.9, hurry = 0.35

    init(_ look: Look) { (from, to) = (look, look) }

    mutating func move(to goal: Look, over seconds: Double, inHaste: Bool = false) {
        if goal != to {
            if goal == from {
                (from, to, way) = (to, from, 1 - way)                           // back to where it came from
            } else if way >= 1 {
                (from, to, way) = (to, goal, 0)
            }
        }
        way = min(way + seconds / (goal == to && !inHaste ? Self.length : Self.hurry), 1)
        if way >= 1 { from = to }
    }

    /// The looks that are to be seen, and how much of each.
    var shares: [(look: Look, share: Double)] {
        guard way < 1 else { return [(to, 1)] }
        let share = way * way * (3 - 2 * way)
        return [(from, 1 - share), (to, share)]
    }

    func shows(_ look: Look) -> Bool { look == to || look == from && way < 1 }
}
