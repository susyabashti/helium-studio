/// How a song came to be: everything that was asked for, in order.
public struct Session: Hashable, Codable, Sendable {
    public var title: String
    /// Beats per minute, until a step changes it.
    public var tempo: Double
    public private(set) var steps: [Step] = []
    /// The last line somebody hummed. It is kept as it was sung, so that it can be read again, closer to the beat or further from it.
    public var hum: Hum?

    public init(title: String, tempo: Double = Song.defaultTempo) {
        self.title = title
        self.tempo = tempo
    }

    public var song: Song { song(after: steps.count) }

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
