import Foundation
import Testing
@testable import HeliumTalk

/// A home folder with programs that only know their version, and adapters that are there already.
private struct Home {
    let folder = FileManager.default.temporaryDirectory.appending(path: "helium-\(UUID().uuidString.prefix(8))")

    init(_ programs: [String: String]) throws {
        let bin = folder.appending(path: ".local/bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        for (program, version) in programs {
            let file = bin.appending(path: program)
            try "#!/bin/sh\necho \(version)\n".write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        }
        for case (let program, let adapter?) in Musician.all.map({ ($0.program, $0.adapter) }) {
            let package = folder.appending(path: "Agents/\(program)/node_modules/\(adapter.package)")
            try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
            try #"{"version": "\#(adapter.version)", "bin": {"adapter": "start.js"}}"#.write(to: package.appending(path: "package.json"), atomically: true, encoding: .utf8)
        }
    }

    var workshop: Workshop {
        Workshop(environment: ["HOME": folder.path, "PATH": "/nowhere", "CODEX_HOME": "/theirs"], folder: folder.appending(path: "Agents"))
    }
}

@Suite struct WorkshopTests {
    private static func musician(_ program: String) throws -> Musician { try #require(Musician.all.first { $0.program == program }) }

    /// It would run commands and read files otherwise, and wouldn't ask Helium.
    @Test func codexStartsWithoutCommands() async throws {
        let home = try Home(["codex": "codex-cli 0.178.0", "node": "v22.1.0"])
        let command = try await home.workshop.prepare(Self.musician("codex"))
        #expect(command.program.hasSuffix("/node") && command.arguments.first?.hasSuffix("codex-acp/start.js") == true)
        #expect(command.environment["CODEX_PATH"]?.hasSuffix("/.local/bin/codex") == true)
        #expect(command.environment["INITIAL_AGENT_MODE"] == "read-only")
        #expect(command.environment["DISABLE_MCP_CONFIG_FILTERING"] == "true")              // or a Helium in Codex's own settings wins
        let config = try JSONDecoder().decode([String: [String: Bool]].self, from: Data(#require(command.environment["CODEX_CONFIG"]).utf8))
        #expect(config == ["features": ["shell_tool": false, "view_image": false]])
        #expect(command.environment["CODEX_HOME"] == "/theirs")                          // where its own settings are
    }

    @Test func otherAgentsHearNothingOfIt() async throws {
        let home = try Home(["claude": "2.1.400 (Claude Code)", "agy": "1.6.4", "node": "v22.1.0"])
        for program in ["claude", "agy"] {
            let command = try await home.workshop.prepare(Self.musician(program))
            #expect(command.environment.keys.allSatisfy { !$0.hasPrefix("CODEX_C") && $0 != "INITIAL_AGENT_MODE" })
        }
    }

    @Test func whatIsMissingIsSaid() async throws {
        let codex = try Self.musician("codex")
        await #expect(throws: Workshop.Obstacle.notInstalled(codex)) { _ = try await Home([:]).workshop.prepare(codex) }
        await #expect(throws: Workshop.Obstacle.tooOld(codex)) { _ = try await Home(["codex": "codex-cli 0.9"]).workshop.prepare(codex) }
        await #expect(throws: Workshop.Obstacle.needsNode(codex)) { _ = try await Home(["codex": "codex-cli 0.178.0", "node": "v18.0.0"]).workshop.prepare(codex) }
    }
}
