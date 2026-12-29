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
    /// It is nothing but a loop, without a beginning or an end.
    public var isLoop: Bool { order.count == 1 && order[0].times == 1 }

    /// The same song, long enough for everything in it to be heard. A loop goes round under a longer sound file until that is over.
    public var whole: SongForm {
        guard isLoop else { return self }
        var form = self
        let loop = sections[0].loop, clips = loop.tracks.values.filter { $0.isPlaying && $0.blocks.isEmpty }.compactMap(\.clip)
        form.order[0].times = Int(clips.reduce(1) { max($0, ($1.period(at: tempo, in: loop.length) / loop.length).rounded(.up)) })
        return form
    }

    // MARK: - From start to end

    /// The section that plays in a turn. There is one for any number, so that nobody is left without music when the order changes.
    public func section(in turn: Int) -> Section { self[order[min(max(turn, 0), order.count - 1)].section] ?? sections[0] }

    /// Where a turn begins and ends, in beats from the start of the song.
    public func beats(of turn: Int) -> Range<Double> {
        let start = order.prefix(turn).reduce(0) { $0 + length(of: $1) }
        return start..<start + (order.indices.contains(turn) ? length(of: order[turn]) : 0)
    }

    private func length(of turn: Turn) -> Double { Double(turn.times) * (self[turn.section] ?? sections[0]).loop.length }

    /// How long the song is.
    public var beats: Double { order.reduce(0) { $0 + length(of: $1) } }
    public var seconds: Double { beats * 60 / tempo }

    /// The next time a section comes, from a turn on, or else the first time.
    public func turn(of id: Section.ID, from turn: Int = 0) -> Int? {
        order.indices.first { $0 >= turn && order[$0].section == id } ?? order.firstIndex { $0.section == id }
    }

    /// The sound files that are played in it.
    public var audio: Set<Audio.ID> {
        sections.reduce(into: []) { files, section in
            for track in section.loop.tracks.values {
                files.formUnion((track.blocks.map(\.clip) + [track.clip]).compactMap(\.?.audio))
                if let sound = track.sound { files.formUnion(sound.files.filter { sound.fileNames.contains($0.fileName) }.map(\.id)) }
            }
        }
    }

    /// The one section that somebody can mean by a name, however they write it. Nil if there is none, or more than one.
    public func section(called name: String) -> Section? {
        let plain = { (name: String) in name.lowercased().filter { $0.isLetter || $0.isNumber } }, wanted = plain(name)
        if let exact = sections.first(where: { plain($0.name) == wanted }) { return exact }
        let close = sections.filter { !wanted.isEmpty && (plain($0.name).contains(wanted) || wanted.contains(plain($0.name))) }
        return close.count == 1 ? close[0] : nil
    }

    /// The turn that plays at a beat, counted from the start of the song.
    public func turn(at beat: Double) -> Int { order.indices.first { beats(of: $0).upperBound > beat } ?? order.count - 1 }

    /// The clips that began earlier in the song and are still running when a turn begins, and how many beats of each are over by
    /// then. One that runs on is like a tape next to the song: while its track rests, nobody hears it, but it doesn't stop. The
    /// same clip again later in the song is still the same, until it is over. Then it begins again. One that somebody has laid out
    /// only plays where its blocks are.
    func running(into turn: Int) -> [Lane: (clip: Clip, passed: Double)] {
        let lanes = Set(sections.flatMap { section in section.loop.tracks.filter { $1.clip?.runsOn == true && $1.blocks.isEmpty }.keys })
        guard !lanes.isEmpty, order.indices.contains(turn) else { return [:] }
        var running: [Lane: (clip: Clip, start: Double)] = [:], start = 0.0
        for (index, place) in order.prefix(turn + 1).enumerated() {
            let tracks = section(in: index).loop.tracks
            for lane in lanes {
                if let old = running[lane], start - old.start >= old.clip.beat + old.clip.length(at: tempo) { running[lane] = nil }
                guard let track = tracks[lane], track.hasContent || track.isResting else { continue }
                if let old = running[lane], track.isResting || track.clip == old.clip && track.blocks.isEmpty { continue }
                running[lane] = track.clip.flatMap { $0.runsOn && !track.isResting && track.blocks.isEmpty ? ($0, start) : nil }
            }
            if index < turn { start += length(of: place) }
        }
        return running.compactMapValues { $0.start < start ? ($0.clip, start - $0.start) : nil }
    }

    /// The tracks with something to hear in a turn, also if that began earlier in the song.
    public func lanes(in turn: Int) -> Set<Lane> {
        let tracks = section(in: turn).loop.tracks, running = running(into: turn)
        return Set(tracks.filter { $1.isPlaying || running[$0] != nil && !$1.isResting }.keys)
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
        case .unroll(let next):
            unroll(from: next)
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

    /// Every place in the order gets a section of its own, which is as long as all the rounds it had there. It sounds the same as before.
    private mutating func unroll(from next: Section.ID) {
        guard !isUnrolled else { return }
        var next = next, unrolled: [Section] = []
        for turn in order.indices {
            var section = section(in: turn), laid: [Lane: [Block]] = [:]
            let old = section.loop.length, times = order[turn].times, length = old * Double(times), running = running(into: turn)
            for (lane, track) in section.loop.tracks {
                if !track.blocks.isEmpty {
                    laid[lane] = (0..<times).flatMap { round in track.blocks.map { $0.moved(by: Double(round) * old) } }.joined
                } else if var clip = running[lane]?.clip ?? track.clip, !track.isResting {
                    // A file that began earlier in the song is cut into the parts that belong to each section.
                    if !clip.runsOn { clip.every = clip.period(at: tempo, in: old) }
                    laid[lane] = Track.block(for: clip, passed: running[lane]?.passed ?? 0, in: length, at: tempo).map { [$0] } ?? []
                }
            }
            section.loop.fit(length)
            for (lane, blocks) in laid { section.loop.lay(lane, blocks) }
            if unrolled.contains(where: { $0.id == section.id }) {
                section = Section(id: next, name: freeName(like: section.name, besides: unrolled), loop: section.loop)
                next += 1
            }
            unrolled.append(section)
        }
        (sections, order) = (unrolled, unrolled.map { Turn($0.id) })
    }

    /// Every section is there once, in the order in which they are played.
    public var isUnrolled: Bool { Set(order.map(\.section)).count == order.count && order.allSatisfy { $0.times == 1 } }

    /// Sections that are gone are left out, and those that were forgotten come last.
    private mutating func setOrder(_ turns: [Turn]) {
        let known = turns.filter { self[$0.section] != nil }.map { Turn($0.section, times: min(max($0.times, Self.times.lowerBound), Self.times.upperBound)) }
        order = known + sections.filter { section in !known.contains { $0.section == section.id } }.map { Turn($0.id) }
    }
}

