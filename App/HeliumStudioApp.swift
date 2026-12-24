import HeliumSong
import SwiftUI

@main
struct HeliumStudioApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    private var studio: Studio { delegate.studio }

    var body: some Scene {
        Window("Helium Studio", id: "stage") {
            ContentView(studio: studio)
                .frame(minWidth: 560, minHeight: 360)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 800)
        .commands { StudioCommands(studio: studio) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let studio = Studio()

    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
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

    var body: some Commands {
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
                Toggle(lane.name, isOn: Binding { studio.isHeard(lane) } set: { studio.setHeard($0, lane) })
                    .keyboardShortcut(KeyEquivalent(Character("\(lane.rawValue + 1)")))
            }
            Divider()
            Button("Hear All Tracks") { Lane.allCases.forEach { studio.setHeard(true, $0) } }
                .keyboardShortcut("0")
        }
    }
}
