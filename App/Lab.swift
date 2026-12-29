import Foundation
import HeliumSong
import HeliumSound
import HeliumStage
import Observation

/// Where sounds are made. One of them is large, and everything that somebody does to it is heard at once.
@MainActor @Observable
final class Lab {
    private let studio: Studio
    private var bench: Bench { studio.bench }

    init(in studio: Studio) {
        self.studio = studio
        catchUp()
        studio.points[.sounds] = { [weak self] in self?.pointing }
        studio.offering = { [weak self] in self?.offering }
    }

    /// Where the large one is drawn, in the window.
    var frame = CGRect.zero

    // MARK: - The large one

    /// The one that is large, by what it was when somebody chose it.
    private var chosen: OwnSound.ID?
    /// What a hand is making of it.
    private var draft: OwnSound?
    var sound: OwnSound? { draft ?? chosen.flatMap { bench.sounds[$0] } }
    /// Ideas that have been seen here.
    private var ideas: Set<OwnSound.ID> = []

    /// Somebody else may have made new sounds, or changed this one.
    func catchUp() {
        let sounds = bench.sounds, new = sounds.ideas.first { !ideas.contains($0.id) }
        ideas = Set(sounds.ideas.map(\.id))
        if draft != nil { return }
        if let new, new.id != chosen { return look(at: new.id) }
        if let chosen, !sounds.all.contains(where: { $0.id == chosen }) {
            // Another version has taken its place, or it is gone.
            look(at: (sounds.all.first { $0.parent == chosen } ?? sounds.ideas.first ?? sounds.packs.first { $0.id == pack }?.sounds.first ?? sounds.kept.first)?.id)
        } else if chosen == nil {
            look(at: sounds.all.first?.id)
        }
        if let pack, !sounds.packs.contains(where: { $0.id == pack }) { self.pack = nil }
        show()
    }

    private func look(at id: OwnSound.ID?) {
        (chosen, draft, undone) = (id, nil, [])
        show()
    }

    func choose(_ id: OwnSound.ID) {
        if id != chosen { look(at: id) }
        hear()
    }

    // MARK: - Hearing and seeing

    /// How many steps higher or lower than usual the keys play.
    static let keys = [-12, -9, -7, -5, -2, 0, 2, 3, 5, 7, 10, 12, 15]

    /// Plays it. A kit has a key for each of its drums, and everything else is played higher or lower.
    func hear(_ steps: Int = 0) {
        guard let sound else { return }
        bench.audition([sound], key: sound.kind == .kit ? nil : sound.home + steps)
    }

    /// One drum of a kit.
    func hear(_ hit: OwnSound.Hit) {
        guard let sound, let drum = hit.drum else { return }
        bench.audition([sound], key: drum.pitch)
    }

    /// What the large one looks like, and since when it is heard.
    private(set) var portrait: Portrait?
    private var painter: Task<Void, Never>?
    /// What sounds look like that have been seen before.
    private var portraits: [OwnSound.ID: Portrait] = [:]
    private var isDrawing = false

    /// Draws the large one anew. The old picture stays until the new one is there.
    private func show() {
        painter?.cancel()
        guard let sound else { return portrait = nil }
        if let known = portraits[sound.id], draft == nil {
            if portrait != known { portrait = known }
            return
        }
        let taste = bench.taste(of: sound, key: sound.kind == .kit ? nil : sound.home), isDraft = draft != nil
        painter = Task {
            let made = Portrait.joined(await taste.value.portraits)
            guard !Task.isCancelled else { return }
            if !isDraft { portraits[sound.id] = made }
            portrait = made
        }
    }

    func portrait(of sound: OwnSound) -> Portrait? { portraits[sound.id] }

    /// Has a small picture made, one at a time. A pack can have hundreds of them, and only those that can be seen are asked for.
    func portray(_ sound: OwnSound) async {
        while isDrawing, portraits[sound.id] == nil {
            try? await Task.sleep(for: .milliseconds(20))
            if Task.isCancelled { return }
        }
        guard portraits[sound.id] == nil else { return }
        isDrawing = true
        portraits[sound.id] = await Task.detached(priority: .utility) { Portrait.joined(await Tryout.taste(sound, key: sound.kind == .kit ? nil : sound.home).portraits) }.value
        isDrawing = false
    }

