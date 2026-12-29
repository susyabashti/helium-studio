import Foundation
import HeliumSong
import HeliumStage
import Observation

/// What a hand does with the whole song: its parts, and the blocks that lie on its tracks.
@MainActor @Observable
final class SongEditor {
    private let studio: Studio
    /// The song as it lies there, or what the hand is turning it into.
    var sheet: Sheet { hand?.sheet ?? known }
    private var known: Sheet
    private var form: SongForm
    /// What could become of a song that is nothing but a loop.
    private(set) var idea: Sheet?

    init(in studio: Studio) {
        self.studio = studio
        (form, known) = (studio.form, Sheet(studio.form))
        look(at: studio.form)
        studio.onBeat = { [weak self] in self?.follow() }
    }

    /// Somebody has changed the song, or it is another one.
    func catchUp() {
        guard form != studio.form else { return }
        if hand?.hasMoved == true { hand = nil }
        look(at: studio.form)
        switch choice {
        case .blocks(let spots):
            let left = spots.filter { known[$0] != nil }
            choice = left.isEmpty ? nil : .blocks(left)
        case .part(let turn): choice = known.parts.indices.contains(turn) ? .part(turn) : nil
        case .gap(let lane, let beats): if known.lanes[lane]?.contains(where: { $0.start < beats.upperBound && $0.end > beats.lowerBound }) == true { choice = nil }
        case nil: break
        }
        if let touched, known[touched] == nil { self.touched = nil }
        other = findOther()
        settle()
    }

    private func look(at new: SongForm) {
        (form, known, idea) = (new, Sheet(new), nil)
        let changes = new.isLoop ? new.arranged(from: Self.beyond) : []
        guard !changes.isEmpty else { return }
        var whole = new
        for change in changes { whole.apply(change) }
        idea = Sheet(whole)
    }

    /// The numbers of sections that nobody has made yet.
    private static let beyond = 1 << 30

    // MARK: - What can be seen

    /// Points per beat. Nil shows the whole song.
    private var zoom: Double?
    private var start = 0.0
    private var width = 800.0
    private(set) var glide = SongSheet.Glide(SongSheet.Window(start: 0, span: Song.beats))
    /// The window is on its way.
    private(set) var isGliding = false
    private var arrival: Task<Void, Never>?

    /// Where the window is, or where it is going.
    var window: SongSheet.Window { glide.to }
    var isZoomed: Bool { zoom != nil }
    /// Points per beat, once it is there.
    var pace: Double { width / window.span }
    /// Room for the button that adds a part.
    static let plus = 42.0
    private static let widest = 90.0

    nonisolated static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// The song as the stage has to draw it.
    var picture: SongSheet {
        var picture = SongSheet(sheet, form) { [glide] in glide.window(at: Self.now) }
        (picture.touched, picture.isHeld, picture.idea) = (touched, hand?.hasMoved == true, idea)
        if case .blocks(let spots) = hand?.choice ?? choice { picture.picked = Set(spots) }
        return picture
    }

    private var whole: SongSheet.Window {
        let length = max(idea?.length ?? known.length, Song.beatsPerBar)
        return SongSheet.Window(start: 0, span: idea == nil ? length * width / max(width - Self.plus, 1) : length)
    }

    /// The window that the song has room in.
    func fit(_ width: Double) {
        guard width > 1, width != self.width else { return }
        self.width = width
        settle(isNow: true)
    }

    private func settle(isNow: Bool = false) {
        guard hand?.hasMoved != true else { return }
        let whole = whole
        if let zoom, zoom <= width / whole.span * 1.001 { self.zoom = nil }
        var goal = whole
        if let zoom {
            goal.span = width / zoom
            start = min(max(start, 0), max(whole.span - goal.span, 0))
            goal.start = start
        } else {
            start = 0
        }
        if isNow { return glide = SongSheet.Glide(goal) }
        guard goal != window else { return }
        glide.move(to: goal, at: Self.now)
        isGliding = true
        arrival?.cancel()
        arrival = Task {
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { isGliding = false }
        }
    }

    func showAll() {
        zoom = nil
        settle()
    }

    /// Comes closer, or goes further away. What is at `x` stays where it is.
    func zoom(by factor: Double, at x: Double? = nil, isNow: Bool = false) {
        let x = x ?? width / 2, beat = window.start + x / pace, wanted = min(max(pace * factor, 1), Self.widest)
        zoom = wanted
        start = beat - x / wanted
        settle(isNow: isNow)
    }

