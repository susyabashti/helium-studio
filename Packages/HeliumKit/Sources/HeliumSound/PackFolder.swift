import Foundation
import HeliumSong

/// Takes in packs of samples: a folder, or a file with one in it.
public enum PackFolder {
    /// Whether something is a pack, and not a single sound or a song.
    public static func isOne(_ place: URL) -> Bool {
        var isFolder: ObjCBool = false
        return (archives + ["sf2", "sf3", "sfz", Soundbook.kind]).contains(place.pathExtension.lowercased()) || FileManager.default.fileExists(atPath: place.path, isDirectory: &isFolder) && isFolder.boolValue
    }

    /// What a file with a folder in it is called.
    static let archives = ["zip", "7z", "rar", "tar", "tgz", "gz", "txz", "xz", "bz2"]

    /// Whether a file begins like something that can have a pack in it.
    static func isOne(_ start: Data) -> Bool {
        let marks: [[UInt8]] = [[0x50, 0x4B, 0x03, 0x04], [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C], Array("Rar!".utf8), [0x1F, 0x8B], [0xFD, 0x37, 0x7A, 0x58, 0x5A], Array("BZh".utf8)]
        return marks.contains { start.starts(with: $0) } || start.starts(with: Data("RIFF".utf8)) && start.dropFirst(8).starts(with: Data("sfbk".utf8))
    }

    static let kinds: Set<String> = ["wav", "wave", "aif", "aiff", "flac", "mp3", "m4a", "caf", "ogg", "opus", "aac"]

