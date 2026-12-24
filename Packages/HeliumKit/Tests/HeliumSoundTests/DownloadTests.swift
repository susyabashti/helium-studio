#if canImport(AVFAudio)
import Foundation
@testable import HeliumSong
@testable import HeliumSound
import Testing

/// What becomes of the answers that servers give. Nothing is fetched here: a server of our own stands in for the web.
struct AnswerTests {
    @Test(arguments: [("https://sounds.example.com/voice.wav", "voice"), ("https://sounds.example.com/download?id=7", "Big Voice"), ("https://sounds.example.com/moved", "voice"), ("https://sounds.example.com/loud/voice.wav", "voice")])
    func aFileComesWithItsName(_ link: String, _ name: String) async throws {
        let answer = try await Download.fetch(#require(URL(string: link)), with: StandIn.settings)
        defer { try? FileManager.default.removeItem(at: answer.file) }
        #expect(try answer.name == name && Data(contentsOf: answer.file) == StandIn.sound, "\(answer.name)")
    }

    @Test(arguments: [
        ("page", "It has links to these: https://sounds.example.com/voice.mp3"), ("empty", "Look for the link to the file itself."), ("picture", "is not a sound file that Helium can read"),
        ("nothing", "answered 404"), ("inside", "leads to a place that Helium doesn’t fetch files from"), ("huge", "is larger than 250 MB"),
    ])
    func anythingElseIsRefused(_ file: String, _ problem: String) async throws {
        do {
            let answer = try await Download.fetch(#require(URL(string: "https://sounds.example.com/\(file)")), with: StandIn.settings)
            try? FileManager.default.removeItem(at: answer.file)
            Issue.record("\(file) was taken for a sound file.")
        } catch { #expect(error.localizedDescription.contains(problem), "\(error.localizedDescription)") }
    }
}

private final class StandIn: URLProtocol {
    static let sound = Data("RIFF....WAVEfmt ".utf8) + Data(repeating: 7, count: 100_000)

    static var settings: URLSessionConfiguration {
        let settings = URLSessionConfiguration.ephemeral
        settings.protocolClasses = [StandIn.self]
        return settings
    }

    private static func answer(to path: String) -> (status: Int, headers: [String: String], body: Data) {
        switch path {
        case "/voice.wav": (200, ["Content-Type": "audio/wav"], sound)
        case "/download": (200, ["Content-Type": "application/octet-stream", "Content-Disposition": "attachment; filename=\"Big Voice.wav\""], sound)
        case "/loud/voice.wav": (200, ["Content-Type": "audio/wav", "Content-Disposition": "attachment; filename=\"loud/voice.wav\""], sound)
        case "/moved": (302, ["Location": "https://sounds.example.com/voice.wav"], Data())
        case "/inside": (302, ["Location": "https://192.168.1.1/voice.wav"], Data())
        case "/huge": (200, ["Content-Type": "audio/wav", "Content-Length": "300000000"], sound)
        case "/page": (200, ["Content-Type": "text/html"], Data("<html><a href=\"/voice.mp3\">Listen</a></html>".utf8))
        case "/empty": (200, ["Content-Type": "text/html"], Data("<html>Nothing to hear</html>".utf8))
        case "/picture": (200, ["Content-Type": "image/png"], Data([0x89, 0x50, 0x4E, 0x47]))
        default: (404, [:], Data())
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let client, let link = request.url else { return }
        let (status, headers, body) = Self.answer(to: link.path()), response = HTTPURLResponse(url: link, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        if let next = headers["Location"].flatMap(URL.init(string:)) { client.urlProtocol(self, wasRedirectedTo: URLRequest(url: next), redirectResponse: response) }
        // Whoever doesn't follow gets this answer.
        client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client.urlProtocol(self, didLoad: body)
        client.urlProtocolDidFinishLoading(self)
    }
}

/// These fetch real files from the web, so they only run where somebody asks for them, with HELIUM_WEB=1 in the environment. For
/// xcodebuild that is TEST_RUNNER_HELIUM_WEB=1.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["HELIUM_WEB"] != nil), .timeLimit(.minutes(2)))
struct DownloadTests {
    /// Somebody reads aloud, in a recording that belongs to everybody. The first link leads on to another server.
    @Test(arguments: ["https://github.com/librosa/data/raw/main/audio/5703-47212-0000.ogg", "https://librosa.org/data/audio/5703-47212-0000.ogg"])
    func aFileComesWithItsName(_ link: String) async throws {
        let (file, name) = try await Download.fetch(URL(string: link)!)
        defer { try? FileManager.default.removeItem(at: file) }
        let data = try Data(contentsOf: file)
        #expect(name == "5703-47212-0000" && data.count > 50_000 && Audio.kind(of: data.prefix(512)) == "ogg", "\(name), \(data.count) bytes")
    }

    @Test(arguments: [
        ("https://github.com/librosa/data", "is a web page"), ("https://archive.org/details/VocalInterlude", "https://archive.org/download/VocalInterlude/acapulcointerlude.mp3"), ("https://raw.githubusercontent.com/librosa/data/main/audio/nothing.ogg", "answered 404"),
        ("https://raw.githubusercontent.com/librosa/data/main/README.md", "is not a sound file"), ("http://librosa.org/data/audio/5703-47212-0000.ogg", "only fetches files from https"),
    ])
    func whatIsNoSoundFileIsRefused(_ link: String, _ problem: String) async {
        do {
            _ = try await Download.fetch(URL(string: link)!)
            Issue.record("\(link) was taken for a sound file.")
        } catch { #expect(error.localizedDescription.contains(problem), "\(error.localizedDescription)") }
    }
}
#endif
