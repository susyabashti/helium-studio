import Foundation

/// Reads a sentence once more before anybody goes by it. What people only say while they think goes. And if the scribe changes a word,
/// there has to be a reason: a language model writes well, but it likes to shorten, to embellish and to answer. Nobody should have to
/// say something twice because of that.
struct Proof: Sendable {
    /// Words that make sense in a studio.
    private let names: Set<String>
    /// If one of these was heard, nothing else takes its place.
    private let known: Set<String>
    /// It knows no other language.
    let isEnglish: Bool

    /// `names` are the tracks, sections and instruments that somebody may talk about, and what else people say in a studio.
    init(names: [String] = [], isEnglish: Bool = true) {
        self.names = Set(names.flatMap(Self.words).map(\.plain))
        known = self.names.union(Self.words(Self.orders).map(\.plain))
        self.isEnglish = isEnglish
    }

    /// The ear isn’t always sure. Its first guess is the likeliest one, but another one is better if it is about as long and has more
    /// words that make sense in a studio: “kick drum” and not “kick jump”.
    func best(of guesses: [String]) -> String {
        guard isEnglish, let first = guesses.first else { return guesses.first ?? "" }
        func count(_ some: Set<String>, in guess: String) -> Int { Self.words(guess).count { some.contains($0.plain) } }
        return guesses.filter { abs(Self.words($0).count - Self.words(first).count) < 2 && count(Self.everyday, in: $0) >= count(Self.everyday, in: first) }
            .max { count(names, in: $0) < count(names, in: $1) } ?? first
    }

    /// These sound like a word from a studio, but people say them all the time, so none of them may go for one: “keep” and “kick”, “a
    /// bit” and “a beat”.
    private static let everyday: Set = ["bit", "keep", "leave", "let", "bring", "part", "quiet", "first", "into", "things", "from"]

    private struct Word {
        /// As it is written, with the comma behind it.
        var text: Substring
        /// Lower case, letters and numbers only.
        var plain: String

        init(_ text: Substring) { (self.text, plain) = (text, Draft.plain(text)) }

        var isEnd: Bool { text.last.map { ",.;:!?–-".contains($0) } ?? false }
    }

    private static func words(_ text: String) -> [Word] { text.split(whereSeparator: \.isWhitespace).map(Word.init) }

    // MARK: - Without any help

    /// Without “um” and “uh”, “okay, so” at the start, “like” between two commas, and words that somebody said again until they knew
    /// how to go on.
    func tidied(_ heard: String) -> String {
        guard isEnglish else { return heard }
        var kept: [Word] = [], pause: Int?
        for var word in Self.words(heard) {
            // No sentence ended there, somebody was thinking.
            if let last = kept.last, last.text.last == ".", let first = word.text.first {
                let isOpen = Phrases.isOpen(last.plain) && (last.text.first?.isLowercase == true || kept.count == 1)     // “A” may be a key
                if isOpen || kept.count == pause && first.isLowercase { kept[kept.count - 1].text.removeLast() }
                if isOpen, word.text.dropFirst().first?.isLowercase == true { word.text = first.lowercased() + word.text.dropFirst() }
            }
            kept.append(word)
            for aside in Self.asides where kept.count >= aside.count && kept.suffix(aside.count).map(\.plain) == aside {
                let start = kept.count - aside.count, isAside = word.isEnd && (start == 0 || kept[start - 1].isEnd)
                guard isAside || Self.thinking.contains(aside[0]) else { continue }
                kept.removeLast(aside.count)
                if isAside, kept.last?.text.last == "," { kept[start - 1].text.removeLast() }
                pause = start
                break
            }
            for count in 1...3 where kept.count >= 2 * count {
                let start = kept.count - count, first = start - count, again = kept[start...].map(\.plain), before = kept[first..<start].map(\.plain)
                let isStumble = count > 1 ? !Self.small.isDisjoint(with: again) : Self.stumbles.contains(again[0]) || kept[first].isEnd && !Self.small.contains(again[0])
                guard again == before && (isStumble || start == pause) || count == 1 && Self.articles.isSuperset(of: again + before) else { continue }
                if kept[first].text.first?.isLowercase == true { kept[start].text = kept[start].text.prefix(1).lowercased() + kept[start].text.dropFirst() }
                kept.removeSubrange(first..<start)
            }
        }
        while kept.count > 1, let first = kept.first, Self.starts.contains(first.plain), first.isEnd || Self.starts.contains(kept[1].plain) || first.plain == "so" && !Self.afterSo.contains(kept[1].plain) { kept.removeFirst() }
        let text = Phrases.corrected(kept.map(\.text).joined(separator: " "))
        return heard.first?.isUppercase == true ? text.prefix(1).uppercased() + text.dropFirst() : text
    }

