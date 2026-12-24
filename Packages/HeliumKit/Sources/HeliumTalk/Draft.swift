import Foundation

/// All that a recogniser has understood, word for word. It goes over the last part again and again, until that is final.
struct Script {
    private var settled = "", told = ""
    private(set) var text = ""

    /// Tells whether anybody should know. When a part is final, the rest is gone, but only for a moment: it comes again right after.
    mutating func hear(_ part: String, isFinal: Bool) -> Bool {
        let whole = settled.isEmpty || settled.hasSuffix(" ") || part.hasPrefix(" ") ? settled + part : settled + " " + part
        if isFinal { settled = whole }
        text = whole.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text != told, !isFinal || text.count > told.count else { return false }
        told = text
        return true
    }
}

/// A sentence while it is being said: its start, as good as the scribe has made it, and behind it what was heard since.
struct Draft {
    private let proof: Proof
    /// All that was heard so far, without what people only say while they think.
    private(set) var heard = ""
    private var readings: [(heard: [String], text: String)] = []

    init(_ proof: Proof) { self.proof = proof }

    mutating func hear(_ words: String) { heard = proof.tidied(words) }

    /// What the scribe made of these words. If there is no reason for it, they stay as they are.
    mutating func read(_ words: String, as answer: String) {
        let answer = answer.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: "\"“”")))
        readings.append((Self.words(words), proof.approves(answer, for: words) ? answer : best(for: words)))
    }

    /// The scribe has been through all of it.
    var isRead: Bool { heard.isEmpty || reading(of: heard)?.heard.count == Self.words(heard).count }

    /// No sentence on the stage has a full stop.
    var text: String {
        let text = best(for: heard)
        return text.last == "," || text.last == "." && !text.hasSuffix("..") ? String(text.dropLast()) : text
    }

    private func best(for heard: String) -> String {
        guard let reading = reading(of: heard) else { return heard }
        let words = heard.split(separator: " "), rest = words.dropFirst(reading.heard.count)
        guard !rest.isEmpty else { return reading.text }
        // The scribe ends every sentence, but here it goes on.
        let start = reading.text.reversed().drop(while: \.isPunctuation).reversed(), end = words[rest.startIndex - 1].reversed().prefix(while: \.isPunctuation).reversed()
        return ([String(start) + String(end)] + rest.map(String.init)).joined(separator: " ")
    }

    /// The longest one that still holds. The ear changes its mind about the last few words, but rarely about the ones before.
    private func reading(of heard: String) -> (heard: [String], text: String)? {
        let words = Self.words(heard)
        return readings.filter { words.starts(with: $0.heard) }.max { $0.heard.count <= $1.heard.count }
    }

    private static func words(_ text: String) -> [String] { text.split(separator: " ").map(plain) }

    /// Lower case, letters and numbers only.
    static func plain(_ text: some StringProtocol) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }
}
