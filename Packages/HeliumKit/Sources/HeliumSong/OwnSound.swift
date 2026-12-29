import Foundation

/// A sound that isn't one of Helium's own: an agent and the person made it, and it can be used like any instrument.
///
/// A song keeps a copy of the ones that it plays, so it sounds the same wherever it is opened.
public struct OwnSound: Identifiable, Hashable, Sendable {
    public enum Kind: String, CaseIterable, Codable, Sendable {
        /// It plays notes, higher and lower.
        case notes
        /// It is one event, such as an impact or a riser, and always plays to its end.
        case hit
        /// Several hits that are played like drums.
        case kit
    }

    /// One of the sounds in a kit. Everything else has a single one.
    public struct Hit: Hashable, Codable, Sendable {
        public var name: String
        /// What plays it in a kit.
        public var drum: Drum?
        public var design: Design

        public init(name: String = "", drum: Drum? = nil, _ design: Design) { (self.name, self.drum, self.design) = (name, drum, design) }
    }

    /// Every version has its own.
    public var id = UUID()
    public var name: String
    /// A line in everyday words.
    public var about: String
    public var kind: Kind
    public var hits: [Hit]
    /// The note it is made for, and heard at when somebody tries it.
    public var home: Int
    /// How far the dials are turned away from how it was made, from -1 to 1. Those that are left out are in the middle.
    public var dials: [Dial: Double] = [:]
    /// The version that it was made from.
    public var parent: UUID?
    /// What there is to know about the sound files that it is made of, such as who made them.
    public var files: [Audio] = []

    public init(name: String, about: String = "", kind: Kind = .notes, home: Int = 60, _ hits: [Hit]) {
        (self.name, self.about, self.kind, self.home, self.hits) = (name, about, kind, home, hits)
    }

    public init(name: String, about: String = "", kind: Kind = .notes, home: Int = 60, _ design: Design) {
        self.init(name: name, about: about, kind: kind, home: home, [Hit(design)])
    }

    /// With the dials where they are, which is what is heard.
    public var played: [Hit] {
        guard !dials.isEmpty else { return hits }
        return hits.map { hit in
            var hit = hit
            hit.design = hit.design.turned(dials)
            return hit
        }
    }

    /// What Helium plays it with.
    public var instrument: Instrument { kind == .kit ? .ownKit : .own }

    /// Another version, which remembers this one.
    public func next(_ change: (inout OwnSound) -> Void) -> OwnSound {
        var sound = self
        change(&sound)
        (sound.id, sound.parent) = (UUID(), id)
        return sound
    }

    /// It sounds the same as another one, whatever they are called.
    public func soundsLike(_ other: OwnSound) -> Bool { kind == other.kind && home == other.home && played == other.played }

    /// How far a dial can go before it changes nothing any more, from -1 to 1. Both ends are 0 if it does nothing to this sound.
    public func reach(of dial: Dial) -> ClosedRange<Double> {
        func end(_ way: Double) -> Double {
            func made(_ value: Double) -> [Design] {
                var dials = dials
                dials[dial] = value
                return hits.map { $0.design.turned(dials) }
            }
            let last = made(way)
            return (0..<10).first { made(way * Double($0) / 10) == last }.map { way * Double($0) / 10 } ?? way
        }
        return end(-1)...end(1)
    }
}

extension OwnSound: Codable {
    private enum CodingKeys: CodingKey { case id, name, about, kind, hits, design, home, dials, parent, files }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        about = try values.decodeIfPresent(String.self, forKey: .about) ?? ""
        kind = try values.decode(Kind.self, forKey: .kind)
        home = try values.decode(Int.self, forKey: .home)
        hits = try kind == .kit ? values.decode([Hit].self, forKey: .hits) : [Hit(values.decode(Design.self, forKey: .design))]
        dials = try values.decodeIfPresent([Dial: Double].self, forKey: .dials) ?? [:]
        parent = try values.decodeIfPresent(UUID.self, forKey: .parent)
        files = try values.decodeIfPresent([Audio].self, forKey: .files) ?? []
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(name, forKey: .name)
        if !about.isEmpty { try values.encode(about, forKey: .about) }
        try values.encode(kind, forKey: .kind)
        try values.encode(home, forKey: .home)
        if kind == .kit { try values.encode(hits, forKey: .hits) } else { try values.encodeIfPresent(hits.first?.design, forKey: .design) }
        if !dials.isEmpty { try values.encode(dials, forKey: .dials) }
        try values.encodeIfPresent(parent, forKey: .parent)
        if !files.isEmpty { try values.encode(files, forKey: .files) }
    }
}

