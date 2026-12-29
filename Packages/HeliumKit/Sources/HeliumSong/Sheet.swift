/// The whole song from its first beat to its last, the way somebody lays it out: one part after another, and on every track the blocks that
/// play in it.
///
/// In the song itself, a block belongs to a section and ends with it. Here, one that carries on in the next part is a single block, and
/// `changes(to:in:next:)` finds out what has to be done to the sections when somebody has moved things around.
public struct Sheet: Hashable, Sendable {
    public struct Part: Hashable, Sendable {
        public var section: SongForm.Section.ID
        public var name: String
        public var start, length: Double
        public var end: Double { start + length }
    }

    /// Where a block is. No two of them begin at the same beat of the same track.
    public struct Spot: Hashable, Sendable {
        public var lane: Lane
        public var start: Double

        public init(_ lane: Lane, at start: Double) { (self.lane, self.start) = (lane, start) }
    }

    /// In the order of the song. Each of them is a place in it.
    public private(set) var parts: [Part]
    /// From left to right, and none on top of another.
    public private(set) var lanes: [Lane: [Block]] = [:]
    /// Beats per minute. Files need it to know how long they are.
    public let tempo: Double

    public init(_ form: SongForm) {
        var song = form, start = 0.0
        tempo = form.tempo
        song.apply(.unroll(from: Self.beyond))
        parts = []
        for turn in song.order.indices {
            let loop = song.section(in: turn).loop
            // It is still the section that it was before there was one for every place.
            let origin = form.section(in: turn)
            parts.append(Part(section: origin.id, name: origin.name, start: start, length: loop.length))
            for (lane, track) in loop.tracks where !track.isResting {
                for (index, block) in track.blocks(in: loop.length, at: tempo).map({ $0.moved(by: start) }).enumerated() {
                    // One that carries on from the part before is one with it, and so is a file that runs on.
                    if index == 0, block.carriesOn || block.clip != nil && block.period == 0, let last = lanes[lane]?.last, block.follows(last) {
                        lanes[lane]![lanes[lane]!.count - 1].length += block.length
                    } else {
                        var block = block
                        block.carriesOn = false
                        lanes[lane, default: []].append(block)
                    }
                }
            }
            start += loop.length
        }
    }

    /// Sections for a moment, which nobody gets to see.
    private static let beyond = 1 << 40

    public var length: Double { parts.last?.end ?? 0 }
    public subscript(spot: Spot) -> Block? { lanes[spot.lane]?.first { abs($0.start - spot.start) < 0.001 } }

    public func part(at beat: Double) -> Int { parts.lastIndex { $0.start <= beat + 0.0001 } ?? 0 }

    /// The place between two blocks, or before the first or after the last one, in the part it belongs to.
    public func gap(on lane: Lane, at beat: Double) -> Range<Double>? {
        let blocks = lanes[lane] ?? [], part = parts[part(at: beat)]
        guard !blocks.contains(where: { $0.start <= beat && $0.end > beat }) else { return nil }
        let from = max(blocks.lazy.map(\.end).filter { $0 <= beat }.max() ?? 0, part.start), to = min(blocks.lazy.map(\.start).filter { $0 > beat }.min() ?? part.end, part.end)
        return from < to ? from..<to : nil
    }

    /// Other blocks of the same track that play the same.
    public func alike(_ spot: Spot) -> [Spot] {
        guard let block = self[spot] else { return [] }
        return (lanes[spot.lane] ?? []).filter { $0.isLike(block) }.map { Spot(spot.lane, at: $0.start) }
    }

    // MARK: - By hand

    /// Puts a block on a track. Whatever was there makes way for it.
    public mutating func put(_ block: Block, on lane: Lane) {
        guard block.length > 0.001 else { return }
        clear(block.start..<block.end, on: lane)
        lanes[lane, default: []].append(block)
        lanes[lane]?.sort { $0.start < $1.start }
    }

