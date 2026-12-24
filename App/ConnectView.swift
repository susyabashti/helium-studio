import SwiftUI

/// How to add Helium to an agent, and whether one has arrived.
struct ConnectView: View {
    let studio: Studio

    @Environment(\.dismiss) private var dismiss
    @State private var copied: Agent?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Play it with your agent")
                .font(.title2.weight(.semibold))
            Text("Add Helium once. Then ask for music in your own words.")
                .foregroundStyle(.secondary)
                .padding(.top, 4)

            VStack(spacing: 0) {
                ForEach(Agent.allCases) { agent in
                    if agent != Agent.allCases.first { Divider() }
                    row(agent)
                }
            }
            .padding(.vertical, 20)

            HStack {
                status
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
        .frame(width: 460)
        .preferredColorScheme(.dark)
    }

    private func row(_ agent: Agent) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(agent.rawValue)
                Text(agent.hint)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            switch agent.way {
            case .copy(let text):
                Button(copied == agent ? "Copied" : "Copy") { copy(text, for: agent) }
                    .help(text)
                    .accessibilityLabel("Copy the line for \(agent.rawValue)")
            case .open(let link):
                Link("Add", destination: link)
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Add Helium to \(agent.rawValue)")
            }
        }
        .frame(height: 52)
    }

    @ViewBuilder private var status: some View {
        if let failure = studio.agentFailure {
            Label(failure, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.secondary)
        } else if let agent = studio.agent {
            Label("\(agent) is connected", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        } else {
            Text("No agent has called yet")
                .foregroundStyle(.secondary)
        }
    }

    private func copy(_ text: String, for agent: Agent) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = agent
        Task {
            try? await Task.sleep(for: .seconds(2))
            if copied == agent { copied = nil }
        }
    }
}