    /// The sound as the stage has to draw it.
    var picture: SoundSketch {
        guard let sound, let portrait else { return SoundSketch(id: Self.nothing, portrait: .still, size: 0.4, roughness: 0, distance: 0.7, frame: frame) }
        let isHeard = bench.heard.map { $0.id == sound.id || $0.parent == sound.id && draft == nil } ?? false
        func dial(_ dial: Dial) -> Double { ((sound.dials[dial] ?? 0) + 1) / 2 }
        return SoundSketch(id: sound.id, portrait: portrait, size: dial(.size), roughness: dial(.roughness), distance: dial(.distance), frame: frame, struck: isHeard ? bench.began : nil)
    }

    private static let nothing = OwnSound.ID()

    // MARK: - The dials

    private var wait: Task<Void, Never>?

    func value(of dial: Dial) -> Double { sound?.dials[dial] ?? 0 }

    /// Hears what comes of it while the hand still holds the dial.
    func turn(_ dial: Dial, to value: Double) {
        guard var new = sound else { return }
        let value = min(max(value, -1), 1), old = new.dials[dial] ?? 0
        guard value != old else { return }
        new.dials[dial] = abs(value) < 0.03 ? nil : value                     // it holds on to the middle a little
        draft = new
        wait?.cancel()
        wait = Task {
            try? await Task.sleep(for: .milliseconds(70))
            guard !Task.isCancelled else { return }
            show()
            hear()
        }
    }

    /// The hand lets go. Only now it is another version of the sound.
    func letGo() {
        guard let draft, let old = chosen.flatMap({ bench.sounds[$0] }) else { return self.draft = nil }
        guard draft.dials != old.dials else {
            self.draft = nil
            return show()
        }
        let new = old.next { $0.dials = draft.dials }
        put(new, in: old.id)
        undone = []
    }

    /// Another version takes the place of the large one.
    private func put(_ new: OwnSound, in old: OwnSound.ID) {
        if !bench.sounds.all.contains(where: { $0.id == old }) { return }
        ideas.insert(new.id)
        (chosen, draft) = (new.id, nil)
        bench.sounds.replace(old, with: new)
        show()
    }

    /// Versions that somebody has gone back from.
    private var undone: [OwnSound] = []
    private var before: OwnSound? {
        guard let sound, let parent = bench.sounds.parent(of: sound), !bench.sounds.all.contains(where: { $0.id == parent.id }) else { return nil }
        return parent
    }

    /// What somebody has done to the packs by hand, and what they have taken back of it. The last of it is at the end.
    private var tidied: [Tidying] = []
    private var untidied: [Tidying] = []

    private struct Tidying {
        /// The sounds before and after, with the pack that was open and the one that was large before.
        var before, after: Sounds
        var pack: Pack.ID?
        var chosen: OwnSound.ID?
    }

    /// Changes the packs so that it can be undone.
    func tidy(_ change: (inout Sounds) -> Void) {
        letGo()
        var after = bench.sounds
        change(&after)
        guard after != bench.sounds else { return }
        tidied = (tidied + [Tidying(before: bench.sounds, after: after, pack: pack, chosen: chosen)]).suffix(20)
        untidied = []
        bench.sounds = after
        catchUp()
    }

    /// The last thing that happened to the packs. If something else has changed them since, there is no way back past that.
    private var lastTidying: Tidying? { tidied.last.flatMap { isAsNow($0.after) ? $0 : nil } }
    private var nextTidying: Tidying? { untidied.last.flatMap { isAsNow($0.before) ? $0 : nil } }
    private func isAsNow(_ sounds: Sounds) -> Bool { sounds.isLike(bench.sounds) }

    var canUndo: Bool { lastTidying != nil || studio.soundChange() != nil || before != nil }
    var canRedo: Bool { nextTidying != nil || studio.soundChange(isOn: false) != nil || !undone.isEmpty }

    /// The same for what an agent has done. The one that is large stays that, as what it was made from or what was made of it.
    private func setSoundChange(isOn: Bool) -> Bool {
        guard let change = studio.soundChange(isOn: !isOn) else { return false }
        let old = sound.map(bench.sounds.origins) ?? []
        studio.setSoundChange(change.id, isOn: isOn)
        ideas.formUnion(bench.sounds.ideas.map(\.id))
        if let new = bench.sounds.all.first(where: { isOn ? old.first.map(bench.sounds.origins(of: $0).contains) ?? false : old.contains($0.id) }) { look(at: new.id) }
        catchUp()
        return true
    }

    func undo() {
        if let last = lastTidying {
            untidied.append(tidied.removeLast())
            bench.sounds = last.before
            ideas.formUnion(last.before.ideas.map(\.id))
            pack = last.pack
            if last.chosen != chosen { look(at: last.chosen) }
            return catchUp()
        }
        guard !setSoundChange(isOn: false), let sound, let before else { return }
        put(before, in: sound.id)
        undone.append(sound)
        hear()
    }

