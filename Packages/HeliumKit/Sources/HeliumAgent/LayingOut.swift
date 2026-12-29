import HeliumSong

// Where in the song a track plays what, a whole song out of a loop, and the versions of a song.

extension Tools {
    // MARK: - Blocks

    @MainActor
    static func blocksSet(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let form = desk.form, section = try arguments.text("section").map { try find(section: $0, in: form) } ?? form.section(in: desk.turn), song = section.loop
        let lane = try track(arguments, desk).0, track = song.tracks[lane]!, action = try arguments.text("action") ?? "copy"
        guard ["copy", "move", "remove"].contains(action) else { throw Refusal("action should be copy, move or remove.") }
        let from = try arguments.number("from", in: 0...song.length) ?? 0, to = try arguments.number("to", in: 0...song.length) ?? song.length
        guard from < to else { throw Refusal("from should be less than to.") }
        let blocks = track.isResting ? [] : track.blocks(in: song.length, at: form.tempo), taken = blocks.compactMap { $0.cut(from: from, to: to) }
        guard !taken.isEmpty else {
            throw Refusal("\(track.name) plays nothing between beat \(from.plain) and \(to.plain)\(place(section, form)). " + (blocks.isEmpty ? "It has nothing to play there at all." : "It plays \(stretches(of: blocks))."))
        }

        let goal = try arguments.text("to_section").map { try find(section: $0, in: form) } ?? section, player = try arguments.text("to_track").map { try find($0, in: song) } ?? lane, other = goal.loop.tracks[player]!
        let what = "\(track.name), beat \(from.plain) to \(to.plain)\(place(section, form))"
        /// What a track plays in a section once a stretch of it is empty.
        func without(_ blocks: [Block], _ start: Double, _ end: Double) -> [Block] { blocks.flatMap { [$0.cut(from: -.infinity, to: start), $0.cut(from: end, to: .infinity)].compactMap(\.self) } }
        func add(_ did: String, _ changes: [Change], in sections: [SongForm.Section]) -> Step {
            desk.add(did: (try? arguments.text("caption")) ?? did, changes)
        }
        if action == "remove" {
            guard try arguments.text("to_section") == nil, try arguments.text("to_track") == nil, try arguments.number("at", in: 0...song.length) == nil else { throw Refusal("at, to_section and to_track are for copy and move.") }
            let left = without(blocks, from, to)
            let step = add("Took out \(track.name), \(bars(from, to, of: section, in: form))", [Change.lay(lane, left).within(section.id)], in: [section])
            return "Step \(step.id): took out \(what). \(left.isEmpty ? "It plays nothing there now." : "It plays \(stretches(of: left)) now.") \(desk.whenHeard(in: [desk.form[section.id] ?? section]))"
        }

        guard isSameKind(track, other) else { throw Refusal("\(other.name) can't play what \(track.name) plays, because one of them is \(track.instrumentName) and the other \(other.instrumentName).") }
        let at = try arguments.require("at", arguments.number("at", in: 0...goal.loop.length)), times = Int(try arguments.number("times", in: 1...256) ?? 1), length = to - from
        guard at < goal.loop.length else { throw Refusal("“\(goal.name)” is over on beat \(goal.loop.length.plain). Make it longer first, with section_set and bars.") }
        guard action == "copy" || times == 1 else { throw Refusal("times is for copy.") }
        let isSame = goal.id == section.id && player == lane, old = other.isResting ? [] : other.blocks(in: goal.loop.length, at: form.tempo)
        let end = min(at + Double(times) * length, goal.loop.length)
        var new = without(action == "move" && isSame ? without(blocks, from, to) : old, at, end)
        for round in 0..<times { new += taken.compactMap { $0.moved(by: at - from + Double(round) * length).cut(from: at, to: end) } }
        new = new.joined
        guard new.reduce(0, { $0 + $1.notes.count }) <= NoteList.most(in: goal.loop.length) else { throw Refusal("\(other.name) would have too many notes there.") }
        var changes = [Change.lay(player, new).within(goal.id)]
        if action == "move", !isSame { changes.insert(Change.lay(lane, without(blocks, from, to)).within(section.id), at: 0) }
        let step = add("\(action == "move" ? "Moved" : "Copied") \(track.name) to \(bars(at, at, of: goal, in: form))\(player == lane ? "" : " for \(other.name)")", changes, in: [goal])
        let cut = at + Double(times) * length > goal.loop.length + 0.001 ? " It stops at the end of the section, on beat \(goal.loop.length.plain)." : ""
        return "Step \(step.id): \(action == "move" ? "moved" : "copied") \(what), to beat \(at.plain)\(goal.id == section.id ? "" : " of “\(goal.name)”")\(player == lane ? "" : ", for \(other.name) to play")\(times == 1 ? "" : ", \(times) times in a row").\(cut)"
            + " \(other.name) plays \(stretches(of: new))\(place(goal, form)) now. \(desk.whenHeard(in: [desk.form[goal.id] ?? goal]))"
    }

