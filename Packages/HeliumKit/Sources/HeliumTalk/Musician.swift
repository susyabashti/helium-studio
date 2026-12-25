import Foundation
import HeliumAgent
import HeliumSong

/// An agent Helium can start by itself. Only agents that were tried with Helium are in the list.
public struct Musician: Identifiable, Hashable, Sendable {
    public let name: String
    /// Its command-line program, which the person installs and signs in to.
    public let program: String
    /// What to do in Terminal to sign in.
    public let signIn: String
    public let website: URL
    /// The oldest version that works with Helium.
    let oldest: Version
    let arguments: [String]
    let adapter: Adapter?

    public var id: String { program }

    /// Some agents don't speak the Agent Client Protocol themselves. A small program from the people behind the
    /// protocol does it for them, and needs Node.js.
    struct Adapter: Hashable, Sendable {
        let package: String
        let version: String
        /// The variable that tells it to use the program that is already on this Mac.
        let variable: String
        /// More variables, for what the agent can't be told once it runs.
        var settings: [String: String] = [:]
    }

    public static let all = [
        Musician(
            name: "Claude", program: "claude", signIn: "claude auth login", website: URL(string: "https://claude.com/product/claude-code")!, oldest: "2.1.327", arguments: [],
            adapter: Adapter(package: "@agentclientprotocol/claude-agent-acp", version: "0.119.2", variable: "CLAUDE_CODE_EXECUTABLE")
        ),
        Musician(
            name: "Codex", program: "codex", signIn: "codex login", website: URL(string: "https://openai.com/codex")!, oldest: "0.166", arguments: [],
            // Without this it runs commands, reads any file on the Mac, and has a second model say yes to what it does. This way it
            // has no commands, and asks Helium. Its settings on this Mac stay as they are.
            adapter: Adapter(
                package: "@agentclientprotocol/codex-acp", version: "2.17.0", variable: "CODEX_PATH",
                settings: [
                    "INITIAL_AGENT_MODE": "read-only", "CODEX_CONFIG": #"{"features":{"shell_tool":false,"view_image":false}}"#,
                    // Who has added Helium to Codex has a server with the same name there. Without this, that one wins, and it
                    // leads to another copy of Helium, or doesn't know that Helium itself is asking.
                    "DISABLE_MCP_CONFIG_FILTERING": "true",
                ]
            )
        ),
        Musician(
            name: "Antigravity", program: "agy", signIn: "agy acp --login", website: URL(string: "https://antigravity.google/download")!, oldest: "1.5", arguments: ["acp"],
            adapter: nil
        ),
    ]

    static let oldestNode: Version = "22"
}

/// The person's own setup, as their Terminal has it. Apps are started without it.
public struct Workshop: Sendable {
    public enum Obstacle: LocalizedError, Equatable {
        case notInstalled(Musician)
        case tooOld(Musician)
        case needsNode(Musician)
        case notReady(Musician, reason: String)

        public var errorDescription: String? {
            switch self {
            case .notInstalled(let musician): "\(musician.name) is not on this Mac yet."
            case .tooOld(let musician): "\(musician.name) needs an update first."
            case .needsNode(let musician): "\(musician.name) needs Node.js \(Musician.oldestNode) or newer to work with Helium."
            case .notReady(let musician, let reason): "\(musician.name) could not be set up. \(reason)"
            }
        }
    }

    let environment: [String: String]
    /// Where adapters are kept.
    let folder: URL

    /// Asks the person's shell, because that is where they say where their programs are.
    public static func open() async -> Workshop {
        var environment = ProcessInfo.processInfo.environment
        let shell = environment["SHELL"] ?? "/bin/zsh", mark = "HELIUM-\(UUID().uuidString)"
        let ask = Command(shell, ["-ilc", "printf %s '\(mark)'; /usr/bin/env -0"], environment: environment, in: .homeDirectory)
        if let answer = try? await ask.run(within: .seconds(8)), let start = answer.output.range(of: Data(mark.utf8))?.upperBound {
            for entry in answer.output[start...].split(separator: 0) {
                let pair = String(decoding: entry, as: UTF8.self).split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                if pair.count == 2 { environment[String(pair[0])] = String(pair[1]) }
            }
        }
        return Workshop(environment: environment, folder: Songbook.home.appending(path: "Agents"))
    }

