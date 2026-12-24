/// How a song came to be: everything that was asked for, in order.
public struct Session: Hashable, Codable, Sendable {
    public var title: String
    /// Beats per minute, until a step changes it.
    public var tempo: Double
    public private(set) var steps: [Step] = []
    /// The last line somebody hummed. It is kept as it was sung, so that it can be read again, closer to the beat or further from it.
    public var hum: Hum?
    /// Every voice that was recorded for the song.
    public private(set) var takes: [Take] = []

    public init(title: String, tempo: Double = Song.defaultTempo) {
        self.title = title
        self.tempo = tempo
    }

    private enum CodingKeys: CodingKey { case title, tempo, steps, hum, takes }

    /// Songs from before there were recordings say nothing about them.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        title = try values.decode(String.self, forKey: .title)
        tempo = try values.decode(Double.self, forKey: .tempo)
        steps = try values.decode([Step].self, forKey: .steps)
        hum = try values.decodeIfPresent(Hum.self, forKey: .hum)
        takes = try values.decodeIfPresent([Take].self, forKey: .takes) ?? []
    }

    /// And songs without them still say nothing.
    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(title, forKey: .title)
        try values.encode(tempo, forKey: .tempo)
        try values.encode(steps, forKey: .steps)
        try values.encodeIfPresent(hum, forKey: .hum)
        if !takes.isEmpty { try values.encode(takes, forKey: .takes) }
    }

    /// Keeps a recording, so that steps can use it.
    public mutating func keep(_ take: Take) { takes.append(take) }

    /// The recordings that a step uses, even one that is off.
    public var usedTakes: [Take] {
        let used = Set(steps.flatMap(\.changes).compactMap { change -> Take.ID? in
            switch change {
            case .add(_, let track): track.vocal?.take
            case .vocal(_, let vocal): vocal.take
            default: nil
            }
        })
        return takes.filter { used.contains($0.id) }
    }

    /// The same session without the recordings that nothing uses any more.
    public var tidy: Session {
        var session = self
        session.takes = usedTakes
        return session
    }

    public var song: Song { song(after: steps.count) }

    /// The recorded voice that was sung or changed last. It is who somebody means who says “my voice”.
    public var lastVoice: Lane? {
        let song = song
        return steps.reversed().lazy.filter(\.isOn).flatMap(\.changes).compactMap(\.lane).first { song.tracks[$0]?.vocal != nil }
    }

    /// The song as it was after the first `count` steps.
    public func song(after count: Int) -> Song {
        var song = Song()
        song.tempo = tempo
        for step in steps.prefix(count) where step.isOn {
            for change in step.changes { song.apply(change) }
        }
        return song
    }

    /// The new step gets the next number. `highest` is one that was used before, by a step that is gone.
    @discardableResult
    public mutating func add(said: String? = nil, did: String, _ changes: [Change], after highest: Step.ID = 0) -> Step {
        let step = Step(id: max(steps.last?.id ?? 0, highest) + 1, said: said, did: did, changes: changes)
        steps.append(step)
        return step
    }

    /// Goes on with the last step instead of adding another one. The change takes the place of one like it.
    public mutating func extendLast(did: String, _ change: Change) {
        guard let last = steps.indices.last else { return }
        steps[last].did = did
        steps[last].changes.removeAll { $0.isLike(change) }
        steps[last].changes.append(change)
    }

    /// Leaves a step out of the song, or puts it back. The steps after it stay as they are.
    public mutating func setStep(_ id: Step.ID, isOn: Bool) {
        guard let index = steps.firstIndex(where: { $0.id == id }) else { return }
        steps[index].isOn = isOn
    }
}

/// Something that was asked for, and what was changed.
public struct Step: Identifiable, Hashable, Codable, Sendable {
    /// Counts up from 1.
    public var id: Int
    /// The words that asked for it, if somebody said them to Helium.
    public var said: String?
    /// What changed, in a few words.
    public var did: String
    public var changes: [Change]
    public var isOn = true

    public init(id: Int, said: String? = nil, did: String, changes: [Change]) {
        self.id = id
        self.said = said
        self.did = did
        self.changes = changes
    }
}
