import SwiftUI

/// How to add Helium to an agent, and whether one has arrived.
struct ConnectView: View {
    let studio: Studio

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var copied: Agent?
    @State private var failure: String?

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Text("Play Helium with your agent")
                    .font(.title2.weight(.semibold))
                Text("Add it once. Then ask for music in your own words.")
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 28)

            if Agent.isHelperStaying {
                agents
            } else {
                Text("Move Helium Studio to your Applications folder first, and open it from there. Your agent will look for it in the same place every time.")
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(36)
            }

            HStack(spacing: 12) {
                status
                Spacer()
                Button { dismiss() } label: { Text("Done").frame(width: Self.buttonWidth) }
                    .keyboardShortcut(.defaultAction)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 440)
        .preferredColorScheme(.dark)
    }

    private var agents: some View {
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
                button(copied == agent ? "Copied" : "Copy") { copy(text, for: agent) }
                    .help(text)
                    .accessibilityLabel("Copy for \(agent.rawValue)")
            case .open(let link):
                button("Add") { openURL(link) }
                    .accessibilityLabel("Add to \(agent.rawValue)")
            case .claudeApp:
                button("Add", action: addToClaude)
                    .accessibilityLabel("Add to \(agent.rawValue)")
            }
        }
        .padding(.vertical, -2)
    }

    /// One width for every button, so that they line up and stay in place when the word changes.
    private static let buttonWidth: CGFloat = 46

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).frame(width: Self.buttonWidth) }
    }

    @ViewBuilder private var status: some View {
        if let failure = failure ?? studio.agentFailure {
            Label(failure, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else if let agent = studio.agent {
            Label {
                Text("\(agent) is connected")
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
        } else {
            Text("No agent connected yet")
                .foregroundStyle(.secondary)
        }
    }

    private func copy(_ text: String, for agent: Agent) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        AccessibilityNotification.Announcement("Copied").post()
        copied = agent
        Task {
            try? await Task.sleep(for: .seconds(2))
            if copied == agent { copied = nil }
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
