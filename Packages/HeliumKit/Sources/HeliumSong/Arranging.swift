/// A first draft of a whole song, made from a loop. People move around what they don't like, which is easier than to begin with nothing.
extension SongForm {
    /// What a track is good for in a song. They come in one after another, as they do when a loop is made.
    private enum Role { case beat, bass, bed, stabs, shaker, sparkle, lead, voice }

    private struct Plan {
        var name: String
        /// How often it takes its usual length.
        var times = 1
        /// Who is heard in it, and after which part of it they come in.
        var heard: [Role: Double]
        /// The part of the song that everybody waits for. A second bass or a second lead plays only here.
        var isChorus = false
        /// Who leaves before it is over, and when.
        var leaves: [Role: Double] = [:]
    }

    private static let plan = [
        Plan(name: "Intro", heard: [.bed: 0, .shaker: 0.5, .sparkle: 0.5]),
        Plan(name: "Verse", times: 2, heard: [.beat: 0, .bass: 0, .bed: 0, .voice: 0, .stabs: 0.5, .shaker: 0.5]),
        Plan(name: "Chorus", heard: [.beat: 0, .bass: 0, .bed: 0, .stabs: 0, .shaker: 0, .sparkle: 0, .lead: 0, .voice: 0], isChorus: true),
        Plan(name: "Verse", heard: [.beat: 0, .bass: 0, .bed: 0, .stabs: 0, .shaker: 0, .voice: 0]),
        Plan(name: "Chorus", heard: [.beat: 0, .bass: 0, .bed: 0, .stabs: 0, .shaker: 0, .sparkle: 0, .lead: 0, .voice: 0], isChorus: true),
        Plan(name: "Break", heard: [.bed: 0, .sparkle: 0, .lead: 0.5]),
        Plan(name: "Chorus", times: 2, heard: [.beat: 0, .bass: 0, .bed: 0, .stabs: 0, .shaker: 0, .sparkle: 0, .lead: 0, .voice: 0], isChorus: true),
        Plan(name: "Outro", heard: [.bed: 0, .beat: 0, .sparkle: 0.5], leaves: [.beat: 0.5]),
    ]

    private static func role(of lane: Lane) -> Role {
        switch lane.family {
        case .drums: .beat
        case .bass: .bass
        case .chords: .bed
        case .piano: .stabs
        case .tambourine: .shaker
        case .arpeggiator: .sparkle
        case .lead: .lead
        default: .voice
        }
    }

    /// Makes a song out of a loop: an intro, verses, choruses, a break and an ending. New sections are numbered from `next` on. Nothing
    /// happens to a song that has more than a loop already, or to one without any music.
    public func arranged(from next: Section.ID) -> [Change] {
        let loop = sections[0].loop, playing = loop.tracks.filter { $1.isPlaying }, id = sections[0].id
        guard isLoop, !playing.isEmpty else { return [] }
        // Eight bars are a part, or as many as the loop has.
        let usual = max(loop.length, (32 / loop.length).rounded(.up) * loop.length), bar = Song.beatsPerBar
        var roles = Dictionary(uniqueKeysWithValues: playing.keys.map { ($0, Self.role(of: $0)) })
        // Something has to carry the quiet parts. Without any chords, that is whoever comes closest to them.
        if !roles.values.contains(.bed), let bed = [Role.stabs, .sparkle, .lead, .voice, .bass, .shaker, .beat].first(where: { roles.values.contains($0) }) {
            for lane in roles.keys where roles[lane] == bed { roles[lane] = .bed }
        }
        var changes: [Change] = [], names: [String] = []
        for index in Self.plan.indices.dropFirst() { changes.append(.addSection(next + index - 1, name: "", like: id)) }
        for (index, plan) in Self.plan.enumerated() {
            let section = index == 0 ? id : next + index - 1, length = usual * Double(plan.times), count = names.count { $0 == plan.name } + 1
            names.append(plan.name)
            changes += [.renameSection(section, count == 1 ? plan.name : "\(plan.name) \(count)"), Change.length(length).within(section)]
            var all: [Lane: Track] = loop.tracks
            for lane in all.keys { all[lane]?.fit(from: loop.length, to: length, at: tempo) }
            let isFirst = { (lane: Lane) in !lane.relatives.contains { $0.rawValue < lane.rawValue && playing[$0] != nil } }
            var heard: [Lane: [Block]] = [:]
            for (lane, track) in all.sorted(by: { $0.key.place < $1.key.place }) {
                guard let role = roles[lane], let start = plan.heard[role], plan.isChorus || isFirst(lane) || role == .beat || role == .voice else { continue }
                let from = (length * start / bar).rounded() * bar, to = plan.leaves[role].map { ($0 * length / bar).rounded(.up) * bar } ?? length
                heard[lane] = track.blocks(in: length, at: tempo).compactMap { $0.cut(from: from, to: to) }
            }
            // A part in which nobody plays would sound like a mistake.
            if heard.values.allSatisfy(\.isEmpty) { heard = all.filter { roles[$0.key] != nil }.mapValues { $0.blocks(in: length, at: tempo) } }
            for lane in loop.tracks.keys.sorted(by: { $0.place < $1.place }) { changes.append(Change.lay(lane, heard[lane] ?? []).within(section)) }
        }
        return changes
    }
}
