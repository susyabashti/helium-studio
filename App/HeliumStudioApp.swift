import HeliumSong
import SwiftUI

@main
struct HeliumStudioApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Helium Studio", id: "stage") {
            ContentView(studio: delegate.studio, conversation: delegate.conversation)
                .frame(minWidth: 560, minHeight: 360)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 800)
        .commands { StudioCommands(studio: delegate.studio, conversation: delegate.conversation) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let studio: Studio
    let conversation: Conversation
    private let spaceKey: SpaceKey

    override init() {
        studio = Studio()
        conversation = Conversation(with: studio)
        spaceKey = SpaceKey(studio: studio, conversation: conversation)
        super.init()
    }

    /// The agent and the music each get a moment to come to an end.
    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        Task {
            async let goodbye: Void = conversation.close()
            await studio.fallSilent()
            await goodbye
            app.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

struct StudioCommands: Commands {
    @Bindable var studio: Studio
    let conversation: Conversation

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
            Button(conversation.isListening ? "Stop Listening" : "Talk") {
                conversation.isListening ? conversation.stopTalking() : conversation.talk(untilQuiet: true)
            }
            .keyboardShortcut("t")
            Button(conversation.humming.isOn ? "Stop Humming" : "Hum a Melody") {
                conversation.humming.isOn ? conversation.humming.finish() : conversation.hum()
            }
            .keyboardShortcut("h", modifiers: [.command, .shift])
            Button("Type Instead") { conversation.isTyping = true }
                .keyboardShortcut("t", modifiers: [.command, .shift])
            Button("Never Mind") { conversation.stopWorking() }
                .keyboardShortcut(".")
                .disabled(!conversation.isWorking)
            Divider()
            Button("Choose an Agent…") { conversation.isChoosing = true }
                .keyboardShortcut("k")
        }
    }
}