    func scroll(by points: Double) {
        guard isZoomed else { return }
        start = window.start + points / pace
        settle(isNow: true)
    }

    /// Turns the page before the needle leaves it.
    private func follow() {
        guard isZoomed, studio.view == .song, studio.isPlaying, hand == nil else { return }
        let place = studio.place, window = window
        guard place < window.start || place > window.start + window.span * 0.86, place < known.length else { return }
        start = place - window.span * 0.12
        settle()
    }

    // MARK: - What is chosen

    enum Choice: Hashable {
        /// The first one is the one that was chosen first.
        case blocks([Sheet.Spot])
        /// A part, by its place in the song.
        case part(Int)
        /// Room on a track in which something could play.
        case gap(Lane, Range<Double>)
    }

    private(set) var choice: Choice? { didSet { if choice != oldValue { other = findOther() } } }
    /// The block under the pointer.
    private(set) var touched: Sheet.Spot?

    func choose(_ choice: Choice?) { self.choice = choice }

    /// A block, unless it is one of those that are chosen already.
    func choose(_ spot: Sheet.Spot) { if !spots.contains(spot) { choice = .blocks([spot]) } }

    /// Everything on a track, or nothing if that is chosen already.
    func choose(track lane: Lane) {
        let all = (known.lanes[lane] ?? []).map { Sheet.Spot(lane, at: $0.start) }
        choice = all.isEmpty || choice == .blocks(all) ? nil : .blocks(all)
    }

    private var spots: [Sheet.Spot] { if case .blocks(let spots) = choice { spots } else { [] } }
    private var part: Int? { if case .part(let turn) = choice { turn } else { nil } }

    func name(of lane: Lane) -> String { form.sections.lazy.compactMap { $0.loop.tracks[lane]?.name }.first ?? "\(lane)" }

    /// What it is about, for whoever is asked to change something there.
    var pointing: String? {
        switch choice {
        case .blocks(let spots):
            let blocks = spots.compactMap { spot in known[spot].map { (spot.lane, $0) } }
            guard !blocks.isEmpty else { return nil }
            return blocks.prefix(12).map { "\(name(of: $0)), \(describe($1.start..<$1.end))" }.joined(separator: "; ") + (blocks.count > 12 ? "; and \(blocks.count - 12) more" : "")
        case .part(let turn): return known.parts.indices.contains(turn) ? "the part “\(known.parts[turn].name)”, \(describe(known.parts[turn].start..<known.parts[turn].end))" : nil
        case .gap(let lane, let beats): return "an empty stretch on the track \(name(of: lane)), \(describe(beats))"
        case nil: return nil
        }
    }

    /// Where that is, both in the whole song and in its section.
    private func describe(_ beats: Range<Double>) -> String {
        let turn = known.part(at: beats.lowerBound), part = known.parts[turn]
        return "\(Self.bars(beats)) of the song (section \(form.section(in: turn).id) “\(part.name)”, beats \(Self.count(beats.lowerBound - part.start)) to \(Self.count(beats.upperBound - part.start)))"
    }

    /// Bars are counted from 1.
    static func bars(_ beats: Range<Double>) -> String {
        let first = Int(beats.lowerBound / Song.beatsPerBar) + 1, last = Int((beats.upperBound / Song.beatsPerBar - 0.001).rounded(.up))
        return last > first ? "bars \(first) to \(last)" : "bar \(first)"
    }

    private static func count(_ beats: Double) -> String { beats.formatted(.number.precision(.fractionLength(0...2)).grouping(.never)) }

    static func length(_ beats: Double) -> String {
        let bars = beats / Song.beatsPerBar
        return bars == bars.rounded() ? "\(Int(bars)) \(bars == 1 ? "bar" : "bars")" : "\(count(beats)) \(beats == 1 ? "beat" : "beats")"
    }

    // MARK: - The hand

    enum Grip { case move, start, end }

    private struct Hand {
        enum Kind {
            case block(Sheet.Spot, Grip, all: [Sheet.Spot])
            case gap(Lane)
            case part(Int, isEnd: Bool)
        }

