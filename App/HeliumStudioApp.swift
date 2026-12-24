import HeliumSong
import HeliumStage
import SwiftUI

@main
struct HeliumStudioApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Helium Studio", id: "stage") {
            ContentView(studio: delegate.studio, conversation: delegate.conversation, editor: delegate.editor, plugIns: delegate.plugIns)
                .frame(minWidth: 560, minHeight: 360)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 1280, height: 800)
        .commands { StudioCommands(studio: delegate.studio, conversation: delegate.conversation) }

        Settings { LookSettings(studio: delegate.studio) }
            .defaultPosition(UnitPoint(x: 0.5, y: 0.94))                       // low, so that the stage can be seen above it
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let studio: Studio
    let conversation: Conversation
    let editor: NoteEditor
    let plugIns: PlugInWindows
    private let keys: Keys
    private var observers: [any NSObjectProtocol] = []

    override init() {
        studio = Studio()
        conversation = Conversation(with: studio)
        editor = NoteEditor(in: studio)
        plugIns = PlugInWindows(for: studio)
        keys = Keys(studio: studio, conversation: conversation, editor: editor)
        super.init()
        let (studio, conversation) = (studio, conversation)
        studio.projector.content = { AnyView(WallView(studio: studio, conversation: conversation, projector: studio.projector)) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if UserDefaults.standard.bool(forKey: "projectOnLaunch") { _ = studio.project(true) }
        observers = [
            // A panel that is open is no reason not to quit.
            NotificationCenter.default.addObserver(forName: NSWindow.willBeginSheetNotification, object: nil, queue: .main) { _ in
                // It is a sheet only once it has begun.
                Task { @MainActor in for window in NSApp.windows where window.isSheet { window.preventsApplicationTerminationWhenModal = false } }
            },
            // Neither are the settings. They close with the studio, and Helium quits when no window is left.
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
                let closing = note.object as? NSWindow
                MainActor.assumeIsolated {
                    guard closing?.isStudio == true else { return }
                    for window in NSApp.windows where window.isSettings { window.close() }
                }
            },
        ]
    }

    /// The agent and the music each get a moment to come to an end.
    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        plugIns.keepAll()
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
            ForEach(Array(Studio.View.allCases.enumerated()), id: \.element) { index, view in
                Toggle(view.title, isOn: Binding { studio.view == view } set: { _ in studio.view = view })
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [])
            }
            Divider()
            Menu("Look") {
                ForEach(Look.allCases) { look in
                    Toggle(look.name, isOn: Binding { studio.look == look } set: { _ in studio.show(look) })
                }
                Divider()
                Button("Next Look") { studio.show(studio.look.next()) }
                    .keyboardShortcut("l")
                Button("Previous Look") { studio.show(studio.look.next(-1)) }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
            }
            Button(studio.projector.isOn ? "Stop Projecting" : studio.projector.screen?.isStudio == false ? "Project" : "Fill This Display", action: studio.projector.toggle)
                .keyboardShortcut("p", modifiers: [.command, .shift])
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
            Button(conversation.singalong.kind == .hum ? "Stop Humming" : "Hum a Melody") { conversation.toggle(.hum) }
                .keyboardShortcut("h", modifiers: [.command, .shift])
                .disabled(conversation.singalong.kind == .sing)
            Button(conversation.singalong.kind == .sing ? "Stop Recording" : "Record Vocals") { conversation.toggle(.sing) }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(conversation.singalong.kind == .hum)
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