/// What somebody can change about a sound by ear, without knowing how it is made.
public enum Dial: String, CaseIterable, Codable, CodingKeyRepresentable, Sendable {
    case brightness, size, start, roughness, length, distance

    /// What it is called at both ends.
    public var ends: (low: String, high: String) {
        switch self {
        case .brightness: ("darker", "brighter")
        case .size: ("smaller", "bigger")
        case .start: ("softer start", "harder start")
        case .roughness: ("cleaner", "rougher")
        case .length: ("shorter", "longer")
        case .distance: ("closer", "farther away")
        }
    }
}

extension Design {
    /// The same sound with some dials turned.
    public func turned(_ dials: [Dial: Double]) -> Design {
        Dial.allCases.reduce(self) { design, dial in
            let way = min(max(dials[dial] ?? 0, -1), 1)
            return way == 0 ? design : design.turned(dial, way)
        }
    }

    private func turned(_ dial: Dial, _ way: Double) -> Design {
        var design = self
        let more = max(way, 0), less = max(-way, 0)
        switch dial {
        case .brightness:
            for index in design.layers.indices {
                design.layers[index].change(.cutoff) { $0 * exp2(1.7 * way) }
                switch design.layers[index].source {
                case .wave(.string): design.layers[index].set(.color, layers[index].value(.color) + 0.35 * way)
                case .wave(.noise): design.layers[index].set(.color, layers[index].value(.color) - 0.6 * way)
                default: break
                }
            }
            design.set(.highs, value(.highs) + (way > 0 ? 6 : 8) * way)
            if way < 0, layers.contains(where: { $0.filter == nil }) || finish[.lowpass] != nil {
                design.finish[.lowpass] = (finish[.lowpass] ?? 12_000).map { $0 * exp2(3.2 * way) }.fitted(Finish.lowpass.range)
            } else if way > 0, let lowpass = finish[.lowpass] {
                design.finish[.lowpass] = lowpass.map { $0 * exp2(1.7 * way) }.fitted(Finish.lowpass.range)
            }
        case .size:
            for index in design.layers.indices {
                let layer = layers[index], players = layer.value(.players)
                switch layer.source {
                case .wave(.sine), .wave(.body), .wave(.noise): break
                case .files(let snippets) where snippets.allSatisfy { $0.note == nil }: break
                default:
                    design.layers[index].set(.players, (way > 0 ? max(players * exp2(way), players + 4 * way) : players * exp2(1.6 * way)).rounded())
                    if players == 1, way > 0, layer.values[.detune] == nil { design.layers[index].set(.detune, 8) }
                }
                design.layers[index].set(.width, way > 0 ? layer.value(.width) + 0.5 * way : layer.value(.width) * (1 - 0.8 * less))
            }
            design.set(.lows, value(.lows) + 5 * way)
            design.set(.space, way > 0 ? value(.space) + 0.18 * way : value(.space) * (1 - 0.6 * less))
            design.set(.squeeze, value(.squeeze) + 0.2 * way)
            design.set(.width, value(.width) + 0.3 * way)
        case .start:
            for index in design.layers.indices { design.layers[index].start(harder: way) }
        case .roughness:
            for index in design.layers.indices {
                design.layers[index].change(.drive) { way > 0 ? $0 + 0.3 * more : $0 * (1 - less) }
                if layers[index].source == .wave(.noise), way < 0 { design.layers[index].set(.level, layers[index].value(.level) - 14 * less) }
            }
            design.set(.drive, way > 0 ? value(.drive) + 0.5 * more : value(.drive) * (1 - less))
            design.set(.crush, value(.crush) * (1 - less))
        case .length:
            let factor = exp2(1.6 * way)
            for index in design.layers.indices { design.layers[index].last(factor, dies: lasts != nil) }
            design.release = min(max(fade * factor, 0.01), 8)
        case .distance:
            design.set(.space, way > 0 ? value(.space) + (0.95 - value(.space)) * 0.8 * more : value(.space) * (1 - less))
            if value(.space) > 0 || way > 0 { design.set(.spaceTime, (value(.space) > 0 ? value(.spaceTime) : 2) * exp2(0.8 * way)) }
            design.set(.highs, value(.highs) - 4 * way)
            design.set(.lows, value(.lows) - 4 * more)
        }
        return design
    }

    private mutating func set(_ knob: Finish, _ value: Double) {
        let value = min(max(value, knob.range.lowerBound), knob.range.upperBound)
        guard value != self.value(knob) else { return }
        finish[knob] = Motion(value)
    }
}

extension Design.Layer {
    fileprivate mutating func set(_ knob: Design.Knob, _ value: Double) {
        let value = min(max(value, knob.range.lowerBound), knob.range.upperBound)
        guard value != self.value(knob) else { return }
        values[knob] = Motion(value)
    }

