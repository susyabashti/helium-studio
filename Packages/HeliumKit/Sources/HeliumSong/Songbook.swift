import Foundation

/// The songs on this Mac: a folder with one file for each.
public struct Songbook: Sendable {
    /// Where Helium Studio keeps its things. `HELIUM_HOME` moves it, for a second copy of the app while testing.
    public static var home: URL {
        if let path = ProcessInfo.processInfo.environment["HELIUM_HOME"] { return URL(fileURLWithPath: path, isDirectory: true) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "Helium Studio", directoryHint: .isDirectory)
    }

    /// Where songs go as sound files when nobody says where: a folder in Music.
    public static var exports: URL {
        let music = FileManager.default.urls(for: .musicDirectory, in: .userDomainMask)
        guard ProcessInfo.processInfo.environment["HELIUM_HOME"] == nil, let music = music.first else { return home.appending(path: "Exports", directoryHint: .isDirectory) }
        return music.appending(path: "Helium Studio", directoryHint: .isDirectory)
    }

    public let folder: URL

    public init(folder: URL = Songbook.home.appending(path: "Songs", directoryHint: .isDirectory)) {
        self.folder = folder
    }

    /// Every song, the one that changed last first.
    public var songs: [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let changed = { (file: URL) in (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        return files.filter { $0.pathExtension == "helium" }.map { ($0, changed($0)) }.sorted { $0.1 > $1.1 }.map(\.0)
    }

    /// How to remember where a song is. In this folder its name is enough, so that the folder can move.
    public func address(of file: URL) -> String {
        file.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path ? file.lastPathComponent : file.path
    }

    public func locate(_ address: String) -> URL {
        address.hasPrefix("/") ? URL(fileURLWithPath: address) : folder.appending(path: address)
    }

    /// A file for a new song, or for something that is made of one, that doesn't take the place of another.
    public func file(for title: String, in other: URL? = nil, as kind: String = "helium") -> URL {
        let name = title.map { "/:\\".contains($0) || $0.isNewline ? "-" : String($0) }.joined().prefix(80).trimmingCharacters(in: .init(charactersIn: ". "))
        let base = name.isEmpty ? "Song" : name
        let names = sequence(first: 1) { $0 + 1 }.lazy.map { $0 == 1 ? base : "\(base) \($0)" }
        return names.map { (other ?? folder).appending(path: "\($0).\(kind)") }.first { !FileManager.default.fileExists(atPath: $0.path) }!
    }

    private struct File: Codable {
        /// Goes up when older versions of the app could no longer read the file. 2 has recordings and plug-ins, 3 has
        /// sections, sound files or more than eight tracks, 4 has instruments that people recorded, 5 has sounds that somebody made,
        /// and 6 has blocks, sections of any length or more than one version.
        var format = 1
        var session: Session

        init(_ session: Session) {
            self.session = session.tidy
            if !self.session.takes.isEmpty { format = 2 }
            if session.versions.count > 1 { format = 6 }
            for change in session.allSteps.lazy.flatMap(\.changes) {
                switch change {
                case .within, .addSection, .renameSection, .removeSection, .order, .clip, .rest: format = max(format, 3)
                case .plugIns: format = max(format, 2)
                default: break
                }
                if case .add(_, let track) = change, track.clip != nil { format = max(format, 3) }
                if let lane = change.lane, lane != lane.family { format = max(format, 3) }
                if change.instrument?.isRecorded == true { format = max(format, 4) }
                if change.instrument?.isOwn == true { format = max(format, 5) }
                switch change.plain {
                case .lay, .length, .unroll: format = 6
                case .add(_, let track) where !track.blocks.isEmpty: format = 6
                default: break
                }
            }
        }
    }

    public func save(_ session: Session, to file: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(File(session)).write(to: file, options: .atomic)
    }

    public func open(_ file: URL) throws -> Session {
        try JSONDecoder().decode(File.self, from: Data(contentsOf: file)).session
    }
}