    private static func phrases(_ text: String) -> [[String]] { text.split(separator: ",").map { $0.split(separator: " ").map(String.init) } }

    /// Never means anything.
    private static let thinking: Set = ["um", "umm", "uh", "uhh", "er", "erm", "hm", "hmm", "mm"]
    /// Means nothing if it stands between two commas.
    private static let asides = thinking.map { [$0] } + phrases("ah,oh,like,you know,basically")
    /// Means nothing at the start of a sentence, with a comma or another one of these behind it.
    private static let starts: Set = ["so", "okay", "ok", "right", "well", "yeah", "alright", "basically"], afterSo: Set = ["far", "much", "many", "long"]
    private static let articles: Set = ["a", "an", "the"]
    /// Nobody says one of these twice in a row and means it. “In” is not among them: “bring it in, in the chorus”.
    private static let stumbles: Set = ["a", "an", "the", "to", "of", "and", "or", "but", "with", "my", "some", "can", "could", "i", "we", "they", "lets", "just", "so", "maybe"]
    /// Holds a sentence together, but doesn’t say what to do.
    private static let small = stumbles.union(["in", "on", "at", "for", "it", "is", "its", "be", "that", "this", "these", "them", "you", "me", "id", "ill", "im", "make", "then", "as", "no", "very", "really", "la"])

    // MARK: - What the scribe makes of it

    /// Whether every single change has a reason. If one has none, the scribe got carried away, and the rest is no better.
    func approves(_ answer: String, for heard: String) -> Bool {
        let old = Self.words(heard), new = Self.words(answer)
        guard !new.isEmpty, !isTakenBack(old, new) else { return !new.isEmpty }
        /// Whether there is a way to here that makes sense, word by word.
        var fits = Array(repeating: Array(repeating: false, count: new.count + 1), count: old.count + 1)
        for i in 0...old.count {
            for j in 0...new.count {
                fits[i][j] = i + j == 0
                    || j > 0 && fits[i][j - 1] && Self.glue.contains(new[j - 1].plain)
                    || (1...6).contains { $0 <= i && fits[i - $0][j] && isNoise((i - $0)..<i, in: old) }
                    || (1...3).contains { a in a <= i && (1...3).contains { b in b <= j && fits[i - a][j - b] && isSame(old[(i - a)..<i].map(\.plain), new[(j - b)..<j].map(\.plain)) } }
            }
        }
        return fits[old.count][new.count]
    }

    /// Whether these are the same words, or sound almost the same.
    private func isSame(_ old: [String], _ new: [String]) -> Bool {
        if old.joined() == new.joined() { return true }
        guard old.first != new.first, old.last != new.last, known.isDisjoint(with: old), Self.no.isDisjoint(with: old + new) else { return false }
        let a = Self.sound(old.joined()), b = Self.sound(new.joined()), length = Double(max(a.count, b.count))
        return length > 0 && Self.distance(a, b) <= length * (Self.small.isSuperset(of: old + new) ? 0.25 : length < 3 ? 0.5 : 0.4)
    }

    /// Whether these words can go. People said them while they were thinking, or started over.
    private func isNoise(_ range: Range<Int>, in words: [Word]) -> Bool {
        let after = words[range.upperBound...].map(\.plain), before = words[..<range.lowerBound].map(\.plain)
        var rest = words[range].map(\.plain), isStart = range.lowerBound == 0 || words[range.lowerBound - 1].isEnd
        while let filler = Self.fillers.first(where: rest.starts) ?? (isStart ? Self.openings.first(where: rest.starts) : nil) {
            if filler == ["like"], let last = before.last, Self.needsLike.contains(last) { return false }
            rest.removeFirst(filler.count)
            isStart = true
        }
        if after.starts(with: rest) || before.suffix(rest.count).elementsEqual(rest) { return true }
        // “Can you make, can you add some drums”
        let lost = rest.filter { !Self.small.contains($0) }
        return rest.count <= 4 && rest.first == after.first && lost.count <= 1 && known.isDisjoint(with: lost)
    }