    /// Leaves nothing on a track between two beats.
    public mutating func clear(_ beats: Range<Double>, on lane: Lane) {
        lanes[lane] = lanes[lane]?.flatMap { [$0.cut(from: -.infinity, to: beats.lowerBound), $0.cut(from: beats.upperBound, to: .infinity)].compactMap(\.self) }
    }

    public mutating func remove(_ spots: some Sequence<Spot>) {
        for spot in spots { lanes[spot.lane]?.removeAll { abs($0.start - spot.start) < 0.001 } }
    }

    /// Takes blocks somewhere else, or puts the same ones there. Answers where they are now.
    public mutating func move(_ spots: [Spot], by beats: Double, to lane: Lane? = nil, copying: Bool = false) -> [Spot] {
        let moved = spots.compactMap { spot in self[spot].map { (lane: lane ?? spot.lane, block: $0.moved(by: max(beats, -(spots.map(\.start).min() ?? 0)))) } }
        if !copying { remove(spots) }
        for (lane, block) in moved { put(block, on: lane) }
        return moved.map { Spot($0.lane, at: $0.block.start) }
    }

    /// Gives a block other ends. It plays its phrase again if there is room for that, and the phrase stays where it is.
    public mutating func stretch(_ spot: Spot, from: Double, to: Double) -> Spot {
        guard let block = self[spot], to - from > 0.001, from >= 0 else { return spot }
        var from = from, to = to
        if let clip = block.clip, clip.every == nil {                         // there is no more of a file than it has
            from = max(from, block.start - block.offset)
            to = min(to, block.start - block.offset + clip.length(at: tempo))
        }
        remove([spot])
        put(block.stretched(from: from, to: to), on: spot.lane)
        return Spot(spot.lane, at: from)
    }

    /// Makes two out of each block that plays at a beat.
    public mutating func split(_ spots: [Spot], at beat: Double) {
        for spot in spots {
            guard let block = self[spot], let first = block.cut(from: -.infinity, to: beat), let second = block.cut(from: beat, to: .infinity) else { continue }
            remove([spot])
            lanes[spot.lane, default: []] += [first, second]
            lanes[spot.lane]?.sort { $0.start < $1.start }
        }
    }

    // MARK: - What that means for the song

    /// What to do to a song so that it sounds like another sheet, if this is its own. Every place in the song gets a section for itself
    /// first, if it doesn't have one yet, numbered from `next` on. Blocks that go beyond the last part make it longer.
    public func changes(to new: Sheet, in form: SongForm, next: SongForm.Section.ID) -> [Change] {
        var song = form, changes: [Change] = []
        if !song.isUnrolled {
            changes = [.unroll(from: next)]
            song.apply(changes[0])
        }
        let sections = song.order.indices.map(song.section(in:))
        guard sections.count == parts.count else { return [] }
        let end = new.lanes.values.joined().map(\.end).max() ?? 0
        for (part, section) in zip(parts, sections) {
            var length = part.length
            if section.id == sections.last?.id, end > part.end + 0.001 {
                length = min(((end - part.start) / Song.beatsPerBar - 0.0001).rounded(.up) * Song.beatsPerBar, Song.lengths.upperBound)
                changes.append(Change.length(length).within(section.id))
            }
            for lane in Lane.allCases where section.loop.tracks[lane] != nil {
                let old = blocks(on: lane, from: part.start, to: part.end), now = new.blocks(on: lane, from: part.start, to: part.start + length)
                if old != now || length != part.length && !now.isEmpty { changes.append(Change.lay(lane, now).within(section.id)) }
            }
        }
        return changes == [.unroll(from: next)] ? [] : changes
    }

    /// What a track plays between two beats, counted from the first of them.
    private func blocks(on lane: Lane, from: Double, to: Double) -> [Block] {
        (lanes[lane] ?? []).compactMap { block in
            guard var part = block.cut(from: from, to: to)?.moved(by: -from) else { return nil }
            part.carriesOn = block.start < from - 0.001
            return part
        }
    }
}