// MARK: - What it takes to change it

extension SongForm {
    /// What sections are usually called.
    public static let names = ["Intro", "Verse", "Pre-Chorus", "Chorus", "Bridge", "Break", "Drop", "Outro"]

    /// The same name with a number, if there is a section called that already.
    public func freeName(like name: String) -> String { freeName(like: name, besides: []) }

    private func freeName(like name: String, besides others: [Section]) -> String {
        let taken = Set((sections + others).map { $0.name.lowercased() }), words = name.split(separator: " ")
        // After “Chorus 2” comes “Chorus 3”.
        let base = words.count > 1 && Int(words.last!) != nil ? words.dropLast().joined(separator: " ") : name
        return ([name] + (2...999).map { "\(base) \($0)" }).first { !taken.contains($0.lowercased()) } ?? name
    }

    /// One more section, right after a turn or else at the end. It starts as a copy of `model`, or with nothing to play. The
    /// loop that a song starts with is its verse from then on, unless somebody has a better name for it.
    public func adding(_ name: String, as id: Section.ID, like model: Section.ID?, after turn: Int? = nil) -> [Change] {
        let isFirst = sections.count == 1 && sections[0].name == "Loop" && !name.lowercased().hasPrefix("verse")
        let changes: [Change] = (isFirst ? [.renameSection(sections[0].id, "Verse")] : []) + [.addSection(id, name: name, like: model)]
        guard let turn, turn < order.count - 1 else { return changes }
        return changes + [.order(Array(order[...turn]) + [Turn(id)] + order[(turn + 1)...])]
    }

    /// The song without one of its turns. A section that comes nowhere else is gone with it. The last one stays.
    public func removing(_ turn: Int) -> [Change] {
        guard order.indices.contains(turn), order.count > 1 else { return [] }
        let section = order[turn].section
        guard order.contains(where: { $0.section == section }, besides: turn) else { return [.removeSection(section)] }
        var order = order
        order.remove(at: turn)
        return [.order(order)]
    }

