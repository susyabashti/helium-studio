import AVFoundation
import HeliumSong

extension PackFolder {
    /// Takes in a folder, a zip file, or a pack that somebody else has made in Helium. `left` is how many files were left out, because they are too
    /// long, or because Helium can't read them.
    public static func open(_ place: URL, named name: String? = nil, shelf: Shelf = Shelf(), progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> (pack: Pack, left: Int) {
        let name = name ?? place.deletingPathExtension().lastPathComponent.replacing("_", with: " ")
        if place.pathExtension.lowercased() == Soundbook.kind { return (AudioFile.unpack(try Soundbook().open(place), shelf: shelf), 0) }
        var folder = place, copy: URL?
        defer { if let copy { try? FileManager.default.removeItem(at: copy) } }
        if (try? place.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory != true {
            let empty = FileManager.default.temporaryDirectory.appending(path: "Helium-\(UUID().uuidString)", directoryHint: .isDirectory)
            copy = empty
            folder = empty
            try await unzip(place, to: empty)
        }
        let (pack, left) = try await read(folder, named: name, shelf: shelf, learn: { try await AudioFile.learn($0, isMusic: false, shelf: shelf) }, progress: progress)
        guard !pack.sounds.isEmpty else { throw AudioFile.Problem("There are no sounds in “\(name)” that Helium can use. \(AudioFile.kinds) of up to \(Int(Snippet.longest)) seconds work.") }
        return (pack, left)
    }

    /// In bytes, once it is unpacked.
    private static let largest = 4_000_000_000

    private static func unzip(_ file: URL, to folder: URL) async throws {
        let name = file.lastPathComponent
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let ditto = Process()
        (ditto.executableURL, ditto.arguments) = (URL(filePath: "/usr/bin/ditto"), ["-x", "-k", file.path, folder.path])
        (ditto.standardOutput, ditto.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice)
        try ditto.run()
        // Something small can be made to unpack into more than any disk can hold.
        while ditto.isRunning {
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled || size(of: folder) > largest { ditto.terminate() }
        }
        try Task.checkCancellation()
        guard ditto.terminationReason == .exit, ditto.terminationStatus == 0 else { throw AudioFile.Problem("Helium can’t unpack “\(name)”.") }
    }

    private static func size(of folder: URL) -> Int {
        let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey])
        var sum = 0
        while let place = all?.nextObject() as? URL { sum += (try? place.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0 }
        return sum
    }
}
