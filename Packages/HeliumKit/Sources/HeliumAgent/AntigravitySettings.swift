import Foundation

/// Antigravity keeps its MCP servers in one file, for its app, its editor and its command-line program alike.
public enum AntigravitySettings {
    public struct Unreadable: LocalizedError {
        public var errorDescription: String? { "Its list of MCP servers is written in a way that Helium can’t read." }
    }

    public static let file = URL.homeDirectory.appending(path: ".gemini/config/mcp_config.json")

    /// Adds Helium to the file, and leaves everything else in it as it is.
    public static func add(helper: String, to file: URL = file) throws {
        // It may be a link to a file somewhere else, which should stay one.
        let file = file.resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let old = FileManager.default.fileExists(atPath: file.path) ? try Data(contentsOf: file) : Data()
        try adding(helper, to: old).write(to: file, options: .atomic)
    }

    /// Antigravity makes the file empty, so nothing at all is fine too.
    static func adding(_ helper: String, to old: Data) throws -> Data {
        var settings: [String: Any] = [:]
        if !old.allSatisfy({ [0x20, 0x09, 0x0A, 0x0D].contains($0) }) {
            guard let known = try? JSONSerialization.jsonObject(with: old) as? [String: Any] else { throw Unreadable() }
            settings = known
        }
        guard var servers = (settings["mcpServers"] ?? [:]) as? [String: Any] else { throw Unreadable() }
        servers["helium"] = ["command": helper]
        settings["mcpServers"] = servers
        return try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }
}
