/// The ways a song can be drawn. Everything else about the studio is the same in all of them.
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
        case .bloom: "A flower woven from points of light. Every chord opens into a shape of its own."
        case .cell: "A drop of glass that divides into the notes of every chord. The piano turns its cells."
        case .pixel: "A sky over the sea in pixel art. Four bars are one day, and every chord has its own light."
        case .dream: "A drop that divides forever, into cells, then dots, then pixels, and carries the song outward."
        }
    }

    /// The one that comes after this one, or before it. After the last one comes the first.
    public func next(_ steps: Int = 1) -> Look {
        let all = Self.allCases, index = all.firstIndex(of: self)! + steps
        return all[((index % all.count) + all.count) % all.count]
    }
}
