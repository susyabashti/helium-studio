import Foundation
import HeliumAgent
import HeliumSong
import Synchronization
import Testing
@testable import HeliumTalk

/// An agent that follows a script. It writes down what it was sent, one message a line, in a file next to it.
private struct ScriptedAgent {
    let folder: URL

    init(_ script: String) throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "helium-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let common = """
            import json, os, sys
            heard = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "heard"), "w")
            def send(message):
                message["jsonrpc"] = "2.0"
                print(json.dumps(message), flush=True)
            def answer(message, result): send({"id": message["id"], "result": result})
            def update(**update): send({"method": "session/update", "params": {"sessionId": "s1", "update": update}})
            def hear():
                line = sys.stdin.readline()
                if not line: sys.exit(0)
                heard.write(line); heard.flush()
                return json.loads(line)

            """
        try (common + script).write(to: folder.appending(path: "agent.py"), atomically: true, encoding: .utf8)
    }

    var command: Command { Command("/usr/bin/env", ["python3", folder.appending(path: "agent.py").path], environment: ProcessInfo.processInfo.environment) }

    var heard: [JSON] {
        let text = (try? String(contentsOf: folder.appending(path: "heard"), encoding: .utf8)) ?? ""
        return text.split(separator: "\n").compactMap { try? JSONDecoder().decode(JSON.self, from: Data($0.utf8)) }
    }

    func partner(wishes: [Choice.Kind: String] = [:], onEvent: @escaping @Sendable (Partner.Event) -> Void = { _ in }) throws -> Partner {
        try Partner(command, tools: .init(helper: "/helium-mcp", environment: ["HELIUM_HOME": "/elsewhere"]), folder: folder.appending(path: "work"), wishes: wishes, onEvent: onEvent)
    }

    /// What it was asked to set, in order, such as "model=slow".
    var settings: [String] {
        heard.filter { $0["method"]?.text == "session/set_config_option" }.compactMap { message in
            message["params"].map { "\($0["configId"]?.text ?? "")=\($0["value"]?.text ?? "")" }
        }
    }
}

private final class Events: Sendable {
    private let list = Mutex<[Partner.Event]>([])
    var all: [Partner.Event] { list.withLock(\.self) }
    func add(_ event: Partner.Event) { list.withLock { $0.append(event) } }
}

@Suite(.timeLimit(.minutes(1))) struct PartnerTests {
    private static let greeting = """
        m = hear(); answer(m, {"protocolVersion": 1, "agentCapabilities": {"sessionCapabilities": {"systemPrompt": {}}}, "authMethods": []})

        """

    @Test func aSentenceBecomesToolCallsAndAnAnswer() async throws {
        let agent = try ScriptedAgent(Self.greeting + """
            m = hear(); answer(m, {"sessionId": "s1", "configOptions": [
                {"id": "effort", "name": "Effort", "category": "thought_level", "type": "select", "currentValue": "high", "options": [{"value": "low", "name": "Low"}, {"value": "high", "name": "High"}]},
                {"id": "mode", "name": "Mode", "category": "mode", "type": "select", "currentValue": "auto", "options": [{"value": "default", "name": "Default"}, {"value": "auto", "name": "Auto"}]}]})
            for _ in range(2): m = hear(); answer(m, {"configOptions": []})
            m = hear()
            update(sessionUpdate="agent_message_chunk", content={"type": "text", "text": "Let me see."})
            update(sessionUpdate="tool_call", toolCallId="a", title="mcp__helium__notes_write", rawInput={})
            update(sessionUpdate="tool_call_update", toolCallId="a", rawInput={"track": "Bass", "notes": []})
            update(sessionUpdate="tool_call", toolCallId="b", title="helium: track_add", rawInput={"server": "helium", "tool": "track_add", "arguments": {"name": "Pad"}})
            send({"id": 90, "method": "session/request_permission", "params": {"sessionId": "s1", "toolCall": {"toolCallId": "a"}, "options": [
                {"optionId": "no", "name": "No", "kind": "reject_once"}, {"optionId": "yes", "name": "Yes", "kind": "allow_once"}, {"optionId": "always", "name": "Always", "kind": "allow_always"}]}})
            hear()
            send({"id": 91, "method": "session/request_permission", "params": {"sessionId": "s1", "toolCall": {"toolCallId": "c", "title": "rm -rf helium", "rawInput": {"command": "rm -rf helium"}}, "options": [
                {"optionId": "yes", "name": "Yes", "kind": "allow_once"}, {"optionId": "no", "name": "No", "kind": "reject_once"}]}})
            hear()
            send({"id": 92, "method": "fs/read_text_file", "params": {"sessionId": "s1", "path": "/etc/hosts"}})
            hear()
            update(sessionUpdate="agent_message_chunk", content={"type": "text", "text": "The bass walks "})
            update(sessionUpdate="agent_message_chunk", content={"type": "text", "text": "now."})
            answer(m, {"stopReason": "end_turn"})
            hear()
            """)
        let events = Events(), partner = try agent.partner { events.add($0) }
        let reply = try await partner.ask("make the bass livelier", song: "122 BPM")
        await partner.stop()

        #expect(reply == Partner.Reply(text: "The bass walks now.", isComplete: true))
        #expect(events.all.filter { if case .offers = $0 { false } else { true } } == [
            .says("Let me see."), .reaches(tool: "notes_write", track: nil), .reaches(tool: "notes_write", track: "Bass"), .reaches(tool: "track_add", track: nil),
            .says("The bass walks "), .says("The bass walks now."),
        ])

        let heard = agent.heard
        let new = try #require(heard.first { $0["method"]?.text == "session/new" }?["params"])
        #expect(new["systemPrompt"]?["mode"]?.text == "append")
        #expect(new["cwd"]?.text == agent.folder.appending(path: "work").path)
        let server = try #require(new["mcpServers"]?.list?.first)
        #expect(server["command"]?.text == "/helium-mcp" && server["env"]?.list == [["name": "HELIUM_HOME", "value": "/elsewhere"], ["name": "HELIUM_PARTNER", "value": "1"]])
        #expect(heard.filter { $0["method"]?.text == "session/set_config_option" }.map { $0["params"]?["value"]?.text } == ["low", "default"])
        let prompt = heard.first { $0["method"]?.text == "session/prompt" }?["params"]?["prompt"]?.list
        #expect(prompt?.compactMap { $0["text"]?.text } == ["<song>\n122 BPM\n</song>", "make the bass livelier"])
        #expect(heard.first { $0["id"]?.number == 90 }?["result"]?["outcome"] == ["outcome": "selected", "optionId": "always"])
        #expect(heard.first { $0["id"]?.number == 91 }?["result"]?["outcome"] == ["outcome": "selected", "optionId": "no"])
        #expect(heard.first { $0["id"]?.number == 92 }?["error"]?["code"]?.number == -32601)
    }

    @Test func onlyAnAnswerOrAQuestionIsShown() {
        func line(_ text: String, isComplete: Bool = true, _ hasChanged: Bool) -> String? { Partner.Reply(text: text, isComplete: isComplete).line(besideAChange: hasChanged) }
        #expect(line("Slow and dreamy now.", true) == nil)
        #expect(line("Slow and dreamy now.\nCalmer, or more to dance to? \n", true) == "Calmer, or more to dance to?")
        #expect(line("\nIt sounds like disco.\nMore of it?", false) == "It sounds like disco.")
        #expect(line("Calmer, or", isComplete: false, false) == nil && line(" \n", false) == nil && line("", true) == nil)
    }

    /// Three models. The thinking depends on the model, and the one called "plain" has none. It refuses the one called "secret".
    private static let models = greeting + """
        levels = {"quick": ["low", "high"], "clever": ["low", "medium", "high", "xhigh"], "plain": [], "secret": ["low"]}
        now = {"model": "quick", "effort": "high", "mode": "default"}
        def options():
            model = {"id": "model", "name": "Model", "category": "model", "type": "select", "currentValue": now["model"], "options": [
                {"group": "all", "name": "All", "options": [{"value": m, "name": m.capitalize(), "description": "A model"} for m in levels]}]}
            effort = {"id": "effort", "name": "Reasoning effort", "category": "thought_level", "type": "select", "currentValue": now["effort"], "options": [
                {"value": l, "name": l.capitalize()} for l in levels[now["model"]]]}
            mode = {"id": "mode", "name": "Mode", "category": "mode", "type": "select", "currentValue": now["mode"], "options": [{"value": "default", "name": "Default"}]}
            return [model] + ([effort] if levels[now["model"]] else []) + [mode]
        m = hear(); answer(m, {"sessionId": "s1", "configOptions": options()})
        while True:
            m = hear()
            if m["method"] == "session/prompt":
                now["model"] = "plain"
                update(sessionUpdate="config_option_update", configOptions=options())
                answer(m, {"stopReason": "end_turn"})
            elif m["params"]["value"] == "secret":
                send({"id": m["id"], "error": {"code": -32603, "message": "This model needs another plan."}})
            else:
                now[m["params"]["configId"]] = m["params"]["value"]
                if now["effort"] not in levels[now["model"]]: now["effort"] = (levels[now["model"]] or [None])[-1]
                answer(m, {"configOptions": options()})

        """

    private static func chosen(_ choices: [Choice]) -> [String] { choices.map(\.chosen) }

    @Test func thinkingStartsLowAndTheModelIsTheAgentsOwn() async throws {
        let agent = try ScriptedAgent(Self.models), partner = try agent.partner()
        try await partner.getReady()
        let choices = await partner.choices
        await partner.stop()
        #expect(Self.chosen(choices) == ["quick", "low"])
        #expect(choices.first?.options.map(\.name) == ["Quick", "Clever", "Plain", "Secret"])
        #expect(Choice.summary(of: choices) == "Quick · Low")
        #expect(agent.settings == ["effort=low"])
    }

    @Test func wishesComeTrueAtTheStart() async throws {
        let agent = try ScriptedAgent(Self.models), partner = try agent.partner(wishes: [.thinking: "xhigh", .model: "clever", .speed: "fast"])
        try await partner.getReady()
        let choices = await partner.choices
        await partner.stop()
        #expect(Self.chosen(choices) == ["clever", "xhigh"])
        #expect(Choice.summary(of: choices) == "Clever · Extra high")
        #expect(agent.settings == ["model=clever", "effort=xhigh"])                     // the model first, or there is no such thinking
    }

    @Test func aModelThatIsGoneIsNoTrouble() async throws {
        let agent = try ScriptedAgent(Self.models), partner = try agent.partner(wishes: [.model: "retired", .thinking: "high"])
        try await partner.getReady()
        #expect(Self.chosen(await partner.choices) == ["quick", "high"])
        await partner.stop()
    }

    @Test func thinkingFollowsFromModelToModel() async throws {
        let agent = try ScriptedAgent(Self.models), events = Events(), partner = try agent.partner { events.add($0) }
        try await partner.choose("clever", for: .model)
        #expect(Self.chosen(await partner.choices) == ["clever", "low"])
        try await partner.choose("medium", for: .thinking)
        try await partner.choose("plain", for: .model)
        #expect(Self.chosen(await partner.choices) == ["plain"])
        #expect(Choice.summary(of: await partner.choices) == "Plain")
        try await partner.choose("clever", for: .model)
        #expect(Self.chosen(await partner.choices) == ["clever", "medium"])
        await partner.stop()
        #expect(events.all.last == .offers(await partner.choices))
    }

    @Test func aModelCanBeRefused() async throws {
        let agent = try ScriptedAgent(Self.models), partner = try agent.partner()
        await #expect(throws: Wire.Refused(code: -32603, message: "This model needs another plan.")) { try await partner.choose("secret", for: .model) }
        #expect(Self.chosen(await partner.choices) == ["quick", "low"])
        try await partner.choose("high", for: .thinking)                                 // and it isn't tried again
        await partner.stop()
        #expect(agent.settings == ["effort=low", "model=secret", "effort=high"])
    }

    /// Some go on with another model by themselves, for example when one is too busy.
    @Test func anAgentCanChangeItsOwnModel() async throws {
        let agent = try ScriptedAgent(Self.models), events = Events(), partner = try agent.partner { events.add($0) }
        _ = try await partner.ask("a bass", song: "")
        #expect(Self.chosen(await partner.choices) == ["plain"])
        #expect(events.all.last == .offers(await partner.choices))
        await partner.stop()
    }

    @Test func choicesAreToldInAFewWords() {
        func summary(_ options: JSON...) -> String { Choice.summary(of: Choice.all(in: options)) }
        func option(_ category: String, _ name: String, _ now: JSON, _ options: JSON...) -> JSON {
            ["id": "x", "name": .text(name), "category": .text(category), "currentValue": now, "options": .list(options)]
        }
        let claude = option("model", "Model", "default", ["value": "default", "name": "Default (recommended)", "description": "Opus 5.6"], ["value": "haiku", "name": "Haiku 5.5"])
        let effort = option("thought_level", "Effort", "default", ["value": "default", "name": "Default"], ["value": "low", "name": "Low"])
        #expect(summary(claude, effort) == "Default (Opus 5.6)")
        let low = option("thought_level", "Effort", "low", ["value": "low", "name": "Low"])
        #expect(summary(low, claude) == "Default (Opus 5.6) · Low")
        func speed(_ now: JSON) -> JSON { option("speed", "Speed", now, ["value": "off", "name": "Standard"], ["value": "fast", "name": "Fast"]) }
        #expect(summary(claude, low, speed("off")) == "Default (Opus 5.6) · Low")
        #expect(summary(claude, low, speed("fast")) == "Default (Opus 5.6) · Low · Fast")
        #expect(summary(claude, option("speed", "Fast mode", "on", ["value": "off", "name": "Off"], ["value": "on", "name": "On"])) == "Default (Opus 5.6) · Fast mode")
        #expect(summary(option("mode", "Mode", "default", ["value": "default", "name": "Default"])).isEmpty)
    }

    /// It finds voices on the web by itself. Files and commands stay out of reach.
    @Test func theWebIsForLookingThingsUp() async throws {
        let options = #"[{"optionId": "always", "name": "Always", "kind": "allow_always"}, {"optionId": "yes", "name": "Yes", "kind": "allow_once"}, {"optionId": "no", "name": "No", "kind": "reject_once"}]"#
        let agent = try ScriptedAgent(Self.greeting + """
            m = hear(); answer(m, {"sessionId": "s1"})
            m = hear()
            update(sessionUpdate="agent_message_chunk", content={"type": "text", "text": "I'll look for one."})
            update(sessionUpdate="tool_call", toolCallId="a", title="Searching the Web", kind="search")
            update(sessionUpdate="tool_call_update", toolCallId="a", title="Searching the Web", kind="search", status="completed")
            update(sessionUpdate="tool_call", toolCallId="b", title="Fetch https://example.com/voices", kind="fetch")
            calls = [
                {"toolCallId": "b"}, {"toolCallId": "c", "title": "Fetching", "kind": "fetch"}, {"toolCallId": "d", "title": "grep verse", "kind": "search"},
                {"toolCallId": "e", "title": "curl https://example.com", "kind": "execute"}, {"toolCallId": "f", "title": "Edit song.txt", "kind": "edit"},
            ]
            for number, call in enumerate(calls):
                send({"id": 90 + number, "method": "session/request_permission", "params": {"sessionId": "s1", "toolCall": call, "options": \(options)}})
                hear()
            update(sessionUpdate="tool_call", toolCallId="g", title="mcp__helium__audio_add", rawInput={"file": "https://example.com/voice.wav"})
            answer(m, {"stopReason": "end_turn"})
            hear()
            """)
        let events = Events(), partner = try agent.partner { events.add($0) }
        _ = try await partner.ask("find some vocals", song: "")
        await partner.stop()
        #expect(events.all == [.says("I'll look for one."), .looksUp, .looksUp, .reaches(tool: "audio_add", track: nil)])
        let answers = (90..<95).map { number in agent.heard.first { $0["id"]?.number == Double(number) }?["result"]?["outcome"]?["optionId"]?.text }
        #expect(answers == ["yes", "yes", "no", "no", "no"])
        let new = agent.heard.first { $0["method"]?.text == "session/new" }?["params"]
        #expect(new?["_meta"]?["claudeCode"]?["options"]?["tools"] == ["WebSearch", "WebFetch"])
    }

    /// Antigravity calls the tools of every server through one of its own.
    @Test func oneToolForAllServersIsLookedInto() async throws {
        let options = #"[{"optionId": "yes", "name": "Yes", "kind": "allow_once"}, {"optionId": "no", "name": "No", "kind": "reject_once"}]"#
        let agent = try ScriptedAgent("""
            m = hear(); answer(m, {"protocolVersion": 1, "agentCapabilities": {"_meta": {"antigravity": {"systemPrompt": {"append": True}}}}})
            m = hear(); answer(m, {"sessionId": "s1"})
            m = hear()
            def call(id, title, **input): return {"toolCallId": id, "name": "call_mcp_tool", "title": title, "kind": "execute", "rawInput": input}
            calls = [
                call("a", "MCP Tool track_add", ServerName="helium", ToolName="track_add", Arguments={"name": "Bass"}),
                call("b", "MCP Tool notes_write", ServerName="helium_14574590", ToolName="notes_write", Arguments={"track": "Bass"}),
                call("c", "MCP Tool track_add", ServerName="other", ToolName="track_add", Arguments={}),
                call("d", "MCP Tool helium", ServerName="helium-files", ToolName="track_add", Arguments={}),
                call("e", "MCP Tool delete_all", ServerName="helium", ToolName="delete_all", Arguments={}),
                {"toolCallId": "f", "title": "helium track_add", "kind": "execute", "rawInput": {"CommandLine": "helium track_add"}},
                {"toolCallId": "g", "title": "File ../mcp/helium/track_add.json", "kind": "read", "rawInput": {"Path": "../mcp/helium/track_add.json"}},
            ]
            for number, call in enumerate(calls):
                update(sessionUpdate="tool_call", **call)
                send({"id": 90 + number, "method": "session/request_permission", "params": {"sessionId": "s1", "toolCall": call, "options": \(options)}})
                hear()
            answer(m, {"stopReason": "end_turn"})
            hear()
            """)
        let events = Events(), partner = try agent.partner { events.add($0) }
        _ = try await partner.ask("a bass", song: "")
        await partner.stop()
        #expect(events.all == [.reaches(tool: "track_add", track: nil), .reaches(tool: "notes_write", track: "Bass")])
        let answers = (90..<97).map { number in agent.heard.first { $0["id"]?.number == Double(number) }?["result"]?["outcome"]?["optionId"]?.text }
        #expect(answers == ["yes", "yes", "no", "no", "no", "no", "no"])
        // It has a place of its own for what it should know, so the sentence comes alone.
        #expect(agent.heard.first { $0["method"]?.text == "session/new" }?["params"]?["_meta"]?["antigravity"]?["systemPrompt"]?["append"]?.text == Partner.briefing)
        #expect(agent.heard.first { $0["method"]?.text == "session/prompt" }?["params"]?["prompt"]?.list?.count == 2)
    }

    // MARK: - Voices

    private static let greetingWithEars = greeting.replacing(#""agentCapabilities": {"#, with: #""agentCapabilities": {"promptCapabilities": {"audio": True}, "#)
    private static let spoken = Sentence("Add a cowbell", heard: "At a cow bell.", voice: Recording(samples: [1, -2, 3], rate: 16_000))

    /// What came with a request, in order. A voice is written as its number of bytes.
    private static func parts(_ request: JSON) -> [String] {
        (request["params"]?["prompt"]?.list ?? []).map { part in part["text"]?.text ?? "\(part["mimeType"]?.text ?? "?"), \(Data(base64Encoded: part["data"]?.text ?? "")?.count ?? 0) bytes" }
    }

    @Test func anAgentThatCanHearGetsTheVoice() async throws {
        let agent = try ScriptedAgent(Self.greetingWithEars + """
            m = hear(); answer(m, {"sessionId": "s1"})
            m = hear()
            for text in ["<said>Add a", " cow bell</said>\\n", "Let me see."]: update(sessionUpdate="agent_message_chunk", content={"type": "text", "text": text})
            update(sessionUpdate="tool_call", toolCallId="a", title="mcp__helium__track_add", rawInput={"name": "Cowbell"})
            update(sessionUpdate="agent_message_chunk", content={"type": "text", "text": "There is a cowbell now."})
            answer(m, {"stopReason": "end_turn"})
            m = hear()
            update(sessionUpdate="agent_message_chunk", content={"type": "text", "text": "<said>What key is this in?</said> D minor."})
            answer(m, {"stopReason": "end_turn"})
            hear()
            """)
        let events = Events(), partner = try agent.partner { events.add($0) }
        try await partner.getReady()
        #expect(await partner.canHear)
        #expect(try await partner.ask(Self.spoken, song: "122 BPM").text == "There is a cowbell now.")
        #expect(try await partner.ask(Self.spoken, song: "122 BPM", with: GivenRecording(words: "A tune:", sound: Recording(samples: [4, 5], rate: 24_000), isNew: true)).text == "D minor.")
        await partner.stop()
        #expect(events.all.filter { if case .hears = $0 { true } else { false } } == [.hears("Add a cow bell"), .hears("What key is this in?")])
        let requests = agent.heard.filter { $0["method"]?.text == "session/prompt" }.map(Self.parts), voice = [Partner.listening("Add a cowbell"), "audio/wav, 50 bytes"]
        #expect(requests == [["<song>\n122 BPM\n</song>"] + voice, ["<song>\n122 BPM\n</song>", "A tune:", "audio/wav, 48 bytes"] + voice])
    }

    /// Some can't take every recording, and most can't take any.
    @Test(arguments: [true, false]) func otherwiseItGetsTheWords(canHear: Bool) async throws {
        let agent = try ScriptedAgent((canHear ? Self.greetingWithEars : Self.greeting) + """
            m = hear(); answer(m, {"sessionId": "s1"})
            if \(canHear ? "True" : "False"): m = hear(); send({"id": m["id"], "error": {"code": -32602, "message": "Unsupported audio"}})
            m = hear()
            update(sessionUpdate="agent_message_chunk", content={"type": "text", "text": "Done."})
            answer(m, {"stopReason": "end_turn"})
            hear()
            """)
        let partner = try agent.partner()
        #expect(try await partner.ask(Self.spoken, song: "") == Partner.Reply(text: "Done.", isComplete: true))
        #expect(await partner.canHear == canHear)
        await partner.stop()
        let requests = agent.heard.filter { $0["method"]?.text == "session/prompt" }
        #expect(requests.count == (canHear ? 2 : 1))
        #expect(Self.parts(try #require(requests.last)) == ["<song>\n\n</song>", "<heard>\nAt a cow bell.\n</heard>", "Add a cowbell"])
    }

    // MARK: - Trouble

    @Test func aQuestionWaitsForWhatWasSaidBefore() async throws {
        let agent = try ScriptedAgent("""
            m = hear()
            send({"method": "told", "params": {}})
            send({"id": 1, "method": "asked", "params": {}})
            hear(); answer(m, {}); hear()
            """)
        let events = Events(), wire = try Wire(agent.command) { method, _ in
            if method == "told" { try await Task.sleep(for: .milliseconds(100)) }
            events.add(.says(method))
            return [:]
        }
        _ = try await wire.ask("go", [:])
        await wire.stop()
        #expect(events.all == [.says("told"), .says("asked")])
    }

    @Test func anAgentWithoutRoomForInstructionsHearsThemFirst() async throws {
        let agent = try ScriptedAgent("""
            m = hear(); answer(m, {"protocolVersion": 1})
            m = hear(); answer(m, {"sessionId": "s1"})
            for _ in range(2): m = hear(); answer(m, {"stopReason": "end_turn"})
            hear()
            """)
        let partner = try agent.partner()
        _ = try await partner.ask("one", song: "")
        _ = try await partner.ask("two", song: "")
        await partner.stop()
        let prompts = agent.heard.filter { $0["method"]?.text == "session/prompt" }.compactMap { $0["params"]?["prompt"]?.list?.count }
        #expect(prompts == [3, 2])
    }

    @Test func signingInComesBeforeTheFirstSentence() async throws {
        let agent = try ScriptedAgent("""
            m = hear(); answer(m, {"protocolVersion": 1, "agentCapabilities": {"auth": {"status": {}}}})
            m = hear(); answer(m, {"state": "unauthenticated"})
            m = hear(); answer(m, {"state": "authenticated"})
            m = hear(); send({"id": m["id"], "error": {"code": -32000, "message": "Authentication required"}})
            m = hear(); answer(m, {"state": "authenticated"})
            m = hear(); answer(m, {"sessionId": "s1"})
            hear()
            """)
        let partner = try agent.partner()
        await #expect(throws: Partner.Failure.needsSignIn) { try await partner.getReady() }
        await #expect(throws: Partner.Failure.needsSignIn) { try await partner.getReady() }
        try await partner.getReady()
        await partner.stop()
        #expect(agent.heard.compactMap { $0["method"]?.text } == ["initialize", "auth/status", "auth/status", "session/new", "auth/status", "session/new"])
    }

    @Test func anAgentThatEndsSaysWhy() async throws {
        let agent = try ScriptedAgent(Self.greeting + """
            hear()
            print("Node 18 is too old", file=sys.stderr)
            sys.exit(1)
            """)
        let partner = try agent.partner()
        await #expect(throws: Wire.Ended(lastWords: "Node 18 is too old")) { try await partner.getReady() }
        await #expect(throws: Wire.Ended.self) { _ = try await partner.ask("anything", song: "") }
    }

    @Test func aSentenceCanBeTakenBack() async throws {
        let agent = try ScriptedAgent(Self.greeting + """
            m = hear(); answer(m, {"sessionId": "s1"})
            m = hear()
            update(sessionUpdate="agent_thought_chunk", content={"type": "text", "text": "Hmm"})
            assert hear()["method"] == "session/cancel"
            answer(m, {"stopReason": "cancelled"})
            hear()
            """)
        let partner = try agent.partner()
        async let reply = partner.ask("no wait", song: "")
        while !agent.heard.contains(where: { $0["method"]?.text == "session/prompt" }) { try await Task.sleep(for: .milliseconds(5)) }
        await partner.cancel()
        #expect(try await reply == Partner.Reply(text: "", isComplete: false))
        await partner.stop()
    }

    /// Antigravity remembered what it was told to drop, and did it along with the next sentence.
    @Test func whatWasTakenBackStaysUndone() async throws {
        let agent = try ScriptedAgent(Self.greeting + """
            m = hear(); answer(m, {"sessionId": "s1"})
            m = hear()
            assert hear()["method"] == "session/cancel"
            answer(m, {"stopReason": "cancelled"})
            for _ in range(2): m = hear(); answer(m, {"stopReason": "end_turn"})
            hear()
            """)
        let partner = try agent.partner()
        async let reply = partner.ask("strings", song: "")
        while !agent.heard.contains(where: { $0["method"]?.text == "session/prompt" }) { try await Task.sleep(for: .milliseconds(5)) }
        await partner.cancel()
        _ = try await reply
        _ = try await partner.ask("a lead", song: "")
        _ = try await partner.ask("a bass", song: "")
        await partner.stop()
        let requests = agent.heard.filter { $0["method"]?.text == "session/prompt" }.map { $0["params"]?["prompt"]?.list?.compactMap { $0["text"]?.text } ?? [] }
        #expect(requests.map { $0.contains(Partner.takenBack) } == [false, true, false])
        #expect(requests.map(\.last) == ["strings", "a lead", "a bass"])
    }

    /// Has as many sessions as it is asked for, and says in which one it hears a sentence. Opening one takes a moment.
    private static func sessions(canClose: Bool = true) -> String {
        """
        import time
        m = hear(); answer(m, {"protocolVersion": 1, "agentCapabilities": {"sessionCapabilities": {"systemPrompt": {}\(canClose ? #", "close": {}"# : "")}}, "authMethods": []})
        number = 0
        models = {}
        def options(s): return [{"id": "model", "name": "Model", "category": "model", "type": "select", "currentValue": models[s], "options": [{"value": "quick", "name": "Quick"}, {"value": "clever", "name": "Clever"}]}]
        while True:
            m = hear(); p = m.get("params", {}); s = p.get("sessionId")
            if m["method"] == "session/new":
                number += 1; s = "s%d" % number; models[s] = "quick"
                if number > 1: time.sleep(0.2)
                answer(m, {"sessionId": s, "configOptions": options(s)})
            elif m["method"] == "session/close": del models[s]; answer(m, {})
            elif s not in models: send({"id": m["id"], "error": {"code": -32602, "message": "There is no such session."}})
            elif m["method"] == "session/set_config_option": models[s] = p["value"]; answer(m, {"configOptions": options(s)})
            elif m["method"] == "session/prompt":
                words = p["prompt"][-1]["text"]
                if words == "read": send({"method": "session/update", "params": {"sessionId": s, "update": {"sessionUpdate": "usage_update", "used": 5000, "size": 200000}}})
                if words == "wait": time.sleep(0.4)
                send({"method": "session/update", "params": {"sessionId": s, "update": {"sessionUpdate": "usage_update", "used": 20000, "size": 200000}}})
                send({"method": "session/update", "params": {"sessionId": "other", "update": {"sessionUpdate": "agent_message_chunk", "content": {"type": "text", "text": "No. "}}}})
                send({"method": "session/update", "params": {"sessionId": s, "update": {"sessionUpdate": "agent_message_chunk", "content": {"type": "text", "text": "%s in %s with %s" % (words, s, models[s])}}}})
                answer(m, {"stopReason": "end_turn"})
            elif "id" in m: answer(m, {})
        """
    }

    private static func wait(until isTrue: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(10)
        while !isTrue() {
            try #require(.now < end)
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private static let soon = Partner.Patience(sentences: 3, sentencesIfItStays: 5, tokens: 1000, pause: .milliseconds(50))

    @Test func aLongSessionMakesWayForAnother() async throws {
        let agent = try ScriptedAgent(Self.sessions()), events = Events(), partner = try agent.partner(wishes: [.model: "clever"]) { events.add($0) }
        await partner.setPatience(Self.soon)
        for word in ["dreamy", "a bass", "more"] { #expect(try await partner.ask(Sentence(word), song: "").text == "\(word) in s1 with clever") }
        let offers = events.all.count { if case .offers = $0 { true } else { false } }
        // The next one gets ready, but nobody has to wait for it.
        try await Self.wait { agent.heard.count { $0["method"]?.text == "session/new" } == 2 }
        #expect(try await partner.ask("drums", song: "").text == "drums in s1 with clever")
        try await Self.wait { agent.heard.last?["method"]?.text == "session/close" }
        #expect(agent.heard.last?["params"]?["sessionId"] == "s1")
        #expect(try await partner.ask("less", song: "120 BPM").text == "less in s2 with clever")
        #expect(events.all.count { if case .offers = $0 { true } else { false } } == offers, "The person has nothing new to choose from")
        let prompts = agent.heard.filter { $0["method"]?.text == "session/prompt" }.map { $0["params"]?["prompt"]?.list?.compactMap { $0["text"]?.text } ?? [] }
        #expect(prompts[3] == ["<song>\n\n</song>", "drums"])
        #expect(prompts[4].first == """
            <earlier>
            They said “dreamy”. You did it and answered “dreamy in s1 with clever”.
            They said “a bass”. You did it and answered “a bass in s1 with clever”.
            They said “more”. You did it and answered “more in s1 with clever”.
            They said “drums”. You did it and answered “drums in s1 with clever”.
            </earlier>
            """)
        #expect(prompts[4].dropFirst() == ["<song>\n120 BPM\n</song>", "less"])
        #expect(try await partner.ask("done", song: "").text == "done in s2 with clever")
        #expect(agent.heard.last?["params"]?["prompt"]?.list?.count == 2, "It has been told already")
        await partner.stop()
    }

    @Test func whatWasChosenGoesAlong() async throws {
        let agent = try ScriptedAgent(Self.sessions()), partner = try agent.partner()
        await partner.setPatience(Self.soon)
        for _ in 0..<2 { _ = try await partner.ask("more", song: "") }
        #expect(try await partner.ask("wait", song: "").text == "wait in s1 with quick")
        try await Self.wait { agent.heard.count { $0["method"]?.text == "session/new" } == 2 }
        try await partner.choose("clever", for: .model)                      // while the next session is on its way
        try await Self.wait { agent.heard.contains { $0["method"]?.text == "session/close" } }
        #expect(await partner.choices.first?.chosen == "clever")
        #expect(try await partner.ask("more", song: "").text == "more in s2 with clever")
        await partner.stop()
    }

    /// A recording is heard once in each conversation, and another time if somebody gives it again.
    @Test func aRecordingComesAlongToTheNextSession() async throws {
        let agent = try ScriptedAgent(Self.sessions()), partner = try agent.partner()
        await partner.setPatience(Self.soon)
        func ask(_ words: String, isNew: Bool = false) async throws -> [String] {
            let given = GivenRecording(words: isNew ? "new" : "old", sound: Recording(samples: [1, 2], rate: 24_000), isNew: isNew)
            _ = try await partner.ask(Sentence(words), song: "", with: given)
            return agent.heard.last { $0["method"]?.text == "session/prompt" }?["params"]?["prompt"]?.list?.map { $0["text"]?.text ?? $0["mimeType"]?.text ?? "" } ?? []
        }
        #expect(try await ask("guitars", isNew: true) == ["<song>\n\n</song>", "new", "audio/wav", "guitars"])
        #expect(try await ask("slower") == ["<song>\n\n</song>", "slower"])
        #expect(try await ask("again", isNew: true) == ["<song>\n\n</song>", "new", "audio/wav", "again"])
        try await Self.wait { agent.heard.last?["method"]?.text == "session/close" }
        #expect(try await ask("the tune is wrong").suffix(3) == ["old", "audio/wav", "the tune is wrong"])
        #expect(try await ask("better") == ["<song>\n\n</song>", "better"])
        await partner.stop()
    }

    /// The old session stays behind where it can't be closed, so there should be few of them.
    @Test func aSessionThatStaysIsGoodForLonger() async throws {
        let agent = try ScriptedAgent(Self.sessions(canClose: false)), partner = try agent.partner()
        await partner.setPatience(Self.soon)
        for _ in 0..<4 { _ = try await partner.ask("more", song: "") }
        try await Task.sleep(for: .milliseconds(300))
        #expect(agent.heard.count { $0["method"]?.text == "session/new" } == 1)
        _ = try await partner.ask("more", song: "")
        try await Task.sleep(for: .milliseconds(500))
        #expect(try await partner.ask("more", song: "").text.hasPrefix("more in s2") && agent.heard.allSatisfy { $0["method"]?.text != "session/close" })
        await partner.stop()
    }

    @Test func anotherSongAndALotToReadAreReasonsToo() async throws {
        let agent = try ScriptedAgent(Self.sessions()), partner = try agent.partner(), song = Mutex(1)
        let number: @Sendable () async -> Int = { song.withLock(\.self) }
        await partner.setPatience(Self.soon)
        _ = try await partner.ask("more", song: "", number: number)
        try await Task.sleep(for: .milliseconds(200))
        song.withLock { $0 = 2 }
        #expect(try await partner.ask("techno", song: "", number: number).text.hasPrefix("techno in s1"))
        try await Self.wait { agent.heard.last?["method"]?.text == "session/close" }
        #expect(try await partner.ask("read", song: "", number: number).text.hasPrefix("read in s2"))
        let earlier = agent.heard.last { $0["method"]?.text == "session/prompt" }?["params"]?["prompt"]?.list?.first?["text"]?.text
        #expect(earlier?.contains("techno") == true && earlier?.contains("more") == false)
        // That one grew by 15,000 tokens.
        try await Self.wait { agent.heard.last?["params"]?["sessionId"] == "s2" && agent.heard.last?["method"]?.text == "session/close" }
        await partner.stop()
    }
}
