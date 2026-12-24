import Foundation

/// The rings of the stage. Each one holds a single track.
///
/// There is room for 24, like on the tape machines of the big studios. They come in eight families, which give a ring its
/// colour and its place: there are three rings for a bass, and they lie next to each other. Songs are made of the first of
/// each family, and the others join in when there are more tracks.
public struct Lane: RawRepresentable, Hashable, Codable, Sendable {
    /// This is what song files call it. The first eight are one of each family, then come the second ones, and then the third.
    public let rawValue: Int

    public init?(rawValue: Int) {
        guard (0..<Self.count).contains(rawValue) else { return nil }
        self.rawValue = rawValue
    }

    private init(_ rawValue: Int) { self.rawValue = rawValue }

    public static let drums = Lane(0), bass = Lane(1), chords = Lane(2), piano = Lane(3), tambourine = Lane(4), arpeggiator = Lane(5), lead = Lane(6)
    /// Where somebody who sings goes first.
    public static let vocals = Lane(7)

    /// The first of each, outermost first.
    public static let families = [drums, bass, chords, piano, tambourine, arpeggiator, lead, vocals]
    /// Every stage has room for these, even before there are any tracks.
    public static let band = families.dropLast()
    public static let count = 24

    /// The first of its family.
    public var family: Lane { Lane(rawValue % 8) }
    /// All of its family.
    public var relatives: [Lane] { stride(from: rawValue % 8, to: Self.count, by: 8).map(Lane.init(_:)) }
    /// Its place among all of them, counted from the outermost.
    public var place: Int { rawValue % 8 * 3 + rawValue / 8 }

    /// The rings that these tracks need, outermost first. As long as they are few, some of the `usual` ones keep their places
    /// too, so that nothing has to move for the next track. The innermost ones make way first.
    public static func needed(for tracks: some Collection<Lane>, usual: some Collection<Lane>) -> [Lane] {
        let used = Set(tracks), free = usual.filter { !used.contains($0) }.prefix(max(usual.count - used.count, 0))
        return allCases.filter { used.contains($0) || free.contains($0) }
    }
}

extension Lane: CaseIterable {
    /// From the outermost ring inwards.
    public static let allCases = families.flatMap(\.relatives)
}

extension Lane: CustomStringConvertible {
    public var description: String {
        let name = ["drums", "bass", "chords", "piano", "tambourine", "arpeggiator", "lead", "vocals"][rawValue % 8]
        return rawValue < 8 ? name : "\(name) \(rawValue / 8 + 1)"
    }
}
