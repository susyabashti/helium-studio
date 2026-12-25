import Foundation

/// Something an agent can do. The names and texts are all it gets to see, so they say everything it needs to know.
public struct Tool: Sendable {
    public var name: String
    public var title: String
    public var about: String
    /// JSON Schema.
    public var schema: String
    public var isReadOnly = false
}

/// An agent asking for something, on its way from the helper to the app.
public struct ToolCall: Codable, Sendable {
    public var tool: String
    /// A JSON object.
    public var arguments: String
    /// The agent's name for itself, such as `claude-code`.
    public var agent: String?
    /// Set when it comes from the agent that Helium started, which answers what the person said to Helium.
    public var isPartner: Bool?
    /// The same for all calls that the agent makes for one request, if it tells.
    public var turn: String?

    public init(tool: String, arguments: String, agent: String? = nil, isPartner: Bool? = nil, turn: String? = nil) {
        self.tool = tool
        self.arguments = arguments
        self.agent = agent
        self.isPartner = isPartner
        self.turn = turn
    }

    /// One that Helium makes itself.
    public init(tool: String, _ arguments: JSON) {
        self.init(tool: tool, arguments: (try? JSONEncoder().encode(arguments)).map { String(decoding: $0, as: UTF8.self) } ?? "{}")
    }
}

/// What the agent gets to read, and sometimes to hear.
public struct ToolAnswer: Codable, Equatable, Sendable {
    public var text: String
    public var isError: Bool
    /// A WAV file for the agent to listen to. Whoever hands it on deletes it.
    public var sound: URL?

    public init(_ text: String, isError: Bool = false) {
        self.text = text
        self.isError = isError
    }
}

/// A call that can't be carried out. The text says how to do it right.
struct Refusal: Error {
    var text: String
    init(_ text: String) { self.text = text }
}
