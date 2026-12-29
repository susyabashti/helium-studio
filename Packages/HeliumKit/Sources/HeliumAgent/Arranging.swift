import HeliumSong

// A song out of a loop: its sections, the order they are played in, and how the song is played.

extension Tools {
    // MARK: - Sections

    @MainActor
    static func sectionAdd(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let form = desk.form, wanted = try arguments.require("name", arguments.text("name")), like = try arguments.text("like")
        let isEmpty = like.map { ["none", "nothing", "empty"].contains(Arguments.simple($0)) } == true && form.section(called: like!) == nil
        let model = isEmpty ? nil : try like.map { try find(section: $0, in: form) } ?? form.section(in: desk.turn)
        let last = try arguments.text("after").map { try find(section: $0, in: form) }, times = try times(arguments.number("times", in: 1...Double(SongForm.times.upperBound)) ?? 1)
        let length = try length(arguments)
        guard form.order.count < SongForm.longest else { throw Refusal("The song has \(form.order.count) parts already, and more than that don't fit.") }

        let id = desk.session.nextSection, name = form.freeName(like: wanted)
        var changes = form.adding(name, as: id, like: model?.id, after: last.flatMap { last in form.order.lastIndex { $0.section == last.id } }), new = form
        for change in changes { new.apply(change) }
        if times > 1, let turn = new.turn(of: id) {
            var order = new.order
            order[turn].times = times
            changes.append(.order(order))
        }
        if let length { changes.append(Change.length(length).within(id)) }
        let step = desk.add(did: try arguments.text("caption") ?? "Added “\(name)”", changes), after = desk.form
        var text = "Step \(step.id): added “\(name)”"
        text += model.map { ", which starts as a copy of “\(after[$0.id]?.name ?? $0.name)”." } ?? ". It has all of the tracks, and nothing for them to play yet."
        if let section = after[id], length != nil || section.loop.length != Song.beats { text += " It is \(bars(section.loop.length)) long, beats 0 to \(section.loop.length.plain)." }
        if name != wanted { text += " There is a “\(wanted)” already. To play that one again, use order_set." }
        if let old = form.sections.first, let now = after[old.id]?.name, now != old.name { text += " The loop you had is called “\(now)” now." }
        return "\(text) The song goes \(order(of: after)). \(desk.whenHeard(in: after[id].map { [$0] } ?? []))"
    }