        var kind: Kind
        /// Where it took hold.
        var beat: Double
        var hasMoved = false
        var sheet: Sheet?
        var choice: Choice?
        /// What letting go does.
        var finish: (() -> Void)?
    }

    private var hand: Hand?
    var isDragging: Bool { hand?.hasMoved == true }
    /// The part that the hand holds.
    var heldPart: Int? { if hand?.hasMoved == true, case .part(let turn) = hand?.choice { turn } else { nil } }
    /// The stretch that the hand has drawn so far, or the one that is chosen.
    var gap: (lane: Lane, beats: Range<Double>)? { if case .gap(let lane, let beats) = hand?.choice ?? choice { (lane, beats) } else { nil } }

    /// A beat if there is room for that, or else a bar.
    var unit: Double { pace > 13 ? 1 : Song.beatsPerBar }
    private func snapped(_ beats: Double) -> Double { (beats / unit).rounded() * unit }

    /// The block at a place, and what the hand would do with it. At its ends, it makes it longer or shorter.
    func find(_ beat: Double, on lane: Lane) -> (spot: Sheet.Spot, grip: Grip)? {
        guard let block = known.lanes[lane]?.first(where: { $0.start <= beat && beat < $0.end }) else { return nil }
        let near = block.length * pace < 26 ? 0 : 9 / pace
        return (Sheet.Spot(lane, at: block.start), beat - block.start < near ? .start : block.end - beat < near ? .end : .move)
    }

    func point(at beat: Double?, on lane: Lane?) {
        let spot = beat.flatMap { beat in lane.flatMap { find(beat, on: $0)?.spot } }
        if touched != spot { touched = spot }
    }

    func press(at beat: Double, on lane: Lane) {
        guard studio.room == nil, beat >= 0 else { return }
        catchUp()
        if let (spot, grip) = find(beat, on: lane) {
            hand = Hand(kind: .block(spot, grip, all: spots.contains(spot) ? spots : [spot]), beat: beat)
        } else if known.lanes[lane] != nil || form.sections.contains(where: { $0.loop.tracks[lane] != nil }) {
            hand = Hand(kind: .gap(lane), beat: beat)
        }
    }

    func press(part turn: Int, at beat: Double, isEnd: Bool) {
        guard studio.room == nil, known.parts.indices.contains(turn) else { return }
        catchUp()
        hand = Hand(kind: .part(turn, isEnd: isEnd), beat: beat)
    }

    func pull(to beat: Double, on lane: Lane?, copying: Bool = false) {
        guard var now = hand else { return }
        if !now.hasMoved {
            var isElsewhere = false
            if case .block(let spot, .move, _) = now.kind, let lane, lane != spot.lane { isElsewhere = true }
            guard isElsewhere || abs(beat - now.beat) * pace >= 5 else { return }
            now.hasMoved = true
        }
        switch now.kind {
        case .block(let spot, .move, let all):
            guard let block = known[spot] else { return }
            let way = max(snapped(beat - now.beat), -(all.map(\.start).min() ?? 0))
            let goal = lane.flatMap { $0 != spot.lane && all.count == 1 && swaps(spot.lane, $0) ? $0 : nil }
            var new = known
            let spots = new.move(all, by: way, to: goal, copying: copying)
            let what = all.count > 1 ? "\(all.count) blocks" : name(of: spot.lane)
            let did = goal.map { "\(says(name(of: $0), "plays", "play")) what \(name(of: spot.lane)) \(copying ? says("", "plays", "play", like: name(of: spot.lane)) : "played")" } ?? "\(copying ? "Copied" : "Moved") \(what) to bar \(bar(block.start + way))"
            hold(&now, way == 0 && goal == nil ? nil : new, .blocks(spots), did)
        case .block(let spot, let grip, _):
            guard let block = known[spot] else { return }
            let way = snapped(beat - now.beat)
            let from = grip == .start ? min(max(block.start + way, 0), block.end - min(unit, block.length)) : block.start, to = grip == .end ? max(block.end + way, block.start + min(unit, block.length)) : block.end
            var new = known
            let now2 = new.stretch(spot, from: from, to: to), length = new[now2]?.length ?? block.length
            hold(&now, new == known ? nil : new, .blocks([now2]), "\(says(name(of: spot.lane), "plays", "play")) for \(Self.length(length))")
        case .gap(let lane):
            let bar = Song.beatsPerBar, from = max((min(now.beat, beat) / bar).rounded(.down) * bar, 0), to = (max(now.beat, beat) / bar).rounded(.up) * bar
            now.choice = room(on: lane, from: from, to: max(to, from + bar), around: now.beat).map { .gap(lane, $0) }
            now.finish = { [choice = now.choice] in self.choose(choice) }
        case .part(let turn, isEnd: true):
            let part = known.parts[turn], bar = Song.beatsPerBar, length = min(max(((part.length + beat - now.beat) / bar).rounded() * bar, bar), Song.lengths.upperBound)
            now.choice = .part(turn)
            let changes = lengthening(turn, to: length)
            now.sheet = length == part.length ? nil : trial(changes)
            now.finish = { [choice = now.choice] in
                self.choose(choice)
                if length != part.length { self.arrange("\(part.name) is \(Self.length(length)) long", changes) }
            }
        case .part(let turn, isEnd: false):
            let place = known.part(at: max(beat, 0))
            var order = form.order
            order.insert(order.remove(at: turn), at: place)
            now.choice = .part(place)
            now.sheet = place == turn ? nil : trial([.order(order)])
            now.finish = {
                self.choose(.part(place))
                self.studio.move(turn, to: place)
                self.catchUp()
            }
        }
        hand = now
    }