    init(environment: [String: String], folder: URL) {
        self.environment = environment
        self.folder = folder
    }

    /// The program's path. The usual places come after the ones the person's shell knows.
    func find(_ program: String) -> String? {
        let home = environment["HOME"] ?? NSHomeDirectory()
        let usual = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.npm-global/bin", "\(home)/.bun/bin", "\(home)/.volta/bin"]
        let folders = (environment["PATH"] ?? "").split(separator: ":").map(String.init) + usual
        return folders.lazy.map { "\($0)/\(program)" }.first { path in
            var isFolder: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) && !isFolder.boolValue && FileManager.default.isExecutableFile(atPath: path)
        }
    }

    public func has(_ musician: Musician) -> Bool { find(musician.program) != nil }

    /// Everything it takes to start the agent. Fetches its adapter first if it needs one, which takes a few seconds and
    /// happens once.
    public func prepare(_ musician: Musician) async throws -> Command {
        guard let program = find(musician.program) else { throw Obstacle.notInstalled(musician) }
        if let version = await version(of: program), version < musician.oldest { throw Obstacle.tooOld(musician) }
        guard let adapter = musician.adapter else { return Command(program, musician.arguments, environment: environment) }
        guard let node = find("node"), let version = await version(of: node), version >= Musician.oldestNode else { throw Obstacle.needsNode(musician) }

        let home = folder.appending(path: musician.program), package = home.appending(path: "node_modules/\(adapter.package)")
        if installed(package)?.version != adapter.version { try await fetch(adapter, for: musician, into: home) }
        guard let script = installed(package)?.script else { throw Obstacle.notReady(musician, reason: "Its adapter is incomplete.") }
        var environment = environment.merging(adapter.settings) { $1 }
        environment[adapter.variable] = program
        return Command(node, [script] + musician.arguments, environment: environment)
    }

    private func version(of program: String) async -> Version? {
        guard let answer = try? await Command(program, ["--version"], environment: environment).run(within: .seconds(10)) else { return nil }
        return Version(in: String(decoding: answer.output, as: UTF8.self))
    }

    private struct Package: Decodable {
        var version: String
        var bin: [String: String]
    }

    private func installed(_ folder: URL) -> (version: String, script: String)? {
        guard let data = try? Data(contentsOf: folder.appending(path: "package.json")), let package = try? JSONDecoder().decode(Package.self, from: data),
              let script = package.bin.values.first else { return nil }
        return (package.version, folder.appending(path: script).path)
    }

    /// Leaves out the optional parts, which are second copies of the agents themselves, and runs none of the scripts
    /// that packages may bring.
    private func fetch(_ adapter: Musician.Adapter, for musician: Musician, into home: URL) async throws {
        guard let npm = find("npm") else { throw Obstacle.needsNode(musician) }
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let install = Command(npm, [
            "install", "--prefix", home.path, "--omit=optional", "--ignore-scripts", "--no-audit", "--no-fund", "--loglevel=error",
            "\(adapter.package)@\(adapter.version)",
        ], environment: environment, in: home)
        let outcome = try await install.run(within: .seconds(180))
        guard outcome.status == 0 else {
            let reason = outcome.errors.split(separator: "\n").last { !$0.contains("A complete log") }.map(String.init) ?? "npm ended with \(outcome.status)."
            throw Obstacle.notReady(musician, reason: reason)
        }
    }
}

/// Numbers such as 2.1.327. Whatever follows them is ignored.
struct Version: Comparable, Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    var numbers: [Int]

    /// The first version in a sentence such as `codex-cli 0.179.0`.
    init?(in text: String) {
        guard let match = text.firstMatch(of: /\d+(\.\d+)*/) else { return nil }
        numbers = match.output.0.split(separator: ".").compactMap { Int($0) }
    }

    init(stringLiteral value: String) { numbers = value.split(separator: ".").compactMap { Int($0) } }

    var description: String { numbers.map(String.init).joined(separator: ".") }

    static func < (a: Version, b: Version) -> Bool {
        for index in 0..<max(a.numbers.count, b.numbers.count) {
            let (x, y) = (index < a.numbers.count ? a.numbers[index] : 0, index < b.numbers.count ? b.numbers[index] : 0)
            if x != y { return x < y }
        }
        return false
    }
}
