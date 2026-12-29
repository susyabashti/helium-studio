import AVFoundation
import HeliumSong

extension PackFolder {
    /// Takes in a folder, a zip file, or a pack that somebody else has made in Helium. `left` is how many files were left out, because they are too
    /// long, or because Helium can't read them.
    public static func open(_ place: URL, named name: String? = nil, shelf: Shelf = Shelf(), progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> (pack: Pack, left: Int) {
        let name = name ?? place.deletingPathExtension().lastPathComponent.replacing("_", with: " ")
        if place.pathExtension.lowercased() == Soundbook.kind { return (AudioFile.unpack(try Soundbook().open(place), shelf: shelf), 0) }
        guard place.pathExtension.lowercased() != "sfz" else { throw AudioFile.Problem("“\(place.lastPathComponent)” only says which sounds to play. Use the whole folder that it came in.") }
        var folder = place, copy: URL?
        defer { if let copy { try? FileManager.default.removeItem(at: copy) } }
        if (try? place.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory != true {
            let empty = FileManager.default.temporaryDirectory.appending(path: "Helium-\(UUID().uuidString)", directoryHint: .isDirectory)
            copy = empty
            folder = empty
            if ["sf2", "sf3"].contains(place.pathExtension.lowercased()) {
                try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: place, to: empty.appending(path: place.lastPathComponent))
            } else {
                try await unzip(place, to: empty)
            }
        }
        let reader = Reader(shelf: shelf) { try await AudioFile.learn($0, isMusic: false, shelf: shelf) } rate: { try? AVAudioFile(forReading: $0).fileFormat.sampleRate } progress: { progress($0) }
        let (pack, left) = try await read(folder, named: name, with: reader)
        guard !pack.sounds.isEmpty else { throw AudioFile.Problem("There are no sounds in “\(name)” that Helium can use. \(AudioFile.kinds) of up to \(Int(Snippet.longest)) seconds work.") }
        return (pack, left)
    }

    /// In bytes, once it is unpacked.
    private static let largest = 4_000_000_000

    private static func unzip(_ file: URL, to folder: URL) async throws {
        let name = file.lastPathComponent
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Neither writes anything outside of the folder. Only ditto reads the names in a zip file from a Mac, and only tar knows the other kinds.
        let isZip = (try? FileHandle(forReadingFrom: file).read(upToCount: 2)) == Data("PK".utf8), worker = Process()
        (worker.executableURL, worker.arguments) = isZip ? (URL(filePath: "/usr/bin/ditto"), ["-x", "-k", file.path, folder.path]) : (URL(filePath: "/usr/bin/tar"), ["-x", "-f", file.path, "-C", folder.path])
        (worker.standardOutput, worker.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice)
        try worker.run()
        // Something small can be made to unpack into more than any disk can hold.
        while worker.isRunning {
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled || size(of: folder) > largest { worker.terminate() }
        }
        try Task.checkCancellation()
        guard worker.terminationReason == .exit, worker.terminationStatus == 0 else { throw AudioFile.Problem("Helium can’t unpack “\(name)”.") }
    }

    private static func size(of folder: URL) -> Int {
        let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey])
        var sum = 0
        while let place = all?.nextObject() as? URL { sum += (try? place.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0 }
        return sum
    }
}
