import AppKit
import HeliumSong
import HeliumStage

/// The keys that need no ⌘: tap Space to play or pause, hold it to talk, and what the open track does with the others.
final class Keys {
    private let studio: Studio
    private let conversation: Conversation
    private let editor: NoteEditor
    private let songs: SongEditor
    private let lab: Lab
    private var monitor: Any?
    private var observer: (any NSObjectProtocol)?
    /// Space is down. After a moment that means talking.
    private var press: (start: ContinuousClock.Instant, talk: Task<Void, Never>)?

    /// A tap is over sooner than this.
    private static let hold = Duration.milliseconds(150)
    /// Somebody who holds it no longer than this and says nothing only tapped slowly.
    private static let slowTap = Duration.milliseconds(350)

    init(studio: Studio, conversation: Conversation, editor: NoteEditor, songs: SongEditor, lab: Lab) {
        self.studio = studio
        self.conversation = conversation
        self.editor = editor
        self.songs = songs
        self.lab = lab
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self else { return event }
            if self.handles(event) { return nil }
            if event.type == .keyDown, event.modifierFlags.contains(.command) || self.isOnStage(event) { Self.refreshMenus() }
            return event
        }
        // Another app gets the key when it is let go there.
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.release() }
        }
    }

    /// SwiftUI only brings a menu up to date when it opens. Without this, a key would meet the menus as they were then: what was
    /// off would stay off, and the tracks would be those of another song.
    private static func refreshMenus() {
        for menu in NSApp.mainMenu?.items.compactMap(\.submenu) ?? [] { menu.delegate?.menuNeedsUpdate?(menu) }
    }

    private func handles(_ event: NSEvent) -> Bool {
        switch (event.type, event.keyCode) {
        case (.keyDown, 49):
            if press != nil { return true }                                   // it repeats while it is held
            guard event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]), !event.isARepeat, isOnStage(event) else { return false }
            down()
            return true
        case (.keyUp, 49):
            guard press != nil else { return false }
            release()
            return true
        case (.keyDown, _) where event.window is PlugInPanel:
            return false                                                       // Space still plays, as in any studio
        case (.keyDown, _) where event.window?.isSettings == true:
            // The menu would take the numbers and L for the studio behind them.
            guard event.modifierFlags.isDisjoint(with: [.command, .option, .control]) else { return false }
            return event.charactersIgnoringModifiers?.first.map { $0.isLetter || $0.isNumber } ?? false
        case (.keyDown, 53) where isOnStage(event):
            if conversation.isListening {
                conversation.dropWords()
            } else if conversation.isWorking || conversation.singalong.isOn {
                conversation.stopWorking()
            } else {
                return stepOut()
            }
            return true
        case (.keyDown, _) where isOnStage(event):
            return edits(event)
        default:
            return false
        }
    }

    /// The arrows move the corner that was last taken hold of, by single points of the projector.
    private func nudges(_ event: NSEvent, isFar: Bool) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .option, .control]), let way = [123: (-1, 0), 124: (1, 0), 125: (0, 1), 126: (0, -1)][Int(event.keyCode)] else { return false }
        studio.projector.nudge(x: Double(way.0) * (isFar ? 10 : 1), y: Double(way.1) * (isFar ? 10 : 1))
        return true
    }

    /// From a drag to the notes, from the notes to the track, and from the track to the timeline. Lets go of a corner, and
    /// uncovers a display that the picture fills.
    private func stepOut() -> Bool {
        if studio.projector.held != nil {
            studio.projector.held = nil
            return true
        }
        if studio.projector.isOn, studio.projector.screen?.isStudio == true {
            studio.projector.stop()
            return true
        }
        if studio.view == .song { return songs.stepOut() }
        guard studio.view == .studio, editor.lane != nil else { return false }
        if editor.isDragging { editor.cancel() } else if !editor.selection.isEmpty { editor.select([]) } else { editor.open(nil) }
        return true
    }

    /// 1 to 5 stand for the views.
    private func view(for event: NSEvent) -> Studio.View? {
        guard event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]), let key = event.charactersIgnoringModifiers else { return nil }
        return Int(key).flatMap { Studio.View.allCases.indices.contains($0 - 1) ? Studio.View.allCases[$0 - 1] : nil }
    }

    private func edits(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift]), isFar = modifiers == .shift
        if let view = view(for: event) {
            studio.view = view
            return true
        }
        if studio.projector.held != nil, studio.view == .projector || studio.projector.showsCorners { return nudges(event, isFar: isFar) }
        if studio.view == .song { return arranges(event, modifiers) }
        if studio.view == .sounds { return modifiers.isEmpty && playsKey(event) }
        guard studio.view == .studio, let rows = editor.rows, editor.shown != nil else { return false }
        if modifiers == .command, event.charactersIgnoringModifiers == "a" {
            editor.selectAll()
            return true
        }
        guard modifiers.isEmpty || isFar, !editor.selection.isEmpty else { return false }
        switch event.keyCode {
        case 51, 117: editor.remove(editor.selection)
        case 123: editor.nudge(beats: isFar ? -Song.beatsPerBar : -NoteEditor.grid, rows: 0)
        case 124: editor.nudge(beats: isFar ? Song.beatsPerBar : NoteEditor.grid, rows: 0)
        case 125: editor.nudge(beats: 0, rows: isFar && rows.hasLengths ? -12 : -1)
        case 126: editor.nudge(beats: 0, rows: isFar && rows.hasLengths ? 12 : 1)
        default: return false
        }
        return true
    }

    /// The middle row of the keyboard plays the sound, from low to high. A key that repeats is still the same note.
    private func playsKey(_ event: NSEvent) -> Bool {
        guard let sound = lab.sound, let place = [0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39].firstIndex(of: Int(event.keyCode)) else { return false }
        guard !event.isARepeat else { return true }
        if sound.kind != .kit { lab.hear(Lab.keys[place]) } else if sound.hits.indices.contains(place) { lab.hear(sound.hits[place]) }
        return true
    }

    /// What a key does with the parts and blocks of the song.
    private func arranges(_ event: NSEvent, _ modifiers: NSEvent.ModifierFlags) -> Bool {
        guard songs.choice != nil else { return false }
        if modifiers == .command, event.charactersIgnoringModifiers == "d" {
            songs.copy()
            return true
        }
        guard modifiers.isEmpty else { return false }
        switch event.keyCode {
        case 51, 117: songs.remove()
        case 123: songs.nudge(-1)
        case 124: songs.nudge(1)
        case _ where event.charactersIgnoringModifiers == "s": songs.cut()
        default: return false
        }
        return true
    }

    /// Not while somebody types, and not behind a panel.
    private func isOnStage(_ event: NSEvent) -> Bool {
        guard let window = event.window, window.attachedSheet == nil, !window.isSheet else { return false }
        return !(window.firstResponder is NSText)
    }

    private func down() {
        press = (.now, Task {
            try? await Task.sleep(for: Self.hold)
            if !Task.isCancelled { conversation.talk() }
        })
    }

    private func release() {
        guard let press else { return }
        self.press = nil
        press.talk.cancel()
        if conversation.singalong.isOn { return conversation.singalong.finish() }
        let time = press.start.duration(to: .now)
        if time < Self.hold {
            conversation.isListening ? conversation.stopTalking() : studio.togglePlaying()
        } else if time < Self.slowTap, conversation.words.isEmpty {
            conversation.dropWords()
            studio.togglePlaying()
        } else {
            conversation.stopTalking()
        }
    }
}
