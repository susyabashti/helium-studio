import Foundation
import Testing
@testable import HeliumAgent

@Suite struct AntigravityTests {
    private func servers(_ data: Data) throws -> [String: [String: Any]] {
        try #require((try JSONSerialization.jsonObject(with: data) as? [String: Any])?["mcpServers"] as? [String: [String: Any]])
    }

    @Test(arguments: ["", " \n", "{}", #"{"mcpServers": {}}"#, #"{"mcpServers": {"helium": {"command": "/old", "args": ["x"]}}}"#])
    func heliumIsAdded(to old: String) throws {
        let servers = try servers(AntigravitySettings.adding("/Apps/Helium Studio.app/helium-mcp", to: Data(old.utf8)))
        #expect(servers.keys.sorted() == ["helium"] && servers["helium"]?["command"] as? String == "/Apps/Helium Studio.app/helium-mcp")
        #expect(servers["helium"]?.count == 1)
    }

    @Test func whatIsThereStays() throws {
        let old = #"{"theme": "dark", "mcpServers": {"other": {"serverUrl": "https://example.com/mcp", "disabled": true}}}"#
        let new = try AntigravitySettings.adding("/helium-mcp", to: Data(old.utf8)), servers = try servers(new)
        #expect(servers["other"]?["serverUrl"] as? String == "https://example.com/mcp" && servers["other"]?["disabled"] as? Bool == true)
        #expect(try (JSONSerialization.jsonObject(with: new) as? [String: Any])?["theme"] as? String == "dark")
        #expect(servers["helium"] != nil)
    }

    @Test(arguments: ["{ // mine\n}", "[]", #"{"mcpServers": []}"#]) func whatCannotBeReadIsLeftAlone(_ old: String) throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "helium-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data(old.utf8).write(to: file)
        #expect(throws: AntigravitySettings.Unreadable.self) { try AntigravitySettings.add(helper: "/helium-mcp", to: file) }
        #expect(try Data(contentsOf: file) == Data(old.utf8))
    }

    @Test func aLinkStaysALink() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "helium-\(UUID().uuidString)"), real = folder.appending(path: "real.json"), link = folder.appending(path: "config/link.json")
        defer { try? FileManager.default.removeItem(at: folder) }
        try AntigravitySettings.add(helper: "/one", to: real)                 // makes the folder, too
        try FileManager.default.createDirectory(at: folder.appending(path: "config"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        try AntigravitySettings.add(helper: "/two", to: link)
        #expect(try servers(Data(contentsOf: real))["helium"]?["command"] as? String == "/two")
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) != nil)
    }
}
