import Foundation

/// What is wrong with a design, in words that say how to do it right.
public struct DesignMistake: Error, Hashable, Sendable, CustomStringConvertible {
    public var description: String
    init(_ description: String) { self.description = description }
}

/// Designs are written as JSON, by agents and in songs alike. Numbers that are too big or too small are moved to the nearest one that works,
/// and whatever has no meaning is an error with a hint, because an agent can't see that nothing came of it.
extension Design: Codable {
    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ name: String) { stringValue = name }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        layers = try values.decode([Layer].self, forKey: Key("layers"))
        guard !layers.isEmpty else { throw DesignMistake("A sound needs at least one layer.") }
        guard layers.count <= Self.mostLayers else { throw DesignMistake("A sound can have \(Self.mostLayers) layers at most.") }
        (finish, release) = ([:], nil)
        for key in values.allKeys where !["layers", "finish", "release"].contains(key.stringValue) { throw Self.unknown(key.stringValue, in: "A sound", ["layers", "finish", "release"]) }
        if values.contains(Key("release")) {
            guard let seconds = try? values.decode(Double.self, forKey: Key("release")) else { throw DesignMistake("release should be the seconds a note takes to die away.") }
            release = min(max(seconds, 0.005), 10)
        }
        guard values.contains(Key("finish")) else { return }
        let more = try values.nestedContainer(keyedBy: Key.self, forKey: Key("finish"))
        for key in more.allKeys {
            guard let knob = Finish(rawValue: key.stringValue) else { throw Self.unknown(key.stringValue, in: "finish", Finish.allCases.map(\.rawValue)) }
            finish[knob] = try Motion.read(more, key, knob.range, moves: knob.moves, isFrequency: knob.isFrequency)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: Key.self)
        try values.encode(layers, forKey: Key("layers"))
        try values.encodeIfPresent(release, forKey: Key("release"))
        guard !finish.isEmpty else { return }
        var more = values.nestedContainer(keyedBy: Key.self, forKey: Key("finish"))
        for (knob, motion) in finish { try more.encode(motion, forKey: Key(knob.rawValue)) }
    }

    fileprivate static func unknown(_ name: String, in place: String, _ names: [String]) -> DesignMistake {
        DesignMistake("\(place) has nothing called \(name). It can have: \(names.joined(separator: ", ")).")
    }
}

extension Design.Layer: Codable {
    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ name: String) { stringValue = name }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    private static let others = ["source", "filter", "harmonics", "partials", "peaks"]

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        try self.init(Self.source(in: values))
        for key in values.allKeys where !Self.others.contains(key.stringValue) {
            guard let knob = Design.Knob(rawValue: key.stringValue) else { throw Design.unknown(key.stringValue, in: "A layer", Self.others + Design.Knob.allCases.map(\.rawValue)) }
            self.values[knob] = try Motion.read(values, key, knob.range, moves: knob.moves, isFrequency: knob.isFrequency)
        }
        if values.contains(Key("filter")) {
            let name = try? values.decode(String.self, forKey: Key("filter"))
            guard let filter = name.flatMap(Design.Filter.init) else { throw DesignMistake("filter should be one of \(Design.Filter.allCases.map(\.rawValue).joined(separator: ", ")).") }
            self.filter = filter
        } else if self.values[.cutoff] != nil {
            filter = .low                                                    // a cutoff without one means the usual one
        }
        if values.contains(Key("harmonics")) {
            guard let list = try? values.decode([Double].self, forKey: Key("harmonics")), (1...64).contains(list.count), list.contains(where: { $0 != 0 }) else {
                throw DesignMistake("harmonics should be a list of up to 64 numbers, how strong each one is from the note itself up, such as [1,0.5,0.3].")
            }
            harmonics = list.map { min(max($0, -1), 1) }
        }
        if values.contains(Key("partials")) {
            guard let list = try? values.decode([[Double]].self, forKey: Key("partials")), (1...64).contains(list.count), list.allSatisfy({ $0.count == 3 && $0[0] > 0 && $0[2] > 0 }) else {
                throw DesignMistake("partials should be a list of up to 64 times [multiple of the note, strength, seconds it rings], such as [[1,1,3],[2.76,0.5,1.2]].")
            }
            partials = list.map { [min($0[0], 200), min(max($0[1], 0), 1), min($0[2], 20)] }
        }
        guard source != .wave(.body) || !partials.isEmpty else { throw DesignMistake("A body needs partials: [multiple of the note, strength, seconds it rings] for each, such as [[1,1,3],[2.76,0.5,1.2]].") }
        if values.contains(Key("peaks")) {
            guard let list = try? values.decode([[Double]].self, forKey: Key("peaks")), list.count <= 8, list.allSatisfy({ $0.count == 3 }) else {
                throw DesignMistake("peaks should be a list of up to 8 times [hertz, decibels, width in octaves], such as [[700,6,0.8]].")
            }
            peaks = list.map { [min(max($0[0], 20), 20_000), min(max($0[1], -30), 30), min(max($0[2], 0.1), 4)] }
        }
    }

    /// A name, or one or more parts of sound files.
    private static func source(in values: KeyedDecodingContainer<Key>) throws -> Design.Source {
        let key = Key("source")
        if let name = try? values.decode(String.self, forKey: key) {
            if let source = Design.Source.all.first(where: { $0.name == name.lowercased() }) { return source }
            throw DesignMistake("There is no source called \(name). Choose from: \(Design.Source.all.map(\.name).joined(separator: ", ")). Or give a sound file, such as {\"file\":\"https://…\"}.")
        }
        if (try? values.nestedContainer(keyedBy: Key.self, forKey: key)) != nil { return try .files([values.decode(Snippet.self, forKey: key)]) }
        guard (try? values.nestedUnkeyedContainer(forKey: key)) != nil else { throw DesignMistake("Each layer needs a source. Choose from: \(Design.Source.all.map(\.name).joined(separator: ", ")).") }
        let list = try values.decode([Snippet].self, forKey: key)
        guard (1...Snippet.most).contains(list.count) else { throw DesignMistake("A layer can have 1 to \(Snippet.most) sound files.") }
        return .files(list)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: Key.self)
        if case .files(let snippets) = source {
            if snippets.count == 1 { try values.encode(snippets[0], forKey: Key("source")) } else { try values.encode(snippets, forKey: Key("source")) }
        } else {
            try values.encode(source.name, forKey: Key("source"))
        }
        for (knob, motion) in self.values { try values.encode(motion, forKey: Key(knob.rawValue)) }
        try values.encodeIfPresent(filter?.rawValue, forKey: Key("filter"))
        if !harmonics.isEmpty { try values.encode(harmonics, forKey: Key("harmonics")) }
        if !partials.isEmpty { try values.encode(partials, forKey: Key("partials")) }
        if !peaks.isEmpty { try values.encode(peaks, forKey: Key("peaks")) }
    }
}