    private func hold(_ hand: inout Hand, _ new: Sheet?, _ choice: Choice, _ did: String) {
        (hand.sheet, hand.choice) = (new, choice)
        hand.finish = { new.map { self.commit(did, $0, choice) } ?? self.choose(choice) }
    }

    private func trial(_ changes: [Change]) -> Sheet {
        var form = form
        for change in changes { form.apply(change) }
        return Sheet(form)
    }

    /// Without any movement it was a click. With `adding`, the others stay chosen.
    func letGo(adding: Bool = false) {
        guard let now = hand else { return }
        hand = nil
        if now.hasMoved {
            now.finish?()
            return settle()
        }
        switch now.kind {
        case .block(let spot, _, _) where adding:
            let left = spots.contains(spot) ? spots.filter { $0 != spot } : spots + [spot]
            choice = left.isEmpty ? nil : .blocks(left)
        case .block(let spot, _, _): choice = choice == .blocks([spot]) ? nil : .blocks([spot])
        case .part(let turn, _): choice = choice == .part(turn) ? nil : .part(turn)
        case .gap(let lane):
            let new = room(on: lane, from: (now.beat / Song.beats).rounded(.down) * Song.beats, to: nil, around: now.beat).map { Choice.gap(lane, $0) }
            if case .gap = choice { choice = choice == new ? nil : new } else { choice = choice == nil ? new : nil }
        }
    }

    func cancel() { hand = nil }

    /// From the drag to what is chosen, and from there to nothing. Answers whether there was anything.
    func stepOut() -> Bool {
        if hand != nil { cancel() } else if choice != nil { choice = nil } else { return false }
        return true
    }

    /// What is free on a track around a beat, in whole bars. Four bars of it, unless somebody drew more.
    private func room(on lane: Lane, from: Double, to: Double?, around beat: Double) -> Range<Double>? {
        let blocks = known.lanes[lane] ?? [], left = blocks.map(\.end).filter { $0 <= beat + 0.001 }.max() ?? 0
        let end = max(known.length, from + Song.beatsPerBar), right = min(end, blocks.map(\.start).filter { $0 > beat }.min() ?? end)
        let start = max(left, from), stop = min(to ?? from + Song.beats, right)
        return start < stop ? start..<stop : nil
    }

    /// Whether one track can play what is on the other.
    private func swaps(_ a: Lane, _ b: Lane) -> Bool {
        func kind(_ lane: Lane) -> Int? {
            form.sections.lazy.compactMap { $0.loop.tracks[lane]?.instrument }.first.map { !$0.playsNotes ? $0 == .audio ? 1 : 2 : $0.isKit ? 3 : $0.isPercussion ? 4 : 5 }
        }
        return kind(a) != nil && kind(a) == kind(b)
    }

    private func bar(_ beat: Double) -> Int { Int((beat / Song.beatsPerBar + 0.001).rounded(.down)) + 1 }

