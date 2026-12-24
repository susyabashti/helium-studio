import HeliumSong
import SwiftUI

@main
struct HeliumStudioApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var isConnecting = false

    private var studio: Studio { delegate.studio }

    var body: some Scene {
        Window("Helium Studio", id: "stage") {
            ContentView(studio: studio, isConnecting: $isConnecting)
                .frame(minWidth: 560, minHeight: 360)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 800)
        .commands { StudioCommands(studio: studio, isConnecting: $isConnecting) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let studio = Studio()

    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        studio.stopListening()
        guard studio.isPlaying else { return .terminateNow }
        Task {
            await studio.fallSilent()
            app.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

struct StudioCommands: Commands {
    @Bindable var studio: Studio
    @Binding var isConnecting: Bool

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Song") { studio.newSong() }
                .keyboardShortcut("n")
            Menu("Open Song") {
                ForEach(studio.songs, id: \.self) { file in
                    Toggle(file.deletingPathExtension().lastPathComponent, isOn: Binding { studio.file == file } set: { _ in studio.openSong(file) })
                }
                if !studio.songs.isEmpty { Divider() }
                Toggle("Disco Demo", isOn: Binding { studio.file == nil } set: { _ in studio.openDemo() })
            }
        }
        CommandMenu("Song") {
            Button(studio.isPlaying ? "Pause" : "Play") { studio.togglePlaying() }
                .keyboardShortcut(.space, modifiers: [])
            Button("Skip to the Full Song") { studio.skipToFullSong() }
                .keyboardShortcut(.rightArrow)
                .disabled(studio.isComplete)
            Button("Start Over") { studio.startOver() }
                .keyboardShortcut("r")
            Divider()
            Toggle("Sound", isOn: $studio.isSoundOn)
                .keyboardShortcut("s", modifiers: [.command, .shift])
        }
        CommandMenu("Tracks") {
            ForEach(Lane.allCases, id: \.self) { lane in
                let name = studio.session.song.tracks[lane]?.name
                Toggle(name ?? "Empty", isOn: Binding { studio.isHeard(lane) } set: { studio.setHeard($0, lane) })
                    .keyboardShortcut(KeyEquivalent(Character("\(lane.rawValue + 1)")))
                    .disabled(name == nil)
            }
            Divider()
            Button("Hear All Tracks") { Lane.allCases.forEach { studio.setHeard(true, $0) } }
                .keyboardShortcut("0")
        }
        CommandMenu("Agent") {
            Button("Connect an Agent…") { isConnecting = true }
                .keyboardShortcut("k")
        }
    }
}