    /// How fast the song goes with a sound file in it. The first track of a song that nobody has given a speed decides it.
    public func tempo(with file: Audio) -> Double {
        let isBlank = tempo == Song.defaultTempo && sections.allSatisfy(\.loop.tracks.isEmpty)
        return isBlank ? file.tempo ?? tempo : tempo
    }

    /// A part of a sound file as a track of its own, in one of the sections. Nil if all of the tracks are taken.
    public func adding(_ clip: Clip, of file: Audio, named name: String? = nil, in id: Section.ID) -> [Change]? {
        let song = sections[0].loop, names = Set(song.tracks.values.map { $0.name.lowercased() }), name = name ?? file.title, tempo = tempo(with: file)
        guard let lane = song.freeLane(for: .audio) else { return nil }
        let free = ([name] + (2...Lane.count).map { "\(name) \($0)" }).first { !names.contains($0.lowercased()) } ?? name
        return (tempo == self.tempo ? [] : [.tempo(tempo)]) + [Change.add(lane, Track(name: free, clip)).within(id)]
    }

    /// Gives a track the same to play as in another section. Nil if it has nothing there.
    public func copying(_ lane: Lane, from other: Section.ID, to id: Section.ID) -> Change? {
        guard let source = self[other]?.loop, let goal = self[id]?.loop, let track = source.tracks[lane], track.hasContent else { return nil }
        guard track.blocks.isEmpty, source.length == goal.length || !track.instrument.playsNotes else {
            var fitted = track
            fitted.lay(track.blocks(in: source.length, at: tempo), in: source.length)
            fitted.fit(from: source.length, to: goal.length, at: tempo)
            return Change.lay(lane, fitted.blocks(in: goal.length, at: tempo)).within(id)
        }
        let change: Change = if let vocal = track.vocal { .vocal(lane, vocal) } else if let clip = track.clip { .clip(lane, clip) } else { .write(lane, track.notes, from: 0, to: goal.length) }
        return change.within(id)
    }

    /// Another voice for a recording. Whoever sings on a track is the same in all sections, but what they sing isn't.
    public func changes(on lane: Lane, to vocal: Vocal, in id: Section.ID) -> [Change] {
        sections.compactMap { section in
            guard let old = section.loop.tracks[lane]?.vocal else { return section.id == id ? Change.vocal(lane, vocal).within(id) : nil }
            var new = vocal
            if section.id != id, old.take != vocal.take { (new.take, new.delay, new.isClean) = (old.take, old.delay, old.isClean) }
            return new == old && section.id != id ? nil : Change.vocal(lane, new).within(section.id)
        }
    }

    /// What is heard of a sound file in a turn: a clip of its own, or one that began earlier and still runs. `section` is one
    /// that has it, and `passed` is how many beats of it are over when the turn begins.
    public func clip(on lane: Lane, in turn: Int) -> (clip: Clip, section: Section.ID, passed: Double)? {
        let section = section(in: turn)
        if let running = running(into: turn)[lane], let owner = section.loop.tracks[lane]?.clip == running.clip ? section : sections.first(where: { $0.loop.tracks[lane]?.clip == running.clip }) {
            return (running.clip, owner.id, running.passed)
        }
        return section.loop.tracks[lane]?.clip.map { ($0, section.id, 0) }
    }

    /// Another clip in the place of the one that a section has. The speed and the pitch of a file are the same everywhere, and
    /// one that runs on through several sections stays in one piece.
    public func changes(on lane: Lane, to clip: Clip, in id: Section.ID) -> [Change] {
        let before = self[id]?.loop.tracks[lane]?.clip
        return sections.compactMap { section in
            guard section.id != id, let old = section.loop.tracks[lane]?.clip else { return section.id == id ? Change.clip(lane, clip).within(id) : nil }
            var new = old
            if old == before, old.runsOn {
                new = clip
            } else if old.audio == clip.audio {
                new = old.counted(at: clip.tempo)
                new.shift = clip.shift
            }
            return new == old ? nil : Change.clip(lane, new).within(section.id)
        }
    }
}

private extension Array {
    func contains(where test: (Element) -> Bool, besides index: Int) -> Bool { indices.contains { $0 != index && test(self[$0]) } }
}