    /// Every file of some kinds in a folder, with where it is in there. Never anything outside of it, wherever its links lead.
    static func files(in folder: URL, _ kinds: Set<String> = kinds) -> [(path: String, place: URL)] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey], base = folder.standardizedFileURL.path
        guard let all = FileManager.default.enumerator(at: folder.standardizedFileURL, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var files: [(path: String, place: URL)] = []
        for case let place as URL in all {
            guard kinds.contains(place.pathExtension.lowercased()), let facts = try? place.resourceValues(forKeys: Set(keys)), facts.isRegularFile == true, facts.isSymbolicLink != true else { continue }
            let path = place.standardizedFileURL.path
            guard path.hasPrefix(base + "/"), !path.contains("/__MACOSX/") else { continue }
            files.append((String(path.dropFirst(base.count + 1)), place))
        }
        return files.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    /// How a file is taken in. `learn` puts it on the shelf and says what there is to know about it, and `rate` is how many samples a second it has.
    struct Reader: Sendable {
        var shelf: Shelf
        var learn: @Sendable (URL) async throws -> Audio
        var rate: @Sendable (URL) -> Double?
        var progress: @Sendable (Double) -> Void = { _ in }

        /// Takes in several files at a time. Those that can't be read are left out.
        func read<Item: Sendable>(_ files: [(path: String, place: URL)], _ item: @escaping @Sendable (String, URL, Audio) throws -> Item) async throws -> [Item] {
            try await withThrowingTaskGroup(of: Item?.self) { group in
                var waiting = files.makeIterator(), items: [Item] = [], done = 0
                func next() {
                    guard let (path, place) = waiting.next() else { return }
                    group.addTask {
                        try Task.checkCancellation()
                        guard let file = try? await learn(place) else { return nil }
                        return try? item(path, place, file)
                    }
                }
                for _ in 0..<6 { next() }
                for try await one in group {
                    if let one { items.append(one) }
                    done += 1
                    progress(Double(done) / Double(files.count))
                    next()
                }
                return items
            }
        }
    }

    /// Makes a pack out of a folder. If there are instruments in it that say which key plays which file, it has those. Otherwise every file is a sound.
    static func read(_ folder: URL, named name: String, with reader: Reader) async throws -> (pack: Pack, left: Int) {
        let maps = files(in: folder, ["sfz"]), fonts = files(in: folder, ["sf2", "sf3"])
        if !maps.isEmpty || !fonts.isEmpty {
            let place = FileManager.default.temporaryDirectory.appending(path: "Helium-\(UUID().uuidString)", directoryHint: .isDirectory)
            defer { try? FileManager.default.removeItem(at: place) }
            var all = maps.compactMap { path, file in map(file, at: path, in: folder) }, places: [String: URL] = [:]
            for (path, file) in fonts {
                let (some, recordings) = try font(file, at: path, in: place)
                all += some
                places.merge(recordings) { $1 }
            }
            all = all.filter { !$0.map.regions.isEmpty }
            if !all.isEmpty { return try await read(all, places, in: folder, named: name, with: reader) }
        }
        let files = files(in: folder)
        let items = try await reader.read(Array(files.prefix(PackPlan.most))) { path, _, file in PackPlan.Item(path: path, file: file, part: try Cutter.snippet(of: file, shelf: reader.shelf)) }
        let pack = PackPlan.pack(named: name, items)
        return (pack, files.count - pack.sounds.count { $0.kind != .kit })
    }

    // MARK: - Instruments

    /// As many recordings as the instruments of one pack can have.
    private static let mostRecordings = 2500

    private static func read(_ all: [PackPlan.Instrument], _ known: [String: URL], in folder: URL, named name: String, with reader: Reader) async throws -> (pack: Pack, left: Int) {
        var instruments: [PackPlan.Instrument] = [], paths: Set<String> = []
        for instrument in all.prefix(PackPlan.mostInstruments) {
            let more = paths.union(instrument.map.regions.map(\.path))
            guard more.count <= mostRecordings else { continue }
            paths = more
            instruments.append(instrument)
        }
        // A map can name any file, so only those that are really in the folder count.
        var places = known
        for (path, place) in files(in: folder) where paths.contains(path) { places[path] = place }
        let files = paths.sorted().compactMap { path in places[path].map { (path, $0) } }
        let recordings = try await reader.read(files) { path, place, file in (path, file, reader.rate(place)) }
        let rates = Dictionary(recordings.map { ($0.1.id, $0.2 ?? 44_100) }) { $1 }
        let pack = PackPlan.pack(named: name, instruments, Dictionary(uniqueKeysWithValues: recordings.map { ($0.0, $0.1) })) { rates[$0.id] ?? 44_100 }
        return (pack, all.count - pack.sounds.count)
    }

    private static func map(_ file: URL, at path: String, in folder: URL) -> PackPlan.Instrument? {
        guard let text = text(file) else { return nil }
        let here = path.split(separator: "/").dropLast().map(String.init), inside = Set(files(in: folder, ["sfz", "sfzh", "txt", "inc"]).map(\.path))
        func resolve(_ name: String) -> String? {
            var parts = here
            for part in name.split(separator: "/") where part != "." {
                if part == ".." {
                    guard !parts.isEmpty else { return nil }
                    parts.removeLast()
                } else {
                    parts.append(String(part))
                }
            }
            return parts.joined(separator: "/")
        }
        var map = SampleMap(text) { name in resolve(name).flatMap { inside.contains($0) ? Self.text(folder.appending(path: $0)) : nil } }
        map.regions = map.regions.compactMap { region in
            guard let path = resolve(region.path) else { return nil }
            var region = region
            region.path = path
            return region
        }
        return PackPlan.Instrument(path: path, map: map)
    }

    private static func text(_ file: URL) -> String? {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe), data.count < 10_000_000 else { return nil }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }

    /// The instruments of a SoundFont, with their recordings in a folder of their own.
    private static func font(_ file: URL, at path: String, in place: URL) throws -> ([PackPlan.Instrument], [String: URL]) {
        guard let font = SoundFont(try Data(contentsOf: file, options: .mappedIfSafe)) else { return ([], [:]) }
        let folder = place.appending(path: UUID().uuidString, directoryHint: .isDirectory), instruments = font.instruments.prefix(PackPlan.mostInstruments), needed = Set(instruments.flatMap(\.map.regions).map(\.path))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try font.write(needed, to: folder)
        return (instruments.map { instrument in
            var map = instrument.map
            for index in map.regions.indices { map.regions[index].path = "\(path)/\(map.regions[index].path)" }
            // One that is alone is often just called “Instrument”.
            let name = instruments.count == 1 ? URL(filePath: path).deletingPathExtension().lastPathComponent : instrument.name.replacing("/", with: " ")
            return PackPlan.Instrument(path: "\(path)/\(name)", map: map, isKit: instrument.isKit)
        }, Dictionary(uniqueKeysWithValues: needed.map { ("\(path)/\($0)", folder.appending(path: $0)) }))
    }
}
