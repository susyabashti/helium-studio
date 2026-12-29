import HeliumSong
import HeliumStage
import SwiftUI

@main
struct HeliumStudioApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Helium Studio", id: "stage") {
            ContentView(studio: delegate.studio, conversation: delegate.conversation, editor: delegate.editor, songs: delegate.songs, lab: delegate.lab, plugIns: delegate.plugIns)
                .frame(minWidth: 560, minHeight: 360)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 1280, height: 800)
        .commands { StudioCommands(studio: delegate.studio, songs: delegate.songs, lab: delegate.lab, conversation: delegate.conversation) }

        Settings { SettingsView(studio: delegate.studio, conversation: delegate.conversation) }
            .defaultPosition(UnitPoint(x: 0.5, y: 0.94))                       // low, so that the stage can be seen above it
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let studio: Studio
    let conversation: Conversation
    let editor: NoteEditor
    let songs: SongEditor
    let lab: Lab
    let plugIns: PlugInWindows
    private let keys: Keys
    private var observers: [any NSObjectProtocol] = []

    override init() {
        studio = Studio()
        conversation = Conversation(with: studio)
        editor = NoteEditor(in: studio)
        songs = SongEditor(in: studio)
        lab = Lab(in: studio)
        plugIns = PlugInWindows(for: studio)
        keys = Keys(studio: studio, conversation: conversation, editor: editor, songs: songs, lab: lab)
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

    /// The agent, the music and what is still being written each get a moment to come to an end.
    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        plugIns.keepAll()
        Task {
            async let goodbye: Void = conversation.close()
            await studio.fallSilent()
            await studio.finishSaving()
            await goodbye
            app.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

struct StudioCommands: Commands {
    @Bindable var studio: Studio
    let songs: SongEditor
    let lab: Lab
    let conversation: Conversation

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            SongMenu(studio: studio, hasShortcuts: true)
        }
        CommandGroup(replacing: .undoRedo) {
            // On the Sounds screen, it is the sound that goes back.
            let isSounds = studio.view == .sounds
            Button((isSounds ? nil : studio.undoable).map { "Undo \($0.quoted)" } ?? "Undo") { undo(UndoManager.undo) { isSounds ? lab.undo() : studio.undo() } }
                .keyboardShortcut("z")
            Button((isSounds ? nil : studio.redoable).map { "Redo \($0.quoted)" } ?? "Redo") { undo(UndoManager.redo) { isSounds ? lab.redo() : studio.redo() } }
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
            Button("Start Over") { studio.startOver() }
                .keyboardShortcut("r")
            if studio.isTelling {
                Button("Skip to the Full Song") { studio.skipToFullSong() }
                    .keyboardShortcut(.rightArrow)
            } else {
                Button("Next Section") { move(#selector(NSResponder.moveToRightEndOfLine(_:))) { studio.go(to: studio.turn + 1) } }
                    .keyboardShortcut(.rightArrow)
                    .disabled(studio.turn + 1 >= studio.form.order.count)
            }
            Button("Previous Section") { move(#selector(NSResponder.moveToLeftEndOfLine(_:))) { studio.go(to: studio.turn - 1) } }
                .keyboardShortcut(.leftArrow)
                .disabled(studio.turn == 0)
            Toggle("Loop Section", isOn: Binding { studio.isLooping } set: { studio.view == .song ? songs.setLooping($0) : studio.setLooping($0) })
                .keyboardShortcut("l", modifiers: [])
                .disabled(studio.form.isLoop)
            Divider()
            Menu("Add Section") {
                ForEach(SongForm.names, id: \.self) { name in Button(studio.form.freeName(like: name)) { studio.addSection(name) } }
            }
            if !studio.form.isLoop {
                ForEach(Array(studio.form.order.enumerated()), id: \.offset) { turn, place in
                    let name = studio.form.section(in: turn).name
                    Toggle(place.times == 1 ? name : "\(name) ×\(place.times)", isOn: Binding { studio.turn == turn } set: { _ in studio.go(to: turn) })
                }
            }
            Divider()
            Toggle("Sound", isOn: $studio.isSoundOn)
                .keyboardShortcut("s", modifiers: [.command, .shift])
        }
        CommandMenu("Tracks") {
            let lanes = Lane.allCases.filter { studio.song.tracks[$0] != nil }
            ForEach(Array(lanes.enumerated()), id: \.element) { index, lane in
                Toggle(studio.song.tracks[lane]?.name ?? "", isOn: Binding { studio.isHeard(lane) } set: { studio.setHeard($0, lane) })
                    .keyboardShortcut(index < 9 ? KeyboardShortcut(KeyEquivalent(Character("\(index + 1)"))) : nil)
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
            Button("Type Instead") { conversation.type(true) }
                .keyboardShortcut("t", modifiers: [.command, .shift])
                .disabled(conversation.singalong.isOn)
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

    private func move(_ way: Selector, _ song: () -> Void) {
        if let text = NSApp.keyWindow?.firstResponder as? NSText { text.doCommand(by: way) } else { song() }
    }
}
