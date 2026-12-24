import AppKit
import HeliumSong
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let heliumSong = UTType(exportedAs: "io.github.susyabashti.helium-song")
}

/// Songs save themselves. This is for finding them, naming them and taking them elsewhere.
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

    private func saveCopy() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.heliumSong]
        panel.nameFieldStringValue = studio.session.title
        if panel.runModal() == .OK, let file = panel.url { studio.saveCopy(to: file) }
    }
}
