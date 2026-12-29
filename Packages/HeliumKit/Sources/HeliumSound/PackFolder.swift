import Foundation
import HeliumSong

/// Takes in packs of samples: a folder, or a file with one in it.
public enum PackFolder {
    /// Whether something is a pack, and not a single sound or a song.
    public static func isOne(_ place: URL) -> Bool {
        var isFolder: ObjCBool = false
        return ["zip", Soundbook.kind].contains(place.pathExtension.lowercased()) || FileManager.default.fileExists(atPath: place.path, isDirectory: &isFolder) && isFolder.boolValue
    }

    static let kinds: Set<String> = ["wav", "wave", "aif", "aiff", "flac", "mp3", "m4a", "caf", "ogg", "opus", "aac"]

    /// Everything that can be heard in a folder, with where it is in there. Never anything outside of it, wherever its links lead.
    static func files(in folder: URL) -> [(path: String, place: URL)] {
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

    /// Makes a pack out of a folder. `learn` puts a file on the shelf and says what there is to know about it. Files that can't be read are left out.
    static func read(_ folder: URL, named name: String, shelf: Shelf, learn: @escaping @Sendable (URL) async throws -> Audio, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> (pack: Pack, left: Int) {
        let files = files(in: folder), some = files.prefix(PackPlan.most)
        let items = try await withThrowingTaskGroup(of: PackPlan.Item?.self) { group in
            var waiting = some.makeIterator(), items: [PackPlan.Item] = [], done = 0
            func next() -> Bool {
                guard let (path, place) = waiting.next() else { return false }
                group.addTask {
                    try Task.checkCancellation()
                    guard let file = try? await learn(place), let part = try? Cutter.snippet(of: file, shelf: shelf) else { return nil }
                    return PackPlan.Item(path: path, file: file, part: part)
                }
                return true
            }
            for _ in 0..<6 { _ = next() }
            for try await item in group {
                if let item { items.append(item) }
                done += 1
                progress(Double(done) / Double(some.count))
                _ = next()
            }
            return items
        }
        let pack = PackPlan.pack(named: name, items)
        return (pack, files.count - pack.sounds.count { $0.kind != .kit })
    }
}
