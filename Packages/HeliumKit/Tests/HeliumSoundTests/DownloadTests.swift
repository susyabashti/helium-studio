#if canImport(AVFAudio)
import Foundation
@testable import HeliumSong
@testable import HeliumSound
import Testing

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
