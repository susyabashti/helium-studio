/// How a song came to be: everything that was asked for, in order. There can be more than one version of it.
public struct Session: Hashable, Codable, Sendable {
    public var title: String
    /// Beats per minute, until a step changes it.
    public var tempo: Double
    /// Those of the version that is open.
    public private(set) var steps: [Step] = []
    /// Every way that the song goes. There is always one.
    public private(set) var versions = [Version(id: 1, name: "First version")]
    /// The one that is open.
    public private(set) var version = 1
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

    private enum CodingKeys: CodingKey { case title, tempo, steps, versions, version, hum, takes, audio }

    /// Songs from before there were recordings say nothing about them.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        title = try values.decode(String.self, forKey: .title)
        tempo = try values.decode(Double.self, forKey: .tempo)
        steps = try values.decode([Step].self, forKey: .steps)
        if let all = try values.decodeIfPresent([Version].self, forKey: .versions), let open = try values.decodeIfPresent(Int.self, forKey: .version), all.contains(where: { $0.id == open }) { (versions, version) = (all, open) }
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
        if versions.count > 1 {
            try values.encode(versions, forKey: .versions)
            try values.encode(version, forKey: .version)
        }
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

    /// The same session without the recordings and sound files that no step uses, not even one that is off or belongs to another version.
    public var tidy: Session {
        var session = self
        let changes = allSteps.flatMap(\.changes).map(\.plain)
        let takes = Set(changes.flatMap { change -> [Take.ID] in
            switch change {
            case .add(_, let track): (track.blocks.map(\.vocal) + [track.vocal]).compactMap(\.?.take)
            case .vocal(_, let vocal): [vocal.take]
            case .lay(_, let blocks): blocks.compactMap(\.vocal?.take)
            default: []
            }
        })
        let files = Set(changes.flatMap { change -> [Audio.ID] in
            switch change {
            case .add(_, let track): (track.blocks.map(\.clip) + [track.clip]).compactMap(\.?.audio)
            case .clip(_, let clip): [clip.audio]
            case .lay(_, let blocks): blocks.compactMap(\.clip?.audio)
            default: []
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

    /// The number of the next section. Those of sections that are gone are not used again, because a step may still bring them back. A
    /// section that has the same number in two versions is the same one.
    public var nextSection: SongForm.Section.ID {
        (allSteps.lazy.flatMap(\.changes).compactMap { if case .unroll(let next) = $0 { next + SongForm.longest } else { $0.section } }.max() ?? SongForm.first) + 1
    }

    /// The new step gets the next number. `highest` is one that was used before, by a step that is gone. `first` is the first step
    /// that was made for the same request.
    @discardableResult
    public mutating func add(said: String? = nil, did: String, _ changes: [Change], with first: Step.ID? = nil, after highest: Step.ID = 0) -> Step {
        let step = Step(id: max(allSteps.map(\.id).max() ?? 0, highest) + 1, said: said, did: did, changes: changes, first: first)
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
        func correct(_ steps: inout [Step]) {
            for index in steps.indices where steps[index].id > step && steps[index].said == wrong { steps[index].said = right }
        }
        correct(&steps)
        for index in versions.indices { correct(&versions[index].steps) }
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

// MARK: - Versions

/// One way that a song goes. Whoever goes back and changes something there starts another one, and this one stays as it is.
public struct Version: Identifiable, Hashable, Codable, Sendable {
    /// Counts up from 1.
    public let id: Int
    public var name: String
    /// While it is open, the session has them.
    fileprivate(set) var steps: [Step] = []
    /// The version it was made of, and the last step that is the same in both.
    public private(set) var origin: Origin?

    public struct Origin: Hashable, Codable, Sendable {
        public var version: Version.ID
        public var step: Step.ID?
    }

    init(id: Int, name: String, origin: Origin? = nil) { (self.id, self.name, self.origin) = (id, name, origin) }
}

extension Session {
    /// The steps of any version.
    public func steps(of id: Version.ID) -> [Step] { id == version ? steps : versions.first { $0.id == id }?.steps ?? [] }

    /// What another version comes to.
    public func form(of id: Version.ID) -> SongForm {
        var other = self
        other.open(id)
        return other.form
    }

    /// The steps of all versions. Some of them are in several.
    var allSteps: [Step] { steps + versions.flatMap(\.steps) }

    /// Starts another version that begins with the first `count` steps of the one that is open, and opens it.
    @discardableResult
    public mutating func branch(named name: String? = nil, after count: Int) -> Version {
        let shared = Array(steps.prefix(max(count, 0))), id = (versions.map(\.id).max() ?? 0) + 1, names = Set(versions.map(\.name))
        let free = name ?? (id...).lazy.map { "Version \($0)" }.first { !names.contains($0) }!
        let new = Version(id: id, name: free, origin: .init(version: version, step: shared.last?.id))
        versions.append(new)
        close()
        (version, steps) = (id, shared)
        return new
    }

    /// Goes to another version.
    public mutating func open(_ id: Version.ID) {
        guard id != version, let index = versions.firstIndex(where: { $0.id == id }) else { return }
        close()
        (version, steps) = (id, versions[index].steps)
        versions[index].steps = []
    }

    /// Puts the steps of the version that is open where those of all the others are.
    private mutating func close() {
        if let index = versions.firstIndex(where: { $0.id == version }) { versions[index].steps = steps }
    }

    public mutating func renameVersion(_ id: Version.ID, to name: String) {
        if let index = versions.firstIndex(where: { $0.id == id }) { versions[index].name = name }
    }

    /// The one that is open stays.
    public mutating func removeVersion(_ id: Version.ID) { if id != version { versions.removeAll { $0.id == id } } }

    /// How many steps from the start two versions have in common.
    public func shared(with id: Version.ID) -> Int { zip(steps, steps(of: id)).prefix { $0.id == $1.id }.count }
}

extension SongForm {
    /// What it takes for a section to play what it does in another version of the song. Nil if there is no difference, or if that version
    /// doesn't have it.
    public func taking(_ id: Section.ID, from other: SongForm) -> [Change]? {
        guard let section = self[id], let theirs = (other[id] ?? other.sections.first { $0.name == section.name })?.loop else { return nil }
        let mine = section.loop
        var changes: [Change] = mine.length == theirs.length ? [] : [Change.length(theirs.length).within(id)]
        if mine.chords != theirs.chords { changes.append(Change.chords(theirs.chords).within(id)) }
        for lane in Lane.allCases {
            let blocks = theirs.tracks[lane].map { $0.isResting ? [] : $0.blocks(in: theirs.length, at: other.tempo) } ?? []
            if let track = mine.tracks[lane] {
                let old = track.isResting ? [] : track.blocks(in: mine.length, at: tempo)
                if old != blocks { changes.append(Change.lay(lane, blocks).within(id)) }
            } else if let track = theirs.tracks[lane], !blocks.isEmpty {
                changes.append(Change.add(lane, track).within(id))
            }
        }
        return changes.isEmpty ? nil : changes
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