    /// The way people count, from the start of the song on.
    private static func bars(_ from: Double, _ to: Double, of section: SongForm.Section, in form: SongForm) -> String {
        let start = Sheet(form).parts.first { $0.section == section.id }?.start ?? 0
        let first = Int(((start + from) / Song.beatsPerBar + 0.001).rounded(.down)) + 1, last = Int(((start + to) / Song.beatsPerBar - 0.001).rounded(.up))
        return last > first ? "bars \(first) to \(last)" : "bar \(first)"
    }

    private static func place(_ section: SongForm.Section, _ form: SongForm) -> String { form.sections.count == 1 ? "" : " in “\(section.name)”" }

    /// Whether one track can play what is on the other.
    private static func isSameKind(_ a: Track, _ b: Track) -> Bool {
        guard a.instrument.playsNotes, b.instrument.playsNotes else { return a.instrument == b.instrument }
        return a.instrument.isKit == b.instrument.isKit && a.instrument.isPercussion == b.instrument.isPercussion
    }

    /// Where something is heard, such as “beats 0 to 16 and 32 to 64”.
    static func stretches(of blocks: [Block]) -> String {
        let ranges = blocks.sorted { $0.start < $1.start }.reduce(into: [(from: Double, to: Double)]()) { ranges, block in
            if let last = ranges.last, block.start <= last.to + 0.001 { ranges[ranges.count - 1].to = max(last.to, block.end) } else { ranges.append((block.start, block.end)) }
        }
        return "beats " + join(ranges.map { "\($0.from.plain) to \($0.to.plain)" })
    }

    /// What a track plays in a section, in as few words as it takes. A phrase that comes again and again is told once.
    static func written(_ track: Track, in song: Song) -> [String] {
        let list = { (notes: [Note], length: Double) in "[\(NoteList.write(notes, for: track.instrument, in: length))]" }
        if song.length <= Song.beats, track.blocks.isEmpty { return ["  notes: \(list(track.notes, song.length))"] }
        var phrases: [(block: Block, places: [Block])] = []
        for block in track.blocks(in: song.length, at: song.tempo) where !block.notes.isEmpty {
            // The same phrase, and on the same beats of it.
            func shift(_ block: Block) -> Double { block.period > 0 ? Block(start: 0, length: 0, period: block.period).wrapped(block.start - block.offset + 0.0005) : 0 }
            if let index = phrases.firstIndex(where: { $0.block.isLike(block) && abs(shift($0.block) - shift(block)) < 0.001 }) { phrases[index].places.append(block) } else { phrases.append((block, [block])) }
        }
        return phrases.map { phrase in
            var block = phrase.block
            let isWhole = block.start == 0 && block.length == song.length && phrase.places.count == 1
            // One that fills the section can still be the same bars again and again.
            if let period = shortest(block) { (block.notes, block.period) = (block.notes.filter { $0.beat < period - 0.001 }, period) }
            guard block.period > 0, block.period < song.length - 0.001 else { return "  notes: \(list(block.played, song.length))" }
            var round = block
            (round.start, round.length, round.offset) = (0, block.period, round.wrapped(block.offset - block.start))
            return "  notes\(isWhole ? "" : " in \(stretches(of: phrase.places))"), again every \(block.period.plain) beats: \(list(round.played, block.period))"
        }
    }

