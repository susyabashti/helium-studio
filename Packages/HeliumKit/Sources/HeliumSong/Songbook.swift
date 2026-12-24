import Foundation

/// The songs on this Mac: a folder with one file for each.
public struct Songbook: Sendable {
    /// Where Helium Studio keeps its things. `HELIUM_HOME` moves it, for a second copy of the app while testing.
    public static var home: URL {
        if let path = ProcessInfo.processInfo.environment["HELIUM_HOME"] { return URL(fileURLWithPath: path, isDirectory: true) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "Helium Studio", directoryHint: .isDirectory)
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

    /// A file for a new song, that doesn't take the place of another.
    public func file(for title: String, in other: URL? = nil) -> URL {
        let name = title.map { "/:\\".contains($0) || $0.isNewline ? "-" : String($0) }.joined().prefix(80).trimmingCharacters(in: .init(charactersIn: ". "))
        let base = name.isEmpty ? "Song" : name
        let names = sequence(first: 1) { $0 + 1 }.lazy.map { $0 == 1 ? base : "\(base) \($0)" }
        return names.map { (other ?? folder).appending(path: $0 + ".helium") }.first { !FileManager.default.fileExists(atPath: $0.path) }!
    }

    private struct File: Codable {
        /// Goes up when older versions of the app could no longer read the file. 2 has recordings and plug-ins.
        var format = 1
        var session: Session

        init(_ session: Session) {
            self.session = session.tidy
            let hasPlugIns = session.steps.contains { $0.changes.contains { if case .plugIns = $0 { true } else { false } } }
            if hasPlugIns || !self.session.takes.isEmpty { format = 2 }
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