    /// “Make the piano louder, no wait, the organ”. Everything they say after that has to be there, and nothing may be new.
    private func isTakenBack(_ old: [Word], _ new: [Word]) -> Bool {
        let words = old.map(\.plain), answer = Set(new.map(\.plain))
        return words.indices.dropFirst().contains { start in
            guard let cue = Self.cues.first(where: { words[start...].starts(with: $0) }), cue != ["no"] || old[start - 1].isEnd && old[start].isEnd else { return false }
            let after = Set(words[(start + cue.count)...]).subtracting(Self.small), lost = words[..<start].indices.filter { !Self.small.contains(words[$0]) && !answer.contains(words[$0]) }
            guard !after.isEmpty, after.isSubset(of: answer), answer.isSubset(of: words) else { return false }
            // Either there is more in what they say now, or it was one thing, such as “house piano”.
            return lost.count < max(after.count, 2) || lost.count < 4 && lost.last! - lost[0] < lost.count
        }
    }

    /// Changes everything, so it never comes or goes by itself.
    private static let no: Set = ["no", "not", "never", "none", "dont", "doesnt", "didnt", "isnt", "arent", "cant", "wont", "without"]
    /// Easily lost between two words.
    private static let glue: Set = ["a", "an", "the", "of", "to"]
    private static let orders = "add remove mute unmute solo play stop loop undo redo more less up down out off cooler harder longer shorter bigger smaller"
    private static let fillers = phrases("you know what,whats it called,what its called,what do you call it,you know,i mean,kind of,sort of,basically,actually,literally,like,um,uh,ah,er,hmm")
    /// Only at the start of what they say.
    private static let openings = phrases("all right,alright,lets see,let me see,let me think,okay,ok,right,so,well,yeah,yes,oh,hey,sorry,now,and")
    private static let needsLike: Set = ["i", "we", "they", "would", "id", "wed", "sound", "sounds", "feel", "feels", "look", "looks", "something", "more", "it", "play", "just"]
    private static let cues = phrases("no wait,no weight,no way,wait no,oh wait,actually no,no actually,no sorry,sorry no,sorry,i mean,i meant,scratch that,or rather,no no,no")

    // MARK: - How words sound

    /// The consonants, by the way they sound. Those that are easily taken for each other are the same, as in “at” and “add”. The vowels
    /// are what every accent says in its own way.
    private static func sound(_ word: String) -> [Character] {
        var word = word
        for (letters, sound) in [("ch", "k"), ("ph", "f"), ("gh", ""), ("th", "t"), ("sh", "s"), ("qu", "kw"), ("x", "ks"), ("ce", "se"), ("ci", "si"), ("cy", "sy")] { word = word.replacing(letters, with: sound) }
        let alike: [Character: Character] = ["b": "p", "d": "t", "c": "k", "g": "k", "q": "k", "z": "s", "v": "f"]
        var sound: [Character] = [], last: Character?
        for (letter, next) in zip(word, word.dropFirst().map(Optional.some) + [nil]) {
            let plain = alike[letter] ?? letter
            defer { last = plain }
            if plain == last || "aeiouyh".contains(plain) || plain == "w" && next.map({ !"aeiouy".contains($0) }) ?? true { continue }
            sound.append(plain)
        }
        return sound
    }

    /// How many of them have to change.
    private static func distance(_ a: [Character], _ b: [Character]) -> Double {
        func cost(_ letter: Character) -> Double { letter == "r" || letter == "w" ? 0.5 : 1 }
        func cost(_ a: Character, _ b: Character) -> Double { a == b ? 0 : ["mn", "nm", "lr", "rl", "fw", "wf", "js", "sj", "jk", "kj"].contains("\(a)\(b)") ? 0.5 : 1 }
        var row = [0.0]
        for letter in b { row.append(row.last! + cost(letter)) }
        for letter in a {
            var corner = row[0]
            row[0] += cost(letter)
            for (index, other) in b.enumerated() {
                let best = min(corner + cost(letter, other), row[index] + cost(other), row[index + 1] + cost(letter))
                (corner, row[index + 1]) = (row[index + 1], best)
            }
        }
        return row.last!
    }
}
