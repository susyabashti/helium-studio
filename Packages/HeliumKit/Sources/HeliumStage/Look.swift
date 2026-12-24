/// How the song is drawn. Everything else about the studio is the same in all of them.
public enum Look: String, CaseIterable, Identifiable, Codable, Sendable {
    /// The first one, and the only one that can straighten out into the timeline.
    case ring
    case orb, aurora, bloom, cell, pixel, dream

    public var id: Self { self }

    public var name: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    /// What the song is in it.
    public var about: String {
        switch self {
        case .ring: "A ring of glass. Every track is a strip, and every note is light inside it."
        case .orb: "A drop of liquid glass. Every track is a lamp around it, and the beat moves its surface."
        case .aurora: "A curtain of light over black water. Low notes glow at the hem, high notes at the top."
        case .bloom: "A flower woven from light. Every chord has its own shape, and grows from the heart."
        case .cell: "A body that divides. Every chord splits into its notes, and the piano turns them."
        case .pixel: "A sky in pixel art. Four bars are one day, and every chord is another light."
        case .dream: "One drop divides forever, into cells, into dots, into pixels, and carries the song outward."
        }
    }

    /// The one that comes after this one, or before it. After the last one comes the first.
    public func next(_ steps: Int = 1) -> Look {
        let all = Self.allCases, index = all.firstIndex(of: self)! + steps
        return all[((index % all.count) + all.count) % all.count]
    }
}

/// One look gives way to another. There are never more than two at once, because each of them costs as much as the whole stage.
struct LookFade {
    private(set) var from = Look.ring, to = Look.ring
    private var way = 1.0

    /// How long it takes, in seconds. With another look already waiting, it hurries.
    private static let length = 0.9, hurry = 0.35

    init(_ look: Look) { (from, to) = (look, look) }

    mutating func move(to goal: Look, over seconds: Double) {
        if goal != to {
            if goal == from {
                (from, to, way) = (to, from, 1 - way)                           // back to where it came from
            } else if way >= 1 {
                (from, to, way) = (to, goal, 0)
            }
        }
        way = min(way + seconds / (goal == to ? Self.length : Self.hurry), 1)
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