    func redo() {
        if let next = nextTidying {
            tidied.append(untidied.removeLast())
            bench.sounds = next.after
            return catchUp()
        }
        guard !setSoundChange(isOn: true), let sound, let next = undone.popLast() else { return }
        put(next, in: sound.id)
        hear()
    }

    // MARK: - Keeping

    /// The pack that is open. Without any choice it is the one with the large sound in it, or the first one.
    var pack: Pack.ID?
    var openPack: Pack? { bench.sounds.packs.first { $0.id == pack } ?? chosen.flatMap(bench.sounds.pack(of:)) ?? bench.sounds.packs.first }
    var isKept: Bool { chosen.flatMap(bench.sounds.pack(of:)) != nil }

    func keep() {
        guard let sound else { return }
        letGo()
        tidy { [chosen, openPack] in $0.keep(chosen ?? sound.id, in: openPack?.id) }
        pack = bench.sounds.pack(of: chosen ?? sound.id)?.id
        if let name = openPack?.name { studio.tell("\(sound.name) is in “\(name)”") }
    }

    func rename(to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var sound, !name.isEmpty, name != sound.name else { return }
        sound.name = name
        tidy { $0.replace(sound.id, with: sound) }
    }

    func addPack() {
        tidy { sounds in _ = sounds.addPack("Pack \(sounds.packs.count + 1)") }
        pack = bench.sounds.packs.last?.id
    }

    /// Those of the open pack, or the ones that somebody looks for in all of them.
    func pads(matching search: String) -> [OwnSound] {
        let words = search.lowercased().split(separator: " ")
        guard !words.isEmpty else { return openPack?.sounds ?? [] }
        return bench.sounds.packs.flatMap { pack in pack.sounds.filter { sound in words.allSatisfy { "\(sound.name) \(sound.about) \(pack.name)".lowercased().contains($0) } } }
    }

    // MARK: - In the song

    /// The tracks that play a sound, or an older version of it.
    func players(of sound: OwnSound) -> [Lane] {
        var family: Set<OwnSound.ID> = [sound.id], next = bench.sounds.parent(of: sound)
        while let old = next, family.insert(old.id).inserted { next = bench.sounds.parent(of: old) }
        return Lane.allCases.filter { lane in studio.form.sections.contains { $0.loop.tracks[lane]?.sound.map { family.contains($0.id) } == true } }
    }

    /// The tracks that could play it, with those that play an older version of it first.
    var places: [(lane: Lane, name: String, isOld: Bool)] {
        guard let sound else { return [] }
        let old = players(of: sound)
        return Lane.allCases.reversed().compactMap { lane in
            let tracks = studio.form.sections.compactMap { $0.loop.tracks[lane] }
            guard let track = tracks.first(where: \.hasContent) ?? tracks.first, track.instrument.playsNotes, track.instrument.isKit == (sound.kind == .kit) else { return nil }
            if track.sound?.id == sound.id { return nil }
            return (lane, track.name, old.contains(lane))
        }.sorted { $0.isOld && !$1.isOld }
    }

    /// A track plays it from now on, in every section. Without one it gets a track of its own.
    func use(on lane: Lane? = nil, showing: Bool = true) {
        letGo()
        guard let sound = chosen.flatMap({ bench.sounds[$0] }) else { return }
        let form = studio.form
        if let lane {
            let name = form.sections.lazy.compactMap { $0.loop.tracks[lane]?.name }.first ?? "A track"
            _ = studio.add(did: "\(name) plays \(sound.name)", form.sections.filter { $0.loop.tracks[lane] != nil }.map { Change.sound(lane, sound).within($0.id) })
        } else {
            guard let lane = studio.song.freeLane(for: sound) else { return studio.tell("All of the tracks are in use. Choose one that should play it") }
            let choruses = form.sections.filter { $0.name.localizedCaseInsensitiveContains("chorus") }, places = form.isLoop || choruses.isEmpty ? [studio.section] : choruses
            _ = studio.add(did: "\(sound.name) plays on a new track", places.map { Change.add(lane, Track(name: sound.name, sound, notes: Self.notes(for: sound, in: $0.loop))).within($0.id) })
        }
        if showing { studio.view = .song }
    }