    @MainActor
    static func sectionSet(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let form = desk.form, section = try arguments.text("section").map { try find(section: $0, in: form) } ?? form.section(in: desk.turn), song = section.loop
        if try arguments.flag("remove") == true {
            guard form.sections.count > 1 else { throw Refusal("“\(section.name)” is all there is. Take out tracks with track_remove, or start a new song with session_new.") }
            let step = desk.add(did: try arguments.text("caption") ?? "Without “\(section.name)”", [.removeSection(section.id)])
            return "Step \(step.id): took out “\(section.name)”. The song goes \(order(of: desk.form)). \(desk.whenHeard())"
        }

        func lanes(_ name: String) throws -> [Lane]? { try arguments.list(name)?.compactMap(\.text).map { try find($0, in: song) } }
        let play = try lanes("play"), rest = try lanes("rest") ?? [], names = { (lanes: [Lane]) in join(lanes.compactMap { song.tracks[$0]?.name }) }
        if let both = rest.first(where: { play?.contains($0) == true }) { throw Refusal("\(names([both])) can't play and rest at the same time.") }
        var changes: [Change] = [], did: [String] = []
        if let name = try arguments.text("name"), name != section.name {
            if let other = form.sections.first(where: { $0.id != section.id && Arguments.simple($0.name) == Arguments.simple(name) }) { throw Refusal("There is a section called \(other.name) already.") }
            changes.append(.renameSection(section.id, name))
            did.append("“\(section.name)” is called “\(name)” now")
        }
        if let length = try length(arguments), length != song.length {
            changes.append(Change.length(length).within(section.id))
            did.append("“\(section.name)” is \(bars(length)) long now, beats 0 to \(length.plain)")
        }
        if let name = try arguments.text("from_version") {
            let version = try find(version: name, in: desk.session)
            guard version.id != desk.session.version else { throw Refusal("“\(version.name)” is the version that is open.") }
            guard try arguments.text("like") == nil, play == nil, rest.isEmpty, did.isEmpty else { throw Refusal("from_version brings the whole section back, so pass nothing else with it.") }
            guard let taken = form.taking(section.id, from: desk.session.form(of: version.id)) else { throw Refusal("“\(section.name)” is the same in “\(version.name)”, or it isn't there.") }
            changes += taken
            did.append("“\(section.name)” is the one from “\(version.name)” now")
        }
        if let like = try arguments.text("like") {
            let other = try find(section: like, in: form)
            guard other.id != section.id else { throw Refusal("like should be another section than the one you change.") }
            let players = play ?? Lane.allCases.filter { other.loop.tracks[$0]?.isPlaying == true && !rest.contains($0) }
            if let silent = players.first(where: { form.copying($0, from: other.id, to: section.id) == nil }) { throw Refusal("\(names([silent])) has nothing to play in “\(other.name)”.") }
            changes += players.compactMap { form.copying($0, from: other.id, to: section.id) }
            if play == nil { changes.append(Change.chords(other.loop.chords).within(section.id)) }
            did.append("\(play == nil ? "everything" : names(players)) \(play == nil || players.count == 1 ? "plays" : "play") the same as in “\(other.name)”")
        } else if let play {
            if let silent = play.first(where: { song.tracks[$0]?.hasContent != true }) {
                throw Refusal("\(names([silent])) has nothing to play in “\(section.name)” yet. Write it with notes_write, or pass like with the section it should play the same as in.")
            }
            changes += play.map { Change.rest($0, false).within(section.id) }
            did.append("\(names(play)) \(play.count == 1 ? "plays" : "play")")
        }
        if !rest.isEmpty {
            changes += rest.map { Change.rest($0, true).within(section.id) }
            did.append("\(names(rest)) \(rest.count == 1 ? "rests" : "rest")")
        }
        guard !did.isEmpty else { throw Refusal("Say what to change: bars, name, rest, play, like, from_version or remove.") }
        // Some of it says the name already.
        let what = did.joined(separator: ", and "), now = (try arguments.text("name")) ?? section.name, place = form.sections.count == 1 || did.count == 1 && did[0].hasPrefix("“\(section.name)”") ? "" : " in “\(now)”"
        let step = desk.add(did: try arguments.text("caption") ?? "\(what)\(place)".capitalizedStart, changes)
        return "Step \(step.id): \(what)\(place). \(desk.whenHeard(in: desk.form[section.id].map { [$0] } ?? []))"
    }

    private static func length(_ arguments: Arguments) throws -> Double? {
        let most = Song.lengths.upperBound / Song.beatsPerBar
        guard let bars = try arguments.number("bars", in: 1...most) else { return nil }
        guard bars == bars.rounded() else { throw Refusal("bars should be a whole number from 1 to \(most.plain).") }
        return bars * Song.beatsPerBar
    }

    // MARK: - The order

    @MainActor
    static func orderSet(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let form = desk.form, entries = try arguments.require("order", arguments.list("order"))
        guard (1...SongForm.longest).contains(entries.count) else { throw Refusal("order should have between 1 and \(SongForm.longest) entries.") }
        let turns = try entries.map { entry in
            var name = (entry["section"] ?? entry["name"])?.text ?? entry.text ?? "", number = entry["times"]?.number ?? 1
            // Some write “Chorus x2”.
            if form.section(called: name)?.name != name, let found = name.firstMatch(of: /^(.+?)\s*[x×*]\s*(\d+)$/.ignoresCase()) { (name, number) = (String(found.1), Double(found.2) ?? 1) }
            return SongForm.Turn(try find(section: name, in: form).id, times: try times(number))
        }
        let forgotten = form.sections.filter { section in !turns.contains { $0.section == section.id } }.map { "“\($0.name)”" }
        let step = desk.add(did: try arguments.text("caption") ?? "Another order", [.order(turns)]), after = desk.form
        var text = "Step \(step.id): the song goes \(order(of: after)), which takes \(time(after.seconds))."
        if !forgotten.isEmpty { text += " \(join(forgotten)) \(forgotten.count == 1 ? "was" : "were") not in your list and \(forgotten.count == 1 ? "comes" : "come") last. Take out what the song doesn't need with section_set and remove." }
        return text + (desk.isLooping ? " Right now “\(after.section(in: desk.turn).name)” goes round and round. To hear the song from its start to its end, call playback_set with mode song and action start_over." : "")
    }

