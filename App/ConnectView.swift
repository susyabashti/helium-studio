import HeliumAgent
import HeliumTalk
import SwiftUI

/// Who plays what the person asks for.
struct ConnectView: View {
    let conversation: Conversation

    @Environment(\.dismiss) private var dismiss
    /// Showing how to add Helium to an agent that runs somewhere else.
    @State private var isElsewhere = false

    private var isReady: Bool {
        if let musician = conversation.musician, case .ready = conversation.readiness[musician.id] { true } else { false }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Text(isElsewhere ? "Play Helium from another agent" : "Choose who plays with you")
                    .font(.title2.weight(.semibold))
                Text(isElsewhere ? "Add it once. Then ask for music there, in your own words." : isReady ? "\(Conversation.invitation)." : "Helium starts it for you, on your own account.")
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding([.horizontal, .top], 28)

            if !Agent.isHelperStaying {
                Text("Move Helium Studio to your Applications folder first, and open it from there. Your agent will look for it in the same place every time.")
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(36)
            } else if isElsewhere {
                Elsewhere(conversation: conversation)
            } else {
                Musicians(conversation: conversation)
            }

            HStack(spacing: 12) {
                Button(isElsewhere ? "Back" : "Use another agent…") { isElsewhere.toggle() }
                    .buttonStyle(.link)
                Spacer()
                Button { dismiss() } label: { Text("Done").frame(width: ButtonWidth.value) }
                    .keyboardShortcut(.defaultAction)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 440)
        .preferredColorScheme(.dark)
    }
}

/// One width for every button, so that they line up and stay in place when the word changes.
private enum ButtonWidth { static let value: CGFloat = 60 }

private struct RowButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { Text(title).frame(width: ButtonWidth.value) }
    }
}

// MARK: - The agents that Helium starts

private struct Musicians: View {
    let conversation: Conversation

    @Environment(\.openURL) private var openURL
    /// The ones on this Mac. Nil until it is known.
    @State private var found: [Musician]?
    @State private var hasCopied = false