    /// Something simple to begin with: a hit on every fourth bar, a beat, or the chords of the song.
    private static func notes(for sound: OwnSound, in loop: Song) -> [Note] {
        let bars = max(Int(loop.length / Song.beatsPerBar), 1)
        switch sound.kind {
        case .hit: return stride(from: 0, to: bars, by: 4).map { Note(beat: Double($0) * Song.beatsPerBar, length: 1, pitch: sound.home) }
        case .kit:
            let drums = Set(sound.hits.compactMap(\.drum)), beats = Int(loop.length)
            let low = drums.contains(.kick) ? Drum.kick : nil, high = [Drum.snare, .clap, .rim].first(where: drums.contains), quick = [Drum.hat, .openHat, .cowbell].first(where: drums.contains)
            var notes: [Note] = []
            for beat in 0..<beats {
                let start = Double(beat)
                if let low { notes.append(Note(low, beat: start, length: 0.25)) }
                if let high, beat % 2 == 1 { notes.append(Note(high, beat: start, length: 0.25)) }
                if let quick { notes.append(Note(quick, beat: start + 0.5, length: 0.25, velocity: 0.7)) }
            }
            if notes.isEmpty, let only = sound.hits.lazy.compactMap(\.drum).first { notes = [Note(only, beat: 0, length: 0.25)] }
            return notes
        case .notes:
            let chords = Chord.notes(loop.chords, for: loop.length)
            guard !chords.isEmpty else { return (0..<bars).map { Note(beat: Double($0) * Song.beatsPerBar, length: Song.beatsPerBar - 0.3, pitch: sound.home) } }
            let middle = chords.map(\.pitch).sorted()[chords.count / 2], way = Int((Double(sound.home - middle) / 12).rounded()) * 12
            return chords.map { note in
                var note = note
                note.pitch += way
                return note
            }
        }
    }

    // MARK: - Beside the song

    /// The ideas that somebody can still choose from, in the order in which they were heard. They stay on the screen with their names, so
    /// that nobody has to remember them, until one of them plays in the song or they are waved away.
    var versions: [OwnSound] {
        let versions = bench.sounds.ideas.filter { !isSettled($0) }, used = versions.filter { !players(of: $0).isEmpty }
        if versions.count < 2 { return used.isEmpty && versions.contains(where: isLast) ? versions : [] }
        // An agent can put the first one into the song right away. The others are still there to compare it with.
        return used.allSatisfy { $0.id == versions[0].id && $0.id != picked } ? versions : []
    }

    /// The one that was heard last, which is the one that “Use It” means.
    var version: OwnSound? { versions.first(where: isLast) }
    /// A dial makes another one of it while it is heard.
    private func isLast(_ sound: OwnSound) -> Bool { bench.last.map { $0 == sound.id || $0 == sound.parent } == true }
    /// The one that a hand has put into the song.
    private var picked: OwnSound.ID?
    /// The request that brought one of them into the song.
    private var choice: Step.ID?

    /// Whether somebody has decided about it, or about the sound that it was made from.
    private func isSettled(_ sound: OwnSound) -> Bool {
        var next: OwnSound? = sound, seen: Set<OwnSound.ID> = []
        while let sound = next, seen.insert(sound.id).inserted {
            if bench.settled.contains(sound.id) { return true }
            next = bench.sounds.parent(of: sound)
        }
        return false
    }

    func settle() { bench.settle() }

    /// The song has changed. As long as the choice was the last thing that happened, undo brings the others back.
    func follow() {
        guard versions.isEmpty, bench.sounds.ideas.contains(where: { !isSettled($0) && !players(of: $0).isEmpty }) else { return choice = nil }
        let last = studio.session.steps.last?.request
        if let choice, last != choice { settle() }
        choice = choice ?? last
    }

    /// The track that one of the others plays on. Without one, somebody has to say where it should go.
    var home: Lane? { versions.lazy.compactMap { self.players(of: $0).first }.first }

    /// Makes it the large one, so that the places are its own.
    func pickUp() { if let version { look(at: version.id) } }

    /// Puts the version that was heard last into the song.
    func pick(on lane: Lane?) {
        guard let version else { return }
        pickUp()
        picked = version.id
        use(on: lane, showing: false)
    }

    // MARK: - For the agent

    /// What is large right now, for whoever is asked to change something about it.
    var pointing: String? { sound.map { "the sound “\($0.name)”" } }

    /// Beside the song they mean one of the versions.
    var offering: String? {
        let names = versions.map { "“\($0.name)”" }
        guard let version else { return nil }
        return "the sound “\(version.name)”" + (names.count > 1 ? ", out of \(names.formatted(.list(type: .and).locale(Locale(identifier: "en_US"))))," : "")
    }
}