    /// Only if it says anything about that.
    fileprivate mutating func change(_ knob: Design.Knob, _ change: (Double) -> Double) { values[knob] = values[knob]?.map(change).fitted(knob.range) }

    /// The way up takes less time, or more, and what follows it is quieter.
    fileprivate mutating func start(harder way: Double) {
        var points = (values[.shape] ?? 1).points
        let top = points.map(\.value).max() ?? 1, peak = points.firstIndex { $0.value >= top * 0.75 } ?? 0, rise = points[peak].time
        let time = way > 0 ? rise * exp2(-4 * way) : max(rise * exp2(-2.2 * way), 0.65 * way * way)
        if peak == 0 {                                                       // it is there at once
            guard way < 0 else { return harden(&points, way) }
            points = [.init(0, 0)] + points.map { .init($0.time + time, $0.value) }
        } else {
            for index in points.indices { points[index].time = index <= peak ? points[index].time * time / max(rise, 1e-6) : points[index].time + time - rise }
        }
        if way > 0 { return harden(&points, way) }
        values[.shape] = Motion(points.map { ($0.time, $0.value) }, wobble: values[.shape]?.wobble)
    }

    private mutating func harden(_ points: inout [Motion.Point], _ way: Double) {
        let top = points.map(\.value).max() ?? 1, peak = points.firstIndex { $0.value >= top * 0.75 } ?? 0, moment = points[peak].time, held = 1 - 0.45 * way
        var after = points[(peak + 1)...].map { Motion.Point(max($0.time, moment + 0.09), $0.value * held) }
        if after.isEmpty { after = [.init(moment + 0.09, points[peak].value * held)] }
        points = points[..<peak] + [.init(moment, top), .init(moment + 0.02, top)] + after
        values[.shape] = Motion(points.map { ($0.time, $0.value) }, wobble: values[.shape]?.wobble)
    }

    /// Everything that dies away takes longer, or less long.
    fileprivate mutating func last(_ factor: Double, dies: Bool) {
        partials = partials.map { [$0[0], $0[1], min($0[2] * factor, 20)] }
        if source == .wave(.string) { set(.ring, value(.ring) * factor) }
        guard dies else { return }
        if case .files(let snippets) = source, values[.shape] == nil, factor < 1, let seconds = snippets.compactMap(\.lasts).max() {
            values[.shape] = [(0, 1), (seconds * factor * 0.6, 1), (seconds * factor, 0)]
            return
        }
        for knob in Design.Knob.allCases where knob.moves {
            guard let motion = values[knob] else { continue }
            // The first moment is how it starts, and that is another dial.
            var next = motion
            for index in motion.points.indices {
                let time = motion.points[index].time
                next.points[index].time = time < 0.03 ? time : min(0.03 + (time - 0.03) * factor, 30)
            }
            values[knob] = next
        }
    }
}

extension Motion {
    fileprivate func fitted(_ range: ClosedRange<Double>) -> Motion { map { min(max($0, range.lowerBound), range.upperBound) } }
}

extension Design {
    /// How long it is heard if nobody lets go of it, in seconds. Nil if it goes on.
    public var lasts: Double? {
        var longest = 0.0
        for layer in layers {
            guard let seconds = layer.lasts else { return nil }
            longest = max(longest, seconds)
        }
        return min(longest + tail, 20)
    }

    /// What is still heard of the room and the echo after the sound itself.
    private var tail: Double {
        let space = value(.space), echo = value(.echo)
        return max(space > 0 ? value(.spaceTime) * (0.5 + 0.5 * space) : 0, echo > 0 ? value(.echoTime) * (2 + 8 * echo) : 0, 0.02)
    }

    /// How long a note takes to die away once somebody lets go of it. The room stays for longer than the sound.
    public var fade: Double { release ?? (0.08 + 0.3 * value(.space) * value(.spaceTime)) }
}

extension Design.Layer {
    fileprivate var lasts: Double? {
        var seconds: Double?
        switch source {
        case .wave(.string): seconds = value(.ring)
        case .wave(.body): seconds = partials.map { $0[2] }.max()
        // A file that is played lower is slower, and lasts longer.
        case .files(let snippets) where snippets.allSatisfy({ $0.lasts != nil }): seconds = snippets.compactMap(\.lasts).max().map { $0 * 1.5 * exp2(-value(.octave) - value(.semitones) / 12) }
        default: break
        }
        if let shape = values[.shape], shape.end == 0, shape.wobble == nil || shape.wobble!.depth == 0 { seconds = min(seconds ?? .infinity, shape.length) }
        return seconds
    }
}