    private static func times(_ number: Double) throws -> Int {
        guard SongForm.times.contains(Int(number.rounded())), number == number.rounded() else { throw Refusal("times should be a whole number from \(SongForm.times.lowerBound) to \(SongForm.times.upperBound).") }
        return Int(number)
    }

    // MARK: - Playing it

    @MainActor
    static func playbackSet(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let form = desk.form, section = try arguments.text("section").map { try find(section: $0, in: form) }, mode = try arguments.text("mode"), action = try arguments.text("action")
        guard [nil, "play", "pause", "start_over", "replay"].contains(action) else { throw Refusal("action should be play, pause, start_over or replay.") }
        guard [nil, "loop", "song"].contains(mode) else { throw Refusal("mode should be loop or song.") }
        let place = try arguments.number("place", in: 1...Double(form.order.count)).map { Int($0) - 1 }, turn = place ?? section.flatMap { form.turn(of: $0.id, from: desk.turn) }
        guard action != nil || mode != nil || turn != nil else { throw Refusal("Say what to do: action, mode, section or place.") }
        if action == "replay" {
            desk.replay()
            return "The session plays from its first step, and adds one step each time round the loop."
        }
        if let mode, !form.isLoop { desk.setLooping(mode == "loop") }
        if let turn { desk.go(to: turn) } else if action == "start_over", !form.isLoop { desk.isLooping ? desk.startOver() : desk.playSong() }
        if action == "pause" { desk.pause() } else if !desk.moment.isPlaying { desk.play() }

        guard desk.moment.isPlaying else { return "The song is paused\(turn.map { " at “\(form.section(in: $0).name)”" } ?? "")." }
        if form.isLoop { return mode == "song" || action == "start_over" ? "The song is playing. It is a single loop so far, so it goes round until somebody stops it. section_add makes a longer song of it." : "The song is playing." }
        let name = form.section(in: desk.turn).name
        if desk.isLooping { return "“\(name)” goes round and round." }
        return action == "start_over" && turn == nil ? "The song plays from its first beat to its last, which takes \(time(form.seconds))." : "The song plays from “\(name)” on to its end."
    }

    // MARK: - Saying it

    /// How a song is put together, and where it is.
    @MainActor
    static func shape(of form: SongForm, _ desk: any Desk) -> String {
        let length = form.sections[0].loop.length
        guard !form.isLoop else { return "A loop of \(bars(length)), beats 0 to \(length.plain)." }
        let here = "“\(form.section(in: desk.turn).name)”"
        return "It goes \(order(of: form)), which takes \(time(form.seconds)). \(form.sections.allSatisfy { $0.loop.length == length } ? "Each of them is a loop of \(bars(length)), beats 0 to \(length.plain)." : "They are not equally long.") "
            + (desk.isLooping ? "\(here) goes round and round now." : desk.moment.isPlaying ? "The whole song plays, and it is in \(here) now." : "The whole song plays when it goes on.")
    }

    static func order(of form: SongForm) -> String {
        form.order.map { turn in (form[turn.section]?.name ?? "") + (turn.times == 1 ? "" : " ×\(turn.times)") }.joined(separator: ", ")
    }

    static func bars(_ beats: Double) -> String { "\((beats / Song.beatsPerBar).plain) \(beats == Song.beatsPerBar ? "bar" : "bars")" }

    /// Minutes and seconds.
    static func time(_ seconds: Double) -> String {
        let seconds = Int(seconds.rounded())
        return "\(seconds / 60):\(seconds % 60 < 10 ? "0" : "")\(seconds % 60)"
    }
}

private extension String {
    var capitalizedStart: String { prefix(1).uppercased() + dropFirst() }
}
