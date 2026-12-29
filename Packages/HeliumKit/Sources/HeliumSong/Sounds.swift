import Foundation

/// Sounds that somebody keeps, to use them in any song.
public struct Pack: Identifiable, Hashable, Codable, Sendable {
    public var id = UUID()
    public var name: String
    public var sounds: [OwnSound] = []

    public init(name: String, _ sounds: [OwnSound] = []) { (self.name, self.sounds) = (name, sounds) }
}

/// Everything that somebody has made: what is being tried right now, and the packs with what they keep.
///
/// Songs have copies of the sounds that they play, so nothing that happens here changes a song.
public struct Sounds: Hashable, Sendable {
    public private(set) var packs: [Pack] = []
    /// Versions next to each other that nobody has kept yet. The ones that came last are first.
    public private(set) var ideas: [OwnSound] = []
    /// What later versions were made from, so that there is a way back.
    public private(set) var earlier: [OwnSound] = []

    /// Three can be compared by ear. More are only confusing.
    public static let mostIdeas = 3
    private static let mostEarlier = 300

    public init() {}
    init(packs: [Pack], ideas: [OwnSound], earlier: [OwnSound]) { (self.packs, self.ideas, self.earlier) = (packs, ideas, earlier) }

    /// Those that are kept.
    public var kept: [OwnSound] { packs.flatMap(\.sounds) }
    public var all: [OwnSound] { ideas + kept }

    public subscript(id: OwnSound.ID) -> OwnSound? { all.first { $0.id == id } ?? earlier.first { $0.id == id } }

    public func pack(of id: OwnSound.ID) -> Pack? { packs.first { $0.sounds.contains { $0.id == id } } }

    /// By its name, however it is written. An idea that others have taken the place of can still be found.
    public func find(_ name: String) -> OwnSound? {
        let wanted = Self.simple(name)
        return (all + passed).first { Self.simple($0.name) == wanted }
    }

    /// Sounds that nobody has kept, the last ones first. Whatever a later version was made from is not one of them.
    public var passed: [OwnSound] {
        var taken = Set(all.map { Self.simple($0.name) })
        let parents = Set((all + earlier).compactMap(\.parent)), known = Set(all.map(\.id))
        return earlier.reversed().filter { !parents.contains($0.id) && !known.contains($0.id) && taken.insert(Self.simple($0.name)).inserted }
    }

    /// Whether there are the same sounds in both. What they were made from doesn't matter.
    public func isLike(_ other: Sounds) -> Bool { packs == other.packs && ideas == other.ideas }

    /// The version that a sound was made from, if it is still there.
    public func parent(of sound: OwnSound) -> OwnSound? { sound.parent.flatMap { self[$0] } }

    /// A sound and all that it was made from, one after another.
    public func origins(of sound: OwnSound) -> [OwnSound.ID] { sequence(first: sound) { parent(of: $0) }.prefix(Self.mostEarlier).map(\.id) }

    /// New ones to choose from, in place of the last ones. Each gets a name that no other has. Answers with what they are called.
    @discardableResult
    public mutating func offer(_ sounds: [OwnSound]) -> [OwnSound] {
        remember(ideas)
        ideas = []
        for var sound in sounds.prefix(Self.mostIdeas) {
            sound.name = free(sound.name)
            ideas.append(sound)
        }
        return ideas
    }

    /// Puts an idea into a pack, or a sound from one pack into another. Without a pack it goes to the first one.
    public mutating func keep(_ id: OwnSound.ID, in pack: Pack.ID? = nil) {
        guard let sound = self[id] else { return }
        if packs.isEmpty { packs.append(Pack(name: Self.firstPack)) }
        let place = pack.flatMap { id in packs.firstIndex { $0.id == id } } ?? (self.pack(of: id) == nil ? 0 : nil)
        guard let place else { return }
        ideas.removeAll { $0.id == id }
        for index in packs.indices { packs[index].sounds.removeAll { $0.id == id } }
        packs[place].sounds.append(sound)
    }

    public static let firstPack = "My sounds"

    /// Another version takes the place of a sound, wherever that is, and what it was is remembered.
    public mutating func replace(_ id: OwnSound.ID, with sound: OwnSound) {
        guard let old = self[id] else { return }
        var sound = sound
        if Self.simple(sound.name) != Self.simple(old.name) { sound.name = free(sound.name) }
        func change(_ list: inout [OwnSound]) { for index in list.indices where list[index].id == id { list[index] = sound } }
        change(&ideas)
        for index in packs.indices { change(&packs[index].sounds) }
        if sound.id != id { remember([old]) }
    }