    var body: some View {
        Form {
            Section { ForEach(Musician.all, content: row) }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
        .task { found = await conversation.findMusicians() }
    }

    private func row(_ musician: Musician) -> some View {
        let isChosen = conversation.musician == musician, readiness = isChosen ? conversation.readiness[musician.id] : nil
        let hasMenu = if case .ready = readiness { !conversation.choices.isEmpty } else { false }
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(musician.name)
                    if case .blocked(let error) = readiness { trouble(error, musician) }
                }
                Spacer()
                if hasMenu { ChoiceMenu(conversation: conversation) }
                ZStack(alignment: .trailing) {
                    // Every row is as high as one with a button, or the panel would shrink when somebody is chosen.
                    RowButton(title: "Choose") {}.hidden().frame(width: hasMenu ? 0 : nil)
                    switch readiness {
                    case .working: ProgressView().controlSize(.small)
                    case .ready: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Ready")
                    case .blocked: RowButton(title: "Try again") { conversation.choose(musician) }
                    case nil:
                        if let found, !found.contains(musician) {
                            RowButton(title: "Get") { openURL(musician.website) }
                                .accessibilityLabel("Get \(musician.name)")
                        } else {
                            RowButton(title: "Choose") { conversation.choose(musician) }
                                .disabled(found == nil)
                                .accessibilityLabel("Choose \(musician.name)")
                        }
                    }
                }
            }
            if isChosen, let refusal = conversation.refusal {
                Text(refusal).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, -2)
    }

    /// What keeps it from playing, and what to do about it.
    @ViewBuilder private func trouble(_ error: any Error, _ musician: Musician) -> some View {
        Group {
            if case Partner.Failure.needsSignIn = error {
                Text("Sign in once. Paste this line in Terminal:")
                HStack(spacing: 6) {
                    Text(musician.signIn).font(.callout.monospaced()).foregroundStyle(.primary).textSelection(.enabled)
                    Button(hasCopied ? "Copied" : "Copy") {
                        Clipboard.copy(musician.signIn)
                        hasCopied = true
                    }
                    .buttonStyle(.link)
                }
            } else {
                Text(error.localizedDescription)
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Tells which model plays and how long it thinks. The menu behind it has everything else the agent offers.
private struct ChoiceMenu: View {
    let conversation: Conversation

    var body: some View {
        let summary = Choice.summary(of: conversation.choices)
        Menu {
            ForEach(conversation.choices) { choice in
                Picker(choice.name, selection: Binding { choice.chosen } set: { conversation.choose($0, for: choice.kind) }) {
                    ForEach(choice.options) { Text($0.name).tag($0.id) }
                }
                .pickerStyle(.inline)
            }
        } label: {
            HStack(spacing: 4) {
                Text(summary).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)          // the plain style brings none
            }
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)                                                 // the borderless one stays white
        .foregroundStyle(.secondary)
        .accessibilityLabel("Model and thinking")
        .accessibilityValue(summary)
    }
}

// MARK: - Agents that people start themselves

private struct Elsewhere: View {
    let conversation: Conversation

    @Environment(\.openURL) private var openURL
    @State private var copied: Agent?
    /// It is in Antigravity's settings now.
    @State private var isInAntigravity = false
    @State private var failure: String?

    var body: some View {
        Form {
            if !Agent.apps.isEmpty {
                Section("Apps") { ForEach(Agent.apps, content: row) }
            }
            Section {
                ForEach(Agent.terminal, content: row)
            } header: {
                Text("Terminal")
            } footer: {
                Text("Copy the line for your agent, and paste it in Terminal.")
                    .foregroundStyle(.secondary)
            }
            Section {
                row(.other)
            } footer: {
                Text("Copy the settings into your agent’s list of MCP servers.")
                    .foregroundStyle(.secondary)
            }
            Section { status }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Not a LabeledContent, which measures its row from the text at the top but from the button at the bottom.
    private func row(_ agent: Agent) -> some View {
        HStack {
            Text(agent.rawValue)
            Spacer()
            switch agent.way {
            case .copy(let text):
                RowButton(title: copied == agent ? "Copied" : "Copy") { copy(text, for: agent) }
                    .help(text)
                    .accessibilityLabel("Copy for \(agent.rawValue)")
            case .open(let link):
                RowButton(title: "Add") { openURL(link) }
                    .accessibilityLabel("Add to \(agent.rawValue)")
            case .claudeApp:
                RowButton(title: "Add", action: addToClaude)
                    .accessibilityLabel("Add to \(agent.rawValue)")
            case .antigravityApp:
                RowButton(title: isInAntigravity ? "Added" : "Add", action: addToAntigravity)
                    .disabled(isInAntigravity)
                    .accessibilityLabel(isInAntigravity ? "Added to \(agent.rawValue)" : "Add to \(agent.rawValue)")
            }
        }
        .padding(.vertical, -2)
    }

    @ViewBuilder private var status: some View {
        if let failure = failure ?? conversation.agentFailure {
            Label(failure, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else if let agent = conversation.agent {
            Label {
                Text("\(agent) is connected")
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
        } else {
            Text(isInAntigravity ? "Quit Antigravity and open it again. Then ask for music in a new conversation." : "No agent connected yet")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func copy(_ text: String, for agent: Agent) {
        Clipboard.copy(text)
        copied = agent
        Task {
            try? await Task.sleep(for: .seconds(2))
            if copied == agent { copied = nil }
        }
    }

    private func addToAntigravity() {
        do {
            try AntigravitySettings.add(helper: Agent.helper)
            (isInAntigravity, failure) = (true, nil)
        } catch {
            failure = "Helium could not be added to Antigravity. \(error.localizedDescription)"
        }
    }

    private func addToClaude() {
        Task {
            do {
                try await ClaudeApp.add(helper: Agent.helper)
                failure = nil
            } catch {
                failure = "Helium could not be added to Claude. \(error.localizedDescription)"
            }
        }
    }
}

private enum Clipboard {
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        AccessibilityNotification.Announcement("Copied").post()
    }
}
