import AppKit

/// The agents Helium knows how to be added to.
enum Agent: String, CaseIterable, Identifiable {
    case claude = "Claude"
    case antigravity = "Antigravity"
    case cursor = "Cursor"
    case claudeCode = "Claude Code"
    case codex = "Codex"
    case antigravityCLI = "Antigravity CLI"
    case other = "Any other agent"

    var id: Self { self }

    enum Way {
        /// A line for Terminal, or a piece of settings.
        case copy(String)
        /// The app asks to confirm it.
        case open(URL)
        case claudeApp
        /// Helium writes it into the app's settings.
        case antigravityApp
    }

    /// How to add Helium to it.
    var way: Way {
        let helper = Self.helper, quoted = "\"\(helper)\""
        switch self {
        case .claude: return .claudeApp
        case .antigravity: return .antigravityApp
        case .cursor:
            let config = Data(Self.json(["command": helper], isPretty: false).utf8).base64EncodedString()
            var link = URLComponents(string: "cursor://anysphere.cursor-deeplink/mcp/install")!
            // A plus sign in a query is read as a space unless it is escaped.
            link.percentEncodedQuery = "name=helium&config=\(config.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)"
            return .open(link.url!)
        case .claudeCode: return .copy("claude mcp add --scope user helium -- \(quoted)")
        case .codex: return .copy("codex mcp add helium -- \(quoted)")
        case .antigravityCLI: return .copy("agy mcp add helium -- \(quoted)")
        case .other: return .copy(Self.json(["mcpServers": ["helium": ["command": helper]]]))
        }
    }

    /// The ones with a window of their own that are on this Mac.
    static var apps: [Agent] {
        var apps: [Agent] = []
        if ClaudeApp.location != nil { apps.append(.claude) }
        if NSWorkspace.shared.urlForApplication(toOpen: URL(string: "antigravity://")!) != nil { apps.append(.antigravity) }
        if NSWorkspace.shared.urlForApplication(toOpen: URL(string: "cursor://")!) != nil { apps.append(.cursor) }
        return apps
    }

    static let terminal: [Agent] = [.claudeCode, .codex, .antigravityCLI]

    static let helper = Bundle.main.bundleURL.appending(path: "Contents/Helpers/helium-mcp").path
    /// macOS runs a downloaded app from a temporary place until it is moved. An agent would not find the helper there later.
    static let isHelperStaying = !Bundle.main.bundlePath.contains("/AppTranslocation/")

    private static func json(_ value: Any, isPretty: Bool = true) -> String {
        let data = try? JSONSerialization.data(withJSONObject: value, options: isPretty ? [.prettyPrinted, .withoutEscapingSlashes] : .withoutEscapingSlashes)
        return String(decoding: data ?? Data(), as: UTF8.self)
    }

    /// Agents introduce themselves with names such as `claude-code` or `codex-mcp-client`.
    static func name(_ introduction: String?) -> String {
        guard let introduction, !introduction.isEmpty else { return "An agent" }
        let known = [("claude-code", "Claude Code"), ("claude", "Claude"), ("codex", "Codex"), ("antigravity", "Antigravity"), ("agy", "Antigravity"), ("cursor", "Cursor")]
        return known.first { introduction.lowercased().hasPrefix($0.0) }?.1 ?? introduction
    }
}
