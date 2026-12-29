/// A stretch of a section in which a track plays something: notes, a voice, or a part of a sound file.
///
/// What it plays has a length of its own. A block that is longer plays it again, and one that is shorter keeps the rest, so that it is
/// there when the block grows.
public struct Block: Hashable, Sendable {
    /// In beats from where its section starts.
    public var start: Double
    public var length: Double
    /// In beats from where the phrase begins, which is what it plays.
    public var notes: [Note]
    public var vocal: Vocal?
    public var clip: Clip?
    /// After so many beats, the phrase begins again. A part of a sound file only does if the clip says so.
    public var period: Double
    /// How many beats of the phrase are over when the block begins.
    public var offset: Double
    /// It is the rest of a block that began in the part of the song before this one.
    var carriesOn = false

    public init(start: Double, length: Double, notes: [Note] = [], period: Double = Song.beats, offset: Double = 0) {
        (self.start, self.length, self.notes, self.period, self.offset) = (start, length, notes, period, offset)
    }

    public init(start: Double, length: Double, _ vocal: Vocal, offset: Double = 0) {
        self.init(start: start, length: length, offset: offset)
        self.vocal = vocal
    }

    public init(start: Double, length: Double, _ clip: Clip, offset: Double = 0) {
        self.init(start: start, length: length, period: clip.every ?? 0, offset: offset)
        self.clip = clip
    }

    public var end: Double { start + length }

    /// It plays the same as another one, wherever and for however long.
    public func isLike(_ other: Block) -> Bool { notes == other.notes && vocal == other.vocal && clip == other.clip && period == other.period }

    /// Its notes as they are heard, in beats from where its section starts.
    public var played: [Note] {
        guard !notes.isEmpty, period > 0, length > 0 else { return [] }
        let base = start - offset, rest = (offset + length).truncatingRemainder(dividingBy: period), isCut = rest > 0.001 && rest < period - 0.001
        var played: [Note] = []
        for round in Int((offset / period).rounded(.down))...Int(((offset + length) / period).rounded(.up)) {
            for var note in notes {
                note.beat += base + Double(round) * period
                guard note.beat > start - 0.001, note.beat < end - 0.001 else { continue }
                // Where a phrase ends by itself, its last notes may ring on. Where it is cut, they stop as well.
                if isCut { note.length = min(note.length, end - note.beat) }
                played.append(note)
            }
        }
        return played
    }

    /// The part of it between two beats. Nil if there is none.
    public func cut(from: Double, to: Double) -> Block? {
        let begin = max(start, from), finish = min(end, to)
        guard finish - begin > 0.001 else { return nil }
        var part = self
        if begin > start + 0.001 { part.carriesOn = false }
        (part.start, part.length, part.offset) = (begin, finish - begin, wrapped(offset + begin - start))
        return part
    }

    /// The same place in the phrase, in its first round.
    public func wrapped(_ offset: Double) -> Double {
        guard period > 0 else { return offset }
        let place = offset.truncatingRemainder(dividingBy: period)
        return place < 0 ? place + period : place
    }

    public func moved(by beats: Double) -> Block {
        var block = self
        block.start += beats
        return block
    }

    /// With other ends. What it plays stays where it is.
    public func stretched(from: Double, to: Double) -> Block {
        var block = self
        (block.start, block.length, block.offset) = (from, to - from, wrapped(offset + from - start))
        return block
    }

    /// Somebody has changed the notes that are heard, so from now on they are its phrase.
    func holding(_ heard: [Note]) -> Block {
        var block = self
        block.notes = heard.filter { $0.beat >= start - 0.001 && $0.beat < end - 0.001 }.map { note in
            var note = note
            note.beat -= start
            return note
        }
        (block.period, block.offset) = (length, 0)
        return block
    }

    /// It carries on right where another one ends, as if they were one.
    public func follows(_ other: Block) -> Bool {
        guard isLike(other), abs(other.end - start) < 0.001 else { return false }
        let place = other.offset + other.length
        return abs(wrapped(place + 0.0005) - wrapped(offset + 0.0005)) < 0.001
    }
}

extension [Block] {
    /// Those that carry on where another one ends become one with it.
    public var joined: [Block] {
        sorted { $0.start < $1.start }.reduce(into: []) { blocks, block in
            if let last = blocks.last, block.follows(last) { blocks[blocks.count - 1].length += block.length } else { blocks.append(block) }
        }
    }
}

extension Block: Codable {
    private enum CodingKeys: CodingKey { case start, length, notes, vocal, clip, period, offset, carriesOn }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        start = try values.decode(Double.self, forKey: .start)
        length = try values.decode(Double.self, forKey: .length)
        notes = try values.decodeIfPresent([Note].self, forKey: .notes) ?? []
        vocal = try values.decodeIfPresent(Vocal.self, forKey: .vocal)
        clip = try values.decodeIfPresent(Clip.self, forKey: .clip)
        period = try values.decodeIfPresent(Double.self, forKey: .period) ?? 0
        offset = try values.decodeIfPresent(Double.self, forKey: .offset) ?? 0
        carriesOn = try values.decodeIfPresent(Bool.self, forKey: .carriesOn) ?? false
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(start, forKey: .start)
        try values.encode(length, forKey: .length)
        if !notes.isEmpty { try values.encode(notes, forKey: .notes) }
        try values.encodeIfPresent(vocal, forKey: .vocal)
        try values.encodeIfPresent(clip, forKey: .clip)
        if period != 0 { try values.encode(period, forKey: .period) }
        if offset != 0 { try values.encode(offset, forKey: .offset) }
        if carriesOn { try values.encode(carriesOn, forKey: .carriesOn) }
    }
}
