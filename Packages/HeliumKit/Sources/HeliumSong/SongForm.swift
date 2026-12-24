/// The form of a song: its sections, such as verses and choruses, and the order they are played in.
///
/// Every section is a loop of its own. All of them have the same tracks, and a track sounds the same everywhere, but what it
/// plays is up to each section. A song that is a single loop has one section.
public struct SongForm: Hashable, Sendable {
    public struct Section: Identifiable, Hashable, Sendable {
        /// Counts up from 1.
        public let id: Int
        public var name: String
        /// What is heard while it goes round.
        public var loop: Song
    }

    /// The place of a section in the order. The same one can come back, and then it is still the same.
    public struct Turn: Hashable, Codable, Sendable {
        public var section: Section.ID
        /// How many times round it goes before the next one begins.
        public var times: Int

        public init(_ section: Section.ID, times: Int = 1) { (self.section, self.times) = (section, times) }
    }

    /// In the order they were made. There is always one.
    public private(set) var sections: [Section]
    /// Every section is in it at least once.
    public private(set) var order: [Turn]

    /// The section that every song starts with. Changes that don't name one are about this one.
    public static let first = 1
    public static let times = 1...64, longest = 128

    public init(tempo: Double = Song.defaultTempo) {
        var loop = Song()
        loop.tempo = tempo
        sections = [Section(id: Self.first, name: "Loop", loop: loop)]
        order = [Turn(Self.first)]
    }

    public subscript(id: Section.ID) -> Section? { sections.first { $0.id == id } }

    public var tempo: Double { sections[0].loop.tempo }

    // MARK: - From start to end

    /// The section that plays in a turn. There is one for any number, so that nobody is left without music when the order changes.
    public func section(in turn: Int) -> Section { self[order[min(max(turn, 0), order.count - 1)].section] ?? sections[0] }

    /// Where a turn begins and ends, in beats from the start of the song.
    public func beats(of turn: Int) -> Range<Double> {
        let start = order.prefix(turn).reduce(0) { $0 + Double($1.times) } * Song.beats
        return start..<start + (order.indices.contains(turn) ? Double(order[turn].times) * Song.beats : 0)
    }

    /// How long the song is.
    public var beats: Double { order.reduce(0) { $0 + Double($1.times) } * Song.beats }

    /// The turn that plays at a beat, counted from the start of the song.
    public func turn(at beat: Double) -> Int { order.indices.first { beats(of: $0).upperBound > beat } ?? order.count - 1 }

    /// The clip that is still running on a track when a turn begins, and how many beats of it are over by then.
    func clipRunning(on lane: Lane, into turn: Int) -> (clip: Clip, passed: Double)? {
        for before in order.indices.prefix(turn).reversed() {
            guard let track = section(in: before).loop.tracks[lane], track.isPlaying else { continue }
            let passed = beats(of: turn).lowerBound - beats(of: before).lowerBound
            guard let clip = track.clip, clip.runsOn, passed < clip.beat + clip.length(at: tempo) else { return nil }
            return (clip, passed)
        }
        return nil
    }

    // MARK: - Changes

    /// Changes to a section that isn't there do nothing, so any step can be left out.
    public mutating func apply(_ change: Change) {
        switch change {
        case .within(let id, let change):
            apply(change, in: id)
        case .addSection(let id, let name, let model):
            guard self[id] == nil else { return }
            sections.append(Section(id: id, name: name, loop: model.flatMap { self[$0]?.loop } ?? sections[0].loop.silent))
            order.append(Turn(id))
        case .renameSection(let id, let name):
            if let index = index(of: id) { sections[index].name = name }
        case .removeSection(let id):
            guard sections.count > 1, let index = index(of: id) else { return }
            sections.remove(at: index)
            setOrder(order)
        case .order(let turns):
            setOrder(turns)
        default:
            apply(change, in: Self.first)
        }
    }

    private func index(of id: Section.ID) -> Int? { sections.firstIndex { $0.id == id } }

    private mutating func apply(_ change: Change, in id: Section.ID) {
        if case .add(let lane, let track) = change {
            guard index(of: id) != nil else { return }
            for index in sections.indices { sections[index].loop.tracks[lane] = sections[index].id == id ? track : track.silent }
        } else if change.isForOneSection {
            if let index = index(of: id) { sections[index].loop.apply(change) }
        } else {
            for index in sections.indices { sections[index].loop.apply(change) }
        }
    }

    /// Sections that are gone are left out, and those that were forgotten come last.
    private mutating func setOrder(_ turns: [Turn]) {
        let known = turns.filter { self[$0.section] != nil }.map { Turn($0.section, times: min(max($0.times, Self.times.lowerBound), Self.times.upperBound)) }
        order = known + sections.filter { section in !known.contains { $0.section == section.id } }.map { Turn($0.id) }
    }
}
