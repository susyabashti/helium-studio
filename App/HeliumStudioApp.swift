import HeliumSong
import HeliumStage
import SwiftUI

@main
struct HeliumStudioApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Helium Studio", id: "stage") {
            ContentView(studio: delegate.studio, conversation: delegate.conversation, editor: delegate.editor)
                .frame(minWidth: 560, minHeight: 360)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 1280, height: 800)
        .commands { StudioCommands(studio: delegate.studio, conversation: delegate.conversation) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let studio: Studio
    let conversation: Conversation
    let editor: NoteEditor
    private let keys: Keys

    override init() {
        studio = Studio()
        conversation = Conversation(with: studio)
        editor = NoteEditor(in: studio)
        keys = Keys(studio: studio, conversation: conversation, editor: editor)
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
            SongMenu(studio: studio, hasShortcuts: true)
        }
        CommandGroup(replacing: .undoRedo) {
            Button(studio.undoable.map { "Undo “\($0)”" } ?? "Undo") { undo(UndoManager.undo) { studio.undo() } }
                .keyboardShortcut("z")
            Button(studio.redoable.map { "Redo “\($0)”" } ?? "Redo") { undo(UndoManager.redo) { studio.redo() } }
                .keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandGroup(before: .toolbar) {
            Toggle("Stage", isOn: Binding { studio.view == .ring } set: { _ in studio.view = .ring })
                .keyboardShortcut("1", modifiers: [])
            Toggle("Studio", isOn: Binding { studio.view == .timeline } set: { _ in studio.view = .timeline })
                .keyboardShortcut("2", modifiers: [])
            Divider()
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
                let name = studio.song.tracks[lane]?.name
                Toggle(name ?? "Empty", isOn: Binding { studio.isHeard(lane) } set: { studio.setHeard($0, lane) })
                    .keyboardShortcut(KeyEquivalent(Character("\(lane.rawValue + 1)")))
                    .disabled(name == nil)
            }
            Divider()
            Button("Hear All Tracks") { studio.hearAll() }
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

    /// While somebody types, these are about the text.
    private func undo(_ step: (UndoManager) -> () -> Void, _ song: () -> Void) {
        if let text = NSApp.keyWindow?.firstResponder as? NSText { text.undoManager.map(step)?() } else { song() }
    }
}
