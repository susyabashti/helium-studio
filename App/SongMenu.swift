import AppKit
import HeliumSong
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let heliumSong = UTType(exportedAs: "io.github.susyabashti.helium-song")
}

/// Songs save themselves. This is for finding them, naming them, and for bringing sound in and taking it elsewhere.
struct SongMenu: View {
    let studio: Studio
    /// Only the menu bar has keyboard shortcuts.
    var hasShortcuts = false

    var body: some View {
        Button("New Song") { studio.newSong() }
            .keyboardShortcut(shortcut("n"))
        Button("Open…", action: open)
            .keyboardShortcut(shortcut("o"))
        Menu("Open Song") {
            ForEach(studio.songs, id: \.self) { file in
                Toggle(file.deletingPathExtension().lastPathComponent, isOn: Binding { studio.file == file } set: { _ in studio.openSong(file) })
            }
            if !studio.songs.isEmpty { Divider() }
            Toggle("Disco Demo", isOn: Binding { studio.file == nil } set: { _ in studio.openDemo() })
        }
        Divider()
        Button("Add Audio File…", action: addAudio)
            .keyboardShortcut(shortcut("i"))
        Button("Export Audio…", action: export)
            .keyboardShortcut(shortcut("e"))
            .disabled(studio.song.tracks.isEmpty)
        Divider()
        Button("Rename…") { studio.isRenaming = true }
        Button("Save a Copy…", action: saveCopy)
            .keyboardShortcut(shortcut("s"))
        Button("Show in Finder") { if let file = studio.file { NSWorkspace.shared.activateFileViewerSelecting([file]) } }
            .disabled(studio.file == nil)
    }

    private func shortcut(_ key: KeyEquivalent) -> KeyboardShortcut? { hasShortcuts ? KeyboardShortcut(key) : nil }

    private func open() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.heliumSong]
        panel.directoryURL = studio.folder
        if panel.runModal() == .OK, let file = panel.url { studio.openSong(file) }
    }

    private func addAudio() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio] + [UTType(filenameExtension: "webm")].compactMap { $0 }
        panel.allowsMultipleSelection = true
        panel.message = "Each file becomes a track of the song."
        if panel.runModal() == .OK { studio.addAudio(panel.urls) }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.wav, .mpeg4Audio]
        panel.showsContentTypes = true
        panel.nameFieldStringValue = studio.session.title
        panel.directoryURL = .musicDirectory
        panel.message = studio.form.isLoop ? "This song is one loop. It is exported so that it can go round without a gap." : "All of the song, as you hear it now."
        if panel.runModal() == .OK, let file = panel.url { studio.export(to: file) }
    }

    private func saveCopy() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.heliumSong]
        panel.nameFieldStringValue = studio.session.title
        if !studio.session.tidy.audio.isEmpty { panel.message = "The copy has its sound files with it, so it can be a lot larger." }
        if panel.runModal() == .OK, let file = panel.url { studio.saveCopy(to: file) }
    }
}