/// A number, a list of points such as [[0,200],[0.3,2000]], or a number or points with a wobble.
extension Motion: Encodable {
    private enum CodingKeys: String, CodingKey { case value, from, to, depth, rate, shape, delay }

    fileprivate static func read<Key: CodingKey>(_ values: KeyedDecodingContainer<Key>, _ key: Key, _ range: ClosedRange<Double>, moves: Bool, isFrequency: Bool) throws -> Motion {
        let name = key.stringValue
        func fit(_ value: Double) -> Double { min(max(value, range.lowerBound), range.upperBound) }
        func points<K: CodingKey>(_ values: KeyedDecodingContainer<K>, _ key: K) throws -> [Point]? {
            if let value = try? values.decode(Double.self, forKey: key) { return [Point(0, fit(value))] }
            guard moves, let list = try? values.decode([[Double]].self, forKey: key) else { return nil }
            guard (1...mostPoints).contains(list.count), list.allSatisfy({ $0.count == 2 && $0[0] >= 0 }), zip(list, list.dropFirst()).allSatisfy({ $0[0] <= $1[0] }) else {
                throw DesignMistake("The points of \(name) should be up to \(mostPoints) times [seconds, value], in the order of time.")
            }
            return list.map { Point(min($0[0], 30), fit($0[1])) }
        }
        if let still = try points(values, key) { return Motion(still.map { ($0.time, $0.value) }) }
        guard moves else { throw DesignMistake("\(name) should be a number from \(range.lowerBound.short) to \(range.upperBound.short).") }
        guard let more = try? values.nestedContainer(keyedBy: CodingKeys.self, forKey: key), let rate = try? more.decode(Double.self, forKey: .rate), rate > 0 else {
            throw DesignMistake("\(name) should be a number, a list of points such as [[0,\(range.lowerBound.short)],[0.5,\(range.upperBound.short)]], or something that goes back and forth, such as {\"from\":…,\"to\":…,\"rate\":4}.")
        }
        let shape = try? more.decode(String.self, forKey: .shape), delay = (try? more.decode(Double.self, forKey: .delay)) ?? 0
        guard shape == nil || Shape(rawValue: shape!) != nil else { throw DesignMistake("The shape of \(name) should be one of \(Shape.allCases.map(\.rawValue).joined(separator: ", ")).") }
        var wobble = Wobble(depth: 0, rate: min(rate, 200), shape: shape.flatMap(Shape.init) ?? .sine, delay: min(max(delay, 0), 30))
        if let from = try? more.decode(Double.self, forKey: .from), let to = try? more.decode(Double.self, forKey: .to) {
            // Kept as the middle and how far it goes to each side, which is what a dial can turn.
            let a = fit(from), b = fit(to)
            wobble.depth = isFrequency ? log2(b / a) / 2 : (b - a) / 2
            return Motion([(0, isFrequency ? (a * b).squareRoot() : (a + b) / 2)], wobble: wobble)
        }
        guard let depth = try? more.decode(Double.self, forKey: .depth), let middle = try points(more, .value) else {
            throw DesignMistake("What goes back and forth needs from and to, or value and depth. \(name) has neither.")
        }
        wobble.depth = min(max(depth, -range.upperBound), range.upperBound)
        return Motion(middle.map { ($0.time, $0.value) }, wobble: wobble)
    }

    public func encode(to encoder: any Encoder) throws {
        guard let wobble else {
            var value = encoder.singleValueContainer()
            if isStill { try value.encode(start.tidy) } else { try value.encode(points.map { [$0.time.tidy, $0.value.tidy] }) }
            return
        }
        var values = encoder.container(keyedBy: CodingKeys.self)
        if points.count == 1 { try values.encode(start.tidy, forKey: .value) } else { try values.encode(points.map { [$0.time.tidy, $0.value.tidy] }, forKey: .value) }
        try values.encode(wobble.depth.tidy, forKey: .depth)
        try values.encode(wobble.rate.tidy, forKey: .rate)
        if wobble.shape != .sine { try values.encode(wobble.shape.rawValue, forKey: .shape) }
        if wobble.delay != 0 { try values.encode(wobble.delay.tidy, forKey: .delay) }
    }
}

private extension Double {
    /// Nobody hears more than four decimals, and a song file is shorter without them.
    var tidy: Double { (self * 10_000).rounded() / 10_000 }
    /// Without a needless `.0`.
    var short: String { self == rounded() ? String(Int(self)) : String(self) }
}