    /// “The bass plays”, but “the drums play”.
    private func says(_ name: String, _ one: String, _ many: String, like other: String? = nil) -> String {
        let word = (other ?? name).lowercased(), isMany = word.hasSuffix("s") && !["ss", "us", "is"].contains(where: word.hasSuffix)
        return name.isEmpty ? isMany ? many : one : "\(name) \(isMany ? many : one)"
    }

    // MARK: - Changes

    private func commit(_ did: String, _ new: Sheet, _ choice: Choice?, isMore: Bool = false) {
        let changes = known.changes(to: new, in: form, next: studio.session.nextSection)
        self.choice = choice
        guard !changes.isEmpty else { return }
        studio.lay(did, changes, isMore: isMore)
        catchUp()
    }

    private func arrange(_ did: String, _ changes: [Change]) {
        studio.arrange(did, changes)
        catchUp()
    }

    /// The song with a section of its own for every place in it, so that one of them can be changed without the others.
    private var own: (form: SongForm, changes: [Change], next: SongForm.Section.ID) {
        let next = studio.session.nextSection
        guard !form.isUnrolled else { return (form, [], next) }
        var own = form
        own.apply(.unroll(from: next))
        return (own, [.unroll(from: next)], (own.sections.map(\.id).max() ?? next) + 1)
    }

    private func lengthening(_ turn: Int, to length: Double) -> [Change] {
        let own = own
        return own.changes + [Change.length(length).within(own.form.section(in: turn).id)]
    }

    /// What there is to do with whatever is chosen.
    var canCut: Bool { let beat = needle; return spots.contains { spot in known[spot].map { $0.start < beat && $0.end > beat } ?? false } }
    /// Blocks are cut on a beat.
    private var needle: Double { studio.place.rounded() }

    /// The same once more, right behind it.
    func copy() {
        if let part, known.parts.indices.contains(part) {
            let own = own, section = own.form.section(in: part)
            choice = .part(part + 1)
            return arrange("Copied \(known.parts[part].name)", own.changes + own.form.adding(own.form.freeName(like: section.name), as: own.next, like: section.id, after: part))
        }
        let blocks = spots.compactMap { known[$0] }
        guard let first = blocks.map(\.start).min(), let last = blocks.map(\.end).max() else { return }
        var new = known
        let there = new.move(spots, by: last - first, copying: true)
        commit("Copied \(spots.count > 1 ? "\(spots.count) blocks" : name(of: spots[0].lane))", new, .blocks(there))
    }

    /// Makes two blocks of one at the needle.
    func cut() {
        guard canCut else { return }
        let beat = needle
        var new = known
        new.split(spots, at: beat)
        commit("Cut \(spots.count > 1 ? "\(spots.count) blocks" : name(of: spots[0].lane)) at bar \(bar(beat))", new, .blocks(spots))
    }

    func remove() {
        switch choice {
        case .blocks(let spots):
            guard let first = spots.first else { return }
            var new = known
            new.remove(spots)
            commit(spots.count > 1 ? "Took out \(spots.count) blocks" : "Took out \(name(of: first.lane)) from bar \(bar(first.start))", new, nil)
        case .part(let turn):
            guard known.parts.count > 1 else { return }
            choice = nil
            studio.removeTurn(turn)
            catchUp()
        case .gap, nil: break
        }
    }

    /// One step to the left or to the right.
    func nudge(_ way: Double) {
        guard hand == nil, let first = spots.first, let start = spots.map(\.start).min(), start + way * unit >= 0, way != 0 else { return }
        var new = known
        let there = new.move(spots, by: way * unit)
        commit("Moved \(spots.count > 1 ? "\(spots.count) blocks" : name(of: first.lane)) to bar \(bar(first.start + way * unit))", new, .blocks(there), isMore: true)
    }

    /// All the places in which the same is played.
    var alike: [Sheet.Spot] { spots.count == 1 ? known.alike(spots[0]) : [] }
    func chooseAlike() { if !alike.isEmpty { choice = .blocks(alike) } }

    // MARK: - An empty stretch

    /// Something that the track plays elsewhere.
    struct Phrase: Identifiable {
        let id: Int
        let name: String
        let block: Block
    }

