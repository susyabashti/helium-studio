import Foundation

/// The agents Helium knows how to be added to.
enum Agent: String, CaseIterable, Identifiable {
    case claudeCode = "Claude Code"
    case codex = "Codex"
    case gemini = "Gemini CLI"
    case cursor = "Cursor"
    case other = "Another agent"

    var id: Self { self }

    enum Way {
        /// A line for Terminal, or a piece of settings.
        case copy(String)
        case open(URL)
    }

    /// How to add Helium to it.
    var way: Way {
        let helper = Self.helper, quoted = "\"\(helper)\""
        switch self {
        case .claudeCode: return .copy("claude mcp add --scope user helium -- \(quoted)")
        case .codex: return .copy("codex mcp add helium -- \(quoted)")
        case .gemini: return .copy("gemini mcp add --scope user helium \(quoted)")
        case .cursor:
            let config = Data(Self.json(["command": helper], isPretty: false).utf8).base64EncodedString()
            var link = URLComponents(string: "cursor://anysphere.cursor-deeplink/mcp/install")!
            // A plus sign in a query is read as a space unless it is escaped.
            link.percentEncodedQuery = "name=helium&config=\(config.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)"
            return .open(link.url!)
        case .other: return .copy(Self.json(["mcpServers": ["helium": ["command": helper]]]))
        }
    }

    var hint: String {
        switch self {
        case .claudeCode, .codex, .gemini: "Paste one line in Terminal"
        case .cursor: "Opens Cursor, which asks you to confirm"
        case .other: "Paste this into its MCP settings"
        }
    }

    private static let helper = Bundle.main.bundleURL.appending(path: "Contents/Helpers/helium-mcp").path

    private static func json(_ value: Any, isPretty: Bool = true) -> String {
        let data = try? JSONSerialization.data(withJSONObject: value, options: isPretty ? [.prettyPrinted, .withoutEscapingSlashes] : .withoutEscapingSlashes)
        return String(decoding: data ?? Data(), as: UTF8.self)
    }

    /// Agents introduce themselves with names such as `claude-code` or `codex-mcp-client`.
    static func name(_ introduction: String?) -> String {
        guard let introduction, !introduction.isEmpty else { return "An agent" }
        let known = [("claude-code", "Claude Code"), ("claude", "Claude"), ("codex", "Codex"), ("gemini", "Gemini CLI"), ("cursor", "Cursor")]
        return known.first { introduction.lowercased().hasPrefix($0.0) }?.1 ?? introduction
    }
}
