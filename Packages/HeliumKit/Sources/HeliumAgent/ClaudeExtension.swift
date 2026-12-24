import Foundation

/// What the Claude app installs tools from: a zipped folder that says what they are and how to start them.
/// The format is described at https://github.com/modelcontextprotocol/mcpb/blob/main/MANIFEST.md.
public enum ClaudeExtension {
    /// The files in the folder, by name. They start the helper that is inside the app, so updating the app updates the tools.
    public static func files(helper: String, version: String, icon: Data) throws -> [String: Data] {
        let manifest: [String: Any] = [
            "manifest_version": "0.3",
            "name": "helium-studio",
            "display_name": "Helium Studio",
            "version": version,
            "description": "Make music in Helium Studio by asking for it.",
            "author": ["name": "Helium Studio"],
            "homepage": "https://github.com/susyabashti/helium-studio",
            "icon": "icon.png",
            "server": [
                "type": "binary",
                "entry_point": "helium-mcp",
                "mcp_config": ["command": "/bin/sh", "args": ["${__dirname}/helium-mcp"], "env": [String: String]()],
            ],
            "tools": Tools.all.map { ["name": $0.name, "description": $0.title] },
            "compatibility": ["platforms": ["darwin"]],
        ]
        let quoted = "'" + helper.replacing("'", with: #"'\''"#) + "'"
        return [
            "manifest.json": try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
            "helium-mcp": Data("exec \(quoted)\n".utf8),
            "icon.png": icon,
        ]
    }
}
