import Foundation

/// A part of a sound file that a layer is made of, such as one hit of a drum or one note of an instrument.
public struct Snippet: Hashable, Sendable {
    /// What the file is called on the shelf.
    public var file: String
    /// In seconds.
    public var from, to: Double
    /// The note that is heard in it, which can be between two keys. Without one it sounds the way it is at the note that the sound is made for.
    public var note: Double?
    /// If there are several: the highest note that this one is good for.
    public var top: Int?
    public var loop: Loop?

    /// Where it goes round while somebody holds it.
    public enum Loop: Hashable, Sendable {
        /// Helium looks for a good place.
        case somewhere
        /// In seconds from the start of the file.
        case between(Double, Double)
    }

    public init(file: String, from: Double, to: Double, note: Double? = nil, top: Int? = nil, loop: Loop? = nil) {
        (self.file, self.from, self.to, self.note, self.top, self.loop) = (file, from, to, note, top, loop)
    }

    /// As much of a file as one of them can be, in seconds.
    public static let longest = 20.0
    /// As many as a layer can have.
    public static let most = 128

    /// How long it lasts by itself, or nil if it goes round.
    var lasts: Double? { loop == nil ? to - from : nil }
}

extension Snippet: Codable {
    private enum CodingKeys: String, CodingKey, CaseIterable { case file, from, to, note, top, loop }

    private struct Name: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    public init(from decoder: any Decoder) throws {
        for key in try decoder.container(keyedBy: Name.self).allKeys where CodingKeys(stringValue: key.stringValue) == nil {
            throw DesignMistake("A sound file has nothing called \(key.stringValue). It can have: \(CodingKeys.allCases.map(\.rawValue).joined(separator: ", ")).")
        }
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func number(_ key: CodingKeys) -> Double? { try? values.decode(Double.self, forKey: key) }
        guard let file = try? values.decode(String.self, forKey: .file), Shelf.isName(file) else { throw DesignMistake("A source that is a sound file needs file: a link, a path, or recording.") }
        guard let from = number(.from), let to = number(.to), from >= 0, to > from else { throw DesignMistake("from and to should be seconds in the file, and to later than from.") }
        self.init(file: file, from: from, to: min(to, from + Self.longest))
        if values.contains(.note) {
            guard let pitch = number(.note) ?? (try? values.decode(String.self, forKey: .note)).flatMap(Pitch.parse).map(Double.init), (0...127).contains(pitch) else { throw DesignMistake("note should be the note that is heard in the file, such as D3.") }
            note = pitch
        }
        if values.contains(.top) {
            guard let pitch = number(.top).map({ Int($0) }) ?? (try? values.decode(String.self, forKey: .top)).flatMap(Pitch.parse), (0...127).contains(pitch) else { throw DesignMistake("top should be the highest note that this file is good for, such as F3.") }
            top = pitch
        }
        if let isRound = try? values.decode(Bool.self, forKey: .loop) {
            loop = isRound ? .somewhere : nil
        } else if values.contains(.loop) {
            guard let ends = try? values.decode([Double].self, forKey: .loop), ends.count == 2, ends[0] >= from, ends[1] <= self.to, ends[1] - ends[0] >= 0.002 else { throw DesignMistake("loop should be true, or [start, end] in seconds, between from and to.") }
            loop = .between(ends[0], ends[1])
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(file, forKey: .file)
        try values.encode(from, forKey: .from)
        try values.encode(to, forKey: .to)
        try values.encodeIfPresent(note, forKey: .note)
        try values.encodeIfPresent(top, forKey: .top)
        switch loop {
        case .somewhere: try values.encode(true, forKey: .loop)
        case .between(let start, let end): try values.encode([start, end], forKey: .loop)
        case nil: break
        }
    }
}

extension Design {
    /// The sound files that it is made of.
    public var snippets: [Snippet] { layers.flatMap { if case .files(let snippets) = $0.source { snippets } else { [Snippet]() } } }
}

extension OwnSound {
    /// What the sound files that it needs are called on the shelf.
    public var fileNames: Set<String> { Set(hits.flatMap(\.design.snippets).map(\.file)) }
}
