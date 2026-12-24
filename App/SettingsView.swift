import SwiftUI

/// All there is to set: what the stage looks like, and who listens.
struct SettingsView: View {
    let studio: Studio
    let conversation: Conversation

    var body: some View {
        VStack(spacing: 30) {
            LookSettings(studio: studio)
            DictationSettings(conversation: conversation)
        }
        .padding(EdgeInsets(top: 20, leading: 28, bottom: 26, trailing: 28))
        .fixedSize()
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .containerBackground(.thickMaterial, for: .window)
        .preferredColorScheme(.dark)
    }
}

/// Who makes sense of a voice: this Mac, or the agent, if it can listen to one.
private struct DictationSettings: View {
    let conversation: Conversation

    private var agent: String? { conversation.musician?.name }
    private var isChoice: Bool { agent != nil && conversation.canAgentHear != false }
    private var dictation: Conversation.Dictation { isChoice ? conversation.dictation : .mac }

    var body: some View {
        VStack(spacing: 10) {
            Picker("Dictation", selection: Binding { dictation } set: { conversation.dictation = $0 }) {
                Text("This Mac").tag(Conversation.Dictation.mac)
                Text(agent ?? "Your agent").tag(Conversation.Dictation.agent)
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .disabled(!isChoice)
            Text(about)
                .foregroundStyle(.secondary)
                .contentTransition(.opacity)
                .animation(.smooth(duration: 0.25), value: about)
        }
    }

    private var about: String {
        guard let agent else { return "Your voice stays on this Mac." }
        if conversation.canAgentHear == false { return "\(agent) can’t listen to a voice yet. It gets the words from this Mac." }
        return dictation == .mac ? "Your voice stays on this Mac. \(agent) gets the words." : "Your voice goes to \(agent), which listens to it itself."
    }
}

extension NSWindow {
    /// This is what SwiftUI calls the window with the settings.
    var isSettings: Bool { identifier?.rawValue == "com_apple_SwiftUI_Settings_window" }

    /// The window that Helium is about. All others are panels, or the settings.
    var isStudio: Bool { canBecomeMain && !isSettings }
}
