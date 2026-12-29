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
    /// Every sound file that was added to it.
    public private(set) var audio: [Audio] = []

    public init(title: String, tempo: Double = Song.defaultTempo) {
        self.title = title
        self.tempo = tempo
    }

    private enum CodingKeys: CodingKey { case title, tempo, steps, hum, takes, audio }

    /// Songs from before there were recordings say nothing about them.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        title = try values.decode(String.self, forKey: .title)
        tempo = try values.decode(Double.self, forKey: .tempo)
        steps = try values.decode([Step].self, forKey: .steps)
        hum = try values.decodeIfPresent(Hum.self, forKey: .hum)
        takes = try values.decodeIfPresent([Take].self, forKey: .takes) ?? []
        audio = try values.decodeIfPresent([Audio].self, forKey: .audio) ?? []
    }

    /// And songs without them still say nothing.
    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(title, forKey: .title)
        try values.encode(tempo, forKey: .tempo)
        try values.encode(steps, forKey: .steps)
        try values.encodeIfPresent(hum, forKey: .hum)
        if !takes.isEmpty { try values.encode(takes, forKey: .takes) }
        if !audio.isEmpty { try values.encode(audio, forKey: .audio) }
    }

    /// Keeps a recording, so that steps can use it.
    public mutating func keep(_ take: Take) { takes.append(take) }

    /// Keeps what there is to know about a sound file. The same file is only here once.
    public mutating func keep(_ file: Audio) {
        if let index = audio.firstIndex(where: { $0.id == file.id }) { audio[index] = file } else { audio.append(file) }
    }

    /// The same session without the recordings and sound files that no step uses, not even one that is off.
    public var tidy: Session {
        var session = self
        let changes = steps.flatMap(\.changes).map(\.plain)
        let takes = Set(changes.compactMap { change -> Take.ID? in
            switch change {
            case .add(_, let track): track.vocal?.take
            case .vocal(_, let vocal): vocal.take
            default: nil
            }
        })
        let files = Set(changes.compactMap { change -> Audio.ID? in
            switch change {
            case .add(_, let track): track.clip?.audio
            case .clip(_, let clip): clip.audio
            default: nil
            }
        })
        let names = changes.compactMap(\.ownSound).reduce(into: Set<String>()) { $0.formUnion($1.fileNames) }
        session.takes.removeAll { !takes.contains($0.id) }
        session.audio.removeAll { !files.contains($0.id) && !names.contains($0.fileName) }
        return session
    }

    /// All that the steps come to.
    public var form: SongForm { form(after: steps.count) }

    /// The recorded voice that was sung or changed last. It is who somebody means who says “my voice”.
    public var lastVoice: Lane? {
        let sections = form.sections
        return steps.reversed().lazy.filter(\.isOn).flatMap(\.changes).compactMap(\.lane).first { lane in sections.contains { $0.loop.tracks[lane]?.vocal != nil } }
    }

    /// The same as it was after the first `count` steps.
    public func form(after count: Int) -> SongForm {
        var form = SongForm(tempo: tempo)
        for step in steps.prefix(count) where step.isOn {
            for change in step.changes { form.apply(change) }
        }
        return form
    }

    /// The first section, which is all there is to a song that is a single loop.
    public var song: Song { form.sections[0].loop }
    public func song(after count: Int) -> Song { form(after: count).sections[0].loop }

    /// The number of the next section. Those of sections that are gone are not used again, because a step may still bring them back.
    public var nextSection: SongForm.Section.ID { (steps.flatMap(\.changes).compactMap(\.section).max() ?? SongForm.first) + 1 }

    /// The new step gets the next number. `highest` is one that was used before, by a step that is gone. `first` is the first step
    /// that was made for the same request.
    @discardableResult
    public mutating func add(said: String? = nil, did: String, _ changes: [Change], with first: Step.ID? = nil, after highest: Step.ID = 0) -> Step {
        let step = Step(id: max(steps.last?.id ?? 0, highest) + 1, said: said, did: did, changes: changes, first: first)
        steps.append(step)
        keepFiles(of: changes)
        return step
    }

    /// A sound that somebody made can need files, and brings along what there is to know about them.
    private mutating func keepFiles(of changes: [Change]) {
        for file in changes.compactMap(\.ownSound).flatMap(\.files) where !audio.contains(where: { $0.id == file.id }) { keep(file) }
    }

    /// Goes on with the last step instead of adding another one. The change takes the place of one like it.
    public mutating func extendLast(did: String, _ change: Change) {
        guard let last = steps.indices.last else { return }
        steps[last].did = did
        steps[last].changes.removeAll { $0.isLike(change) }
        steps[last].changes.append(change)
        keepFiles(of: [change])
    }

    /// Puts right what somebody said, in the steps after a certain one that these words have led to.
    public mutating func correct(said wrong: String, to right: String, after step: Step.ID) {
        for index in steps.indices where steps[index].id > step && steps[index].said == wrong { steps[index].said = right }
    }

    /// Leaves some steps out of the song, or puts them back. The steps after them stay as they are.
    public mutating func setSteps(_ ids: [Step.ID], isOn: Bool) {
        for index in steps.indices where ids.contains(steps[index].id) { steps[index].isOn = isOn }
    }

    public mutating func setStep(_ id: Step.ID, isOn: Bool) { setSteps([id], isOn: isOn) }

    /// The steps that were made for the same request and are on, or off, like this one. Whoever takes one back often means all of them.
    public func together(with step: Step) -> [Step] { steps.filter { $0.request == step.request && $0.isOn == step.isOn } }

    /// The steps in order, with those next to each other that were made for the same request.
    public var byRequest: [[Step]] {
        steps.reduce(into: []) { groups, step in
            if let last = groups.last?.last, last.request == step.request, last.said == step.said { groups[groups.count - 1].append(step) } else { groups.append([step]) }
        }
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
    /// The first step that was made for the same request, if this isn't it.
    public private(set) var first: Int?

    public init(id: Int, said: String? = nil, did: String, changes: [Change], first: Int? = nil) {
        self.id = id
        self.said = said
        self.did = did
        self.changes = changes
        self.first = first
    }

    /// The request it was made for. It has the number of the first step.
    public var request: Int { first ?? id }
}

extension String {
    /// In quotation marks. Any that are in it already become single ones.
    public var quoted: String { "“\(replacing("“", with: "‘").replacing("”", with: "’"))”" }

    /// No longer than a few words, for a menu or a caption.
    public var short: String {
        let start = prefix(40)
        return start.endIndex == endIndex ? self : start.prefix(upTo: start.lastIndex(of: " ") ?? start.endIndex) + "…"
    }
}
