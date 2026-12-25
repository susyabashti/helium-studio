// Agents start this and talk MCP to it over standard input and output. It answers what the tools are by itself, so
// an agent can start up without Helium Studio opening. The first call that needs the song opens the app.

import Foundation
import HeliumAgent
import MCP

/// The app this helper lives in, at Helium Studio.app/Contents/Helpers/helium-mcp. A copy that is being tested
/// (see `Songbook.home`) is opened by whoever is testing it.
let app: URL? = {
    guard ProcessInfo.processInfo.environment["HELIUM_HOME"] == nil, let helper = Bundle.main.executableURL?.resolvingSymlinksInPath() else { return nil }
    let app = helper.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return app.pathExtension == "app" ? app : nil
}()

/// Hands calls to the app, and opens it when it is closed.
actor Studio {
    private var opening: Task<Void, any Error>?

    func answer(_ call: ToolCall) async throws -> ToolAnswer {
        do {
            return try await Bridge.send(call)
        } catch Bridge.Failure.system {
            try await open()
            return try await Bridge.send(call)
        }
    }

    /// Several calls can find the app closed at the same time. It is opened once.
    private func open() async throws {
        let task = opening ?? Task {
            guard let app else { throw Closed.noApp }
            let open = Process()
            open.executableURL = URL(filePath: "/usr/bin/open")
            open.arguments = [app.path]
            open.standardOutput = FileHandle.nullDevice                       // standard output belongs to the agent
            try open.run()
            for _ in 0..<200 {
                try await Task.sleep(for: .milliseconds(100))
                if Bridge.isAnswered { return }
            }
            throw Closed.noAnswer
        }
        opening = task
        defer { opening = nil }
        try await task.value
    }

    enum Closed: LocalizedError {
        case noApp, noAnswer

        var errorDescription: String? {
            switch self {
            case .noApp: "Helium Studio is not open. Ask the person to open it, then try again."
            case .noAnswer: "Helium Studio did not open. Ask the person to open it by hand, then try again."
            }
        }
    }
}

let studio = Studio()
let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
/// Helium started the agent itself.
let isPartner = ProcessInfo.processInfo.environment[Tools.partnerVariable] != nil
let server = Server(
    info: Implementation(name: "helium-studio", version: version, title: "Helium Studio"), instructions: isPartner ? Tools.instructionsForPartner : Tools.instructions
)

for tool in isPartner ? Tools.forPartner : Tools.all {
    let schema = try JSONDecoder().decode(Value.self, from: Data(tool.schema.utf8))
    let definition = MCP.Tool(
        name: tool.name, description: tool.about, inputSchema: schema, title: tool.title,
        annotations: [.readOnly(tool.isReadOnly), .destructive(false), .openWorld(false)]
    )
    await server.addTool(definition) { arguments, context in
        let text = String(decoding: try JSONEncoder().encode(arguments), as: UTF8.self)
        // Codex says which calls belong together.
        let turn = context.meta?["x-codex-turn-metadata"]?.objectValue?["turn_id"]?.stringValue
        let answer = try await studio.answer(ToolCall(tool: tool.name, arguments: text, agent: context.clientInfo?.name, isPartner: isPartner, turn: turn))
        guard !answer.isError, let place = answer.sound else { return answer.isError ? .error(answer.text) : .text(answer.text) }
        defer { try? FileManager.default.removeItem(at: place) }
        return [.text(answer.text), .audio(try Data(contentsOf: place), mimeType: "audio/wav")]
    }
}

try await server.start(transport: InOrder(StdioTransport()))
try await server.waitUntilFinished()