    /// The shortest stretch of a phrase that is all there is to it.
    private static func shortest(_ block: Block) -> Double? {
        func key(_ note: Note, _ period: Double) -> [Double] { [((note.beat.truncatingRemainder(dividingBy: period)) * 960).rounded(), note.length, Double(note.pitch), note.velocity] }
        return [4.0, 8, 16, 32, 64].first { period in
            let rounds = block.period / period
            guard rounds > 1, rounds == rounds.rounded(), block.notes.count % Int(rounds) == 0 else { return false }
            let first = Set(block.notes.filter { $0.beat < period - 0.001 }.map { key($0, period) })
            return first.count * Int(rounds) == block.notes.count && block.notes.allSatisfy { first.contains(key($0, period)) }
        }
    }

    // MARK: - A whole song

    @MainActor
    static func songArrange(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        guard desk.form.isLoop else { throw Refusal("The song has sections already: \(order(of: desk.form)). Change them with section_add, section_set and order_set.") }
        let changes = desk.form.arranged(from: desk.session.nextSection)
        guard !changes.isEmpty else { throw Refusal("Nothing plays yet that a song could be made of. Make a loop first.") }
        let step = desk.add(did: try arguments.text("caption") ?? "A whole song from the loop", changes), form = desk.form
        desk.playSong()
        return """
            Step \(step.id): the loop is a song now, and it plays from its start. It goes \(order(of: form)), which takes \(time(form.seconds)). Tracks come in one after another, and leave the quiet parts. \
            It is a first draft, so make the sections differ now: other notes in the second verse, something new in the last chorus, a fill before a chorus. session_get shows who plays where.
            """
    }

    // MARK: - Versions

    @MainActor
    static func versionSet(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let session = desk.session, name = try arguments.text("name"), action = try arguments.text("action") ?? "new", after = try arguments.number("after", in: 1...1e6).map { Int($0) }
        let busy = Refusal("The person is singing or humming right now. Try again when they are done.")
        guard after == nil || action == "new" else { throw Refusal("after is for a new version.") }
        switch action {
        case "new":
            if let name, let other = session.versions.first(where: { Arguments.simple($0.name) == Arguments.simple(name) }) { throw Refusal("There is a version called “\(other.name)” already. Open it, or choose another name.") }
            if let after, !session.steps.contains(where: { $0.id == after }) { throw Refusal("There is no step \(after) in this version.") }
            let old = version(of: session)?.name ?? ""
            guard desk.startVersion(named: name, after: after) else { throw busy }
            return "“\(version(of: desk.session)?.name ?? "")” is open now. It begins \(after.map { "with the steps up to \($0)" } ?? "as the song is right now"), and “\(old)” stays as it is. What you change from here on belongs to the new one."
        case "open":
            let wanted = try find(version: arguments.require("name", name), in: session)
            guard wanted.id != session.version else { return "“\(wanted.name)” is open already." }
            guard desk.openVersion(wanted.id) else { throw busy }
            return "“\(wanted.name)” is open now. \(shape(of: desk.form, desk)) Read it with session_get before you change it."
        case "rename":
            let wanted = try arguments.text("version").map { try find(version: $0, in: session) } ?? version(of: session)!, name = try arguments.require("name", name)
            desk.renameVersion(wanted.id, to: name)
            return "“\(wanted.name)” is called “\(name)” now."
        default: throw Refusal("action should be new, open or rename. Only the person can throw a version away.")
        }
    }

    static func version(of session: Session) -> Version? { session.versions.first { $0.id == session.version } }

    static func find(version name: String, in session: Session) throws -> Version {
        let wanted = Arguments.simple(name), names = session.versions.map(\.name)
        if let version = session.versions.first(where: { Arguments.simple($0.name) == wanted }) { return version }
        throw Refusal("There is no version called \(name). The versions are \(join(names.map { "“\($0)”" })).")
    }

    /// What there is beside the version that is open.
    static func versions(of session: Session) -> String? {
        guard session.versions.count > 1 else { return nil }
        let others = session.versions.filter { $0.id != session.version }.map { version in
            let shared = session.shared(with: version.id), all = session.steps(of: version.id).count
            return "“\(version.name)” (\(all) steps, the first \(shared) of them the same)"
        }
        return "This is the version “\(version(of: session)?.name ?? "")”. The others: \(others.joined(separator: ", ")). version_set opens one of them."
    }
}