    /// What could play in the stretch that is chosen: what the track plays in other places, three of them at most.
    var phrases: [Phrase] {
        guard case .gap(let lane, _) = choice else { return [] }
        var found: [Block] = []
        for block in known.lanes[lane] ?? [] where found.count < 3 && !found.contains(where: { $0.isLike(block) }) { found.append(block) }
        let parts = found.map { known.parts[known.part(at: $0.start)].name }
        return found.enumerated().map { index, block in
            Phrase(id: index, name: parts.count { $0 == parts[index] } == 1 ? "As in \(parts[index])" : "As in bar \(bar(block.start))", block: block)
        }
    }

    func fill(with phrase: Phrase) {
        guard case .gap(let lane, let beats) = choice else { return }
        var block = phrase.block, new = known
        if let clip = block.clip, clip.every == nil { block.length = min(beats.upperBound - beats.lowerBound, max(clip.length(at: known.tempo) - block.offset, 0.5)) } else { block.length = beats.upperBound - beats.lowerBound }
        block.start = beats.lowerBound
        new.put(block, on: lane)
        commit("\(says(name(of: lane), "plays", "play")) at bar \(bar(block.start)), \(phrase.name.prefix(1).lowercased() + phrase.name.dropFirst())", new, .blocks([Sheet.Spot(lane, at: block.start)]))
    }

    // MARK: - Parts

    /// The part is this many beats longer.
    func lengthen(by beats: Double) {
        guard let part, known.parts.indices.contains(part) else { return }
        let old = known.parts[part], length = min(max(old.length + beats, Song.beatsPerBar), Song.lengths.upperBound)
        guard length != old.length else { return }
        arrange("\(old.name) is \(Self.length(length)) long", lengthening(part, to: length))
    }

    func rename(to name: String) {
        guard let part, known.parts.indices.contains(part) else { return }
        studio.renameSection(known.parts[part].section, to: name)
        catchUp()
    }

    /// One more part at the end, in which nothing plays yet.
    func addPart() {
        let own = own, name = own.form.freeName(like: "Part \(own.form.sections.count + 1)")
        choice = nil
        arrange("Added a part", own.changes + [.addSection(own.next, name: name, like: nil), Change.length(8 * Song.beatsPerBar).within(own.next)])
        choice = .part(known.parts.count - 1)
    }

    /// The same part in another version of the song, if it is another one there.
    private(set) var other: (version: String, changes: [Change])?

    private func findOther() -> (version: String, changes: [Change])? {
        guard case .part(let turn) = choice, known.parts.indices.contains(turn), studio.session.versions.count > 1 else { return nil }
        for version in studio.session.versions where version.id != studio.session.version {
            if let changes = form.taking(known.parts[turn].section, from: studio.session.form(of: version.id)) { return (version.name, changes) }
        }
        return nil
    }

    func takeFromOther() {
        guard let part, let other else { return }
        arrange("\(known.parts[part].name) is the one from “\(other.version)”", other.changes)
    }

    /// Opens what a block plays in the studio, where its notes can be changed.
    func open(_ spot: Sheet.Spot) {
        guard let block = known[spot] else { return }
        hand = nil
        let turn = known.part(at: block.start), start = known.parts[turn].start
        if turn != studio.turn { studio.go(to: turn) }
        studio.showStudio(opening: spot.lane, at: max(block.start - start, 0))
    }

    func openPart(_ turn: Int) {
        hand = nil
        if turn != studio.turn { studio.go(to: turn) }
        studio.view = .studio
    }

    // MARK: - The needle

    /// Goes to the beat under the pointer, or to its bar if there is no room for beats.
    func seek(to beat: Double) {
        guard beat < known.length else { return }
        studio.seek(toSong: max((beat / unit).rounded(.down) * unit, 0))
    }

    /// The needle follows the hand, as long as nobody has to hear that.
    func scrub(to beat: Double) {
        let goal = max((min(beat, known.length - 0.001) / unit).rounded(.down) * unit, 0)
        if !studio.isPlaying, goal != studio.place { seek(to: goal) }
    }

    /// Goes round in the part that is chosen, or in the one that plays.
    func setLooping(_ isOn: Bool) {
        studio.setLooping(isOn)
        if isOn, let part, part != studio.turn { studio.go(to: part) }
    }

    /// From where to where the song goes round.
    var round: Range<Double>? {
        guard studio.isLooping, !form.isLoop, known.parts.indices.contains(studio.turn) else { return nil }
        return known.parts[studio.turn].start..<known.parts[studio.turn].end
    }

    func makeSong() {
        choice = nil
        studio.makeSong()
        catchUp()
    }
}
