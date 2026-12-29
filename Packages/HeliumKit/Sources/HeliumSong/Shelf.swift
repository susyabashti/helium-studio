import Foundation

/// The sound files of all songs, in one folder next to them. A file is there once, however many songs use it.
public struct Shelf: Sendable {
    public let folder: URL

    public init(folder: URL = Songbook.home.appending(path: "Audio", directoryHint: .isDirectory)) {
        self.folder = folder
    }

    /// Where a file is, or would be. A song can come from anywhere, so a file with a name that no file here has is nowhere.
    public func place(of file: Audio) -> URL? {
        place(named: file.fileName)
    }

    public func place(named name: String) -> URL? { Self.isName(name) ? folder.appending(path: name) : nil }

    /// Whether a file on a shelf can be called that.
    static func isName(_ name: String) -> Bool {
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 64, parts[0].allSatisfy({ "0123456789abcdef".contains($0) }) else { return false }
        return (1...8).contains(parts[1].count) && parts[1].allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    public func has(_ file: Audio) -> Bool { place(of: file).map { FileManager.default.fileExists(atPath: $0.path) } ?? false }

    /// Puts a copy of a file on it, unless it is there already.
    public func keep(copyOf original: URL, as file: Audio) throws {
        guard let place = place(of: file) else { throw CocoaError(.fileWriteInvalidFileName) }
        guard !has(file) else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: original, to: place)
    }

    /// The same for one that came along with a song.
    public func keep(_ sound: Data, as file: Audio) throws {
        guard let place = place(of: file) else { throw CocoaError(.fileWriteInvalidFileName) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try sound.write(to: place, options: .atomic)
    }

    /// The same for a pack. A file that several sounds need is in there once.
    public func packed(_ pack: Pack) -> Pack {
        var pack = pack, done: Set<Audio.ID> = []
        for sound in pack.sounds.indices {
            for index in pack.sounds[sound].files.indices where done.insert(pack.sounds[sound].files[index].id).inserted {
                pack.sounds[sound].files[index].file = place(of: pack.sounds[sound].files[index]).flatMap { try? Data(contentsOf: $0) }
            }
        }
        return pack
    }

    /// A session that can go anywhere, because it has its sound files with it.
    public func packed(_ session: Session) -> Session {
        var packed = session.tidy
        for var file in packed.audio where file.file == nil {
            file.file = place(of: file).flatMap { try? Data(contentsOf: $0) }
            packed.keep(file)
        }
        return packed
    }
}
