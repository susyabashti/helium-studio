import HeliumAgent

/// Something an agent leaves to the person, such as which model plays. What there is to choose from is up to the agent.
public struct Choice: Equatable, Identifiable, Sendable {
    /// In the order they are made in: the model decides what the others have to offer. The values are the protocol's.
    public enum Kind: String, CaseIterable, Sendable {
        case model
        case thinking = "thought_level"
        case speed
    }

    public struct Option: Hashable, Identifiable, Sendable {
        public var id: String
        public var name: String
    }

    public var kind: Kind
    public var name: String
    public var options: [Option]
    /// The one that counts now.
    public var chosen: Option.ID

    public var id: Kind { kind }

    /// What the person sees at a glance, such as "GPT 5.5 · Low". A speed is only worth a word if it isn't the usual one.
    public static func summary(of choices: [Choice]) -> String {
        choices.compactMap { choice in
            guard let option = choice.options.first(where: { $0.id == choice.chosen }) else { return nil }
            if choice.kind == .speed { return option == choice.options.first ? nil : option.name == "On" ? choice.name : option.name }
            return choice.kind == .thinking && option.id == "default" ? nil : option.name
        }.joined(separator: " · ")
    }

    /// Reads what an agent says about itself.
    static func all(in options: [JSON]) -> [Choice] {
        Kind.allCases.compactMap { kind in options.lazy.compactMap { Choice($0, kind) }.first }
    }

    private init?(_ option: JSON, _ kind: Kind) {
        guard option["category"]?.text == kind.rawValue, let chosen = option["currentValue"]?.text else { return nil }
        // Some come in groups.
        options = (option["options"]?.list ?? []).flatMap { $0["options"]?.list ?? [$0] }.compactMap(Option.init)
        guard !options.isEmpty else { return nil }
        self.kind = kind
        self.chosen = chosen
        name = switch kind {
        case .model: "Model"
        case .thinking: "Thinking"
        case .speed: option["name"]?.text ?? "Speed"
        }
    }
}

private extension Choice.Option {
    init?(_ option: JSON) {
        guard let id = option["value"]?.text else { return nil }
        self.id = id
        name = option["name"]?.text ?? id
        // Claude calls it "Default (recommended)", and only the description says which model that is.
        if id == "default", let about = option["description"]?.text, about.count <= 30 { name = "Default (\(about))" }
        if name == "Xhigh" { name = "Extra high" }                             // Codex's word for it
    }
}