    /// Takes a sound away. Songs that play it keep it.
    public mutating func remove(_ id: OwnSound.ID) {
        guard let old = all.first(where: { $0.id == id }) else { return }
        ideas.removeAll { $0.id == id }
        for index in packs.indices { packs[index].sounds.removeAll { $0.id == id } }
        remember([old])
    }

    public mutating func addPack(_ name: String) -> Pack.ID {
        let names = Set(packs.map { Self.simple($0.name) }), pack = Pack(name: sequence(first: 1) { $0 + 1 }.lazy.map { $0 == 1 ? name : "\(name) \($0)" }.first { !names.contains(Self.simple($0)) }!)
        packs.append(pack)
        return pack.id
    }

    public mutating func renamePack(_ id: Pack.ID, _ name: String) { for index in packs.indices where packs[index].id == id { packs[index].name = name } }

    public mutating func removePack(_ id: Pack.ID) {
        remember(packs.first { $0.id == id }?.sounds ?? [])
        packs.removeAll { $0.id == id }
    }

    /// A pack that somebody else made, with everything in it.
    public mutating func add(_ pack: Pack) {
        guard !packs.contains(where: { $0.id == pack.id }) else { return }
        packs.append(pack)
    }

    private mutating func remember(_ sounds: [OwnSound]) {
        earlier = (earlier.filter { old in !sounds.contains { $0.id == old.id } } + sounds).suffix(Self.mostEarlier)
    }

    /// A name that isn't taken, by Helium's own instruments either.
    private func free(_ name: String) -> String {
        let base = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)), taken = Set((all.map(\.name) + Instrument.allCases.map(\.name)).map(Self.simple))
        return sequence(first: 1) { $0 + 1 }.lazy.map { $0 == 1 ? base : "\(base) \($0)" }.first { !taken.contains(Self.simple($0)) && !Self.simple($0).isEmpty } ?? "Sound"
    }

    static func simple(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }
}

/// The sounds on this Mac: a folder with a file for each pack. A pack can be given to somebody else.
public struct Soundbook: Sendable {
    public let folder: URL

    public init(folder: URL = Songbook.home.appending(path: "Sounds", directoryHint: .isDirectory)) { self.folder = folder }

    private struct File: Codable {
        var format = 1
        var pack: Pack
    }

    /// What isn't kept in a pack.
    private struct Rest: Codable {
        var order: [Pack.ID]
        var ideas, earlier: [OwnSound]
    }

    private var rest: URL { folder.appending(path: "Ideas.json") }

    public func open() -> Sounds {
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == Self.kind }.sorted { $0.path < $1.path }
        let rest = (try? Data(contentsOf: rest)).flatMap { try? JSONDecoder().decode(Rest.self, from: $0) }, order = rest?.order ?? []
        let packs = files.compactMap { try? open($0) }.enumerated().sorted { a, b in
            let (x, y) = (order.firstIndex(of: a.element.id) ?? order.count + a.offset, order.firstIndex(of: b.element.id) ?? order.count + b.offset)
            return x < y
        }.map(\.element)
        return Sounds(packs: packs, ideas: rest?.ideas ?? [], earlier: rest?.earlier ?? [])
    }

    public static let kind = "heliumpack"

    /// A pack from anywhere.
    public func open(_ file: URL) throws -> Pack { try JSONDecoder().decode(File.self, from: Data(contentsOf: file)).pack }

    public func write(_ pack: Pack, to file: URL) throws { try Self.encoder.encode(File(pack: pack)).write(to: file, options: .atomic) }

    /// Writes what has changed.
    public func save(_ sounds: Sounds, since old: Sounds) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for pack in sounds.packs where !old.packs.contains(pack) { try write(pack, to: place(of: pack)) }
        for pack in old.packs where !sounds.packs.contains(where: { $0.id == pack.id }) { try? FileManager.default.removeItem(at: place(of: pack)) }
        let rest = Rest(order: sounds.packs.map(\.id), ideas: sounds.ideas, earlier: sounds.earlier)
        try Self.encoder.encode(rest).write(to: self.rest, options: .atomic)
    }

    /// Its name can change, so that isn't what the file is called.
    private func place(of pack: Pack) -> URL { folder.appending(path: "\(pack.id.uuidString).\(Self.kind)") }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }
}
