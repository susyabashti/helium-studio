import Foundation
import HeliumAgent
import HeliumSong

/// Short sentences that Helium understands by itself, so that they work at once and without an agent.
///
/// A sentence has to match from its first word to its last. Everything else is for the agent, which is better at
/// guessing what people mean.
public enum Phrases {
    public enum Order: Equatable, Sendable {
        /// The same tools the agents use, so the change becomes a step like any other.
        case use(tool: String, JSON)
        /// Drop what the agent is doing.
        case neverMind
        /// Listen to a melody, for this track if they said which.
        case hum(track: String?)
        /// Record what they sing: on this track if they said which, or on one of its own.
        case sing(track: String?, isAnother: Bool)
        /// It is that way already.
        case nothingToDo(String)
    }

    public static func order(for sentence: String, in session: Session) -> Order? {
        var words = words(in: sentence)
        while true {
            for (pattern, meaning) in patterns {
                if let match = match(words[...], pattern[...], in: session), let order = meaning(match, session) { return order }
            }
            guard let politer = withoutPoliteness(words) else { return nil }
            words = politer
        }
    }

    // MARK: - What they mean

    private struct Match {
        var track: Track?
        var number: Double?
        var size = Size.plain
        var voice: Voice?
        var look: Look?
    }

    private enum Size { case small, plain, large }

    private typealias Meaning = @Sendable (Match, Session) -> Order?

    /// `a|b` is one word or the other, and `a?` may be missing. TRACK is any name of a track, NUMBER a number, VOICE one that
    /// a recording can be turned into, LOOK one that the stage can have, and SOME may be words such as "a little" or "much".
    /// "The" is never heard.
    private static let phrases: [(Meaning, [String])] = [
        (neverMind, ["never mind", "nevermind|cancel", "cancel|forget|scratch it|that"]),
        (anotherVoice, openings(["record|sing|add a? another|second|backing voice|vocal|vocals|singer"])),
        (sing, openings([
            "sing", "sing vocals|something", "sing something? over|along|with|on to? it|this|top|song|music?", "record me|myself|singing? singing?", "record|sing my|some|new? vocals|vocal|voice|singing",
            "record|sing|redo my? vocals|vocal|voice|singing again?", "record another|new take",
        ])),
        (singAgain, openings(["sing|record it|that|this|mine again", "sing|record my part|line|melody|bit again", "sing it one more time", "sing it once more"])),
        (singTrack, openings(["record|sing TRACK again?", "record TRACK over? again"])),
        (hum, openings(["hum|sing it|this|something? to? you?", "hum|sing you? a|my new? melody|tune|line|part|solo?", "hum|sing you? a|my? new? TRACK"])),
        (changeVoice, ["make|turn|change TRACK", "make|turn|change it|that"].flatMap { opening in
            ["sound? like|into|to? a|an? VOICE voice?"].map { "\(opening) \($0)" }
        } + ["use|try|add? a|an? VOICE voice", "give me a|an? VOICE voice?"]),
        (play, ["play|start|resume it|song|music?", "start|keep playing|going", "continue"]),
        (pause, ["pause|stop it|song|music|playing?", "hold on"]),
        (startOver, ["start over", "play|take? it|song? from top|start|beginning", "play it|song? again"]),
        (undo, ["undo it|that?", "undo last one|step|change|thing", "take it|that back", "go back"]),
        (redo, ["redo it|that?", "put|bring it|that back"]),
        (showStudio, ["show|open me? timeline|studio|tracks|notes", "go|switch|take me? back? to timeline|studio|tracks", "timeline|studio view?"]),
        (showStage, ["show|open me? stage|visualizer", "go|switch|take me? back? to stage|visualizer", "close timeline|studio", "stage view?"]),
        (showRing, ["show|open me? ring", "go|switch|take me? back? to ring", "ring view?"]),
        (showProjector, ["show|open me? projector", "go|switch|take me? back? to projector", "projector view?"]),
        (project, [
            "project it|this|song|ring|stage?", "start projecting|projector", "turn|switch on projector", "turn|switch projector on", "projector on",
            "put|throw|show|play|beam|project it|this|song|ring|stage on|onto|to my? wall|projector|tv|television",
        ]),
        (stopProjecting, [
            "stop projecting|projector", "turn|switch off projector", "turn|switch projector off", "projector off", "take it|this|song|ring|stage off my? wall|projector|tv|television",
        ]),
        (openTrack, ["show|open|edit me?", "let me see|edit"].flatMap { ["\($0) TRACK track|notes?", "\($0) notes of|in|for TRACK"] }),
        (showLook, [
            "show|use|try|give me? LOOK look?", "let me see LOOK look?", "go|switch|change|take me? back? to a|an? LOOK look?", "bring back LOOK look?", "LOOK look?",
            "make|turn|change|switch it|look|stage|visualizer to|into? a|an? LOOK look?",
        ]),
        (nextLook, ["next|another|different look|visualizer", "show|use|try|give me? a? next|another|different|new look|visualizer", "go|switch|change to? a? next|another|different|new? look|visualizer"]),
        (lastLook, ["previous|last look|visualizer", "show|use|try|give me? previous|last look|visualizer", "go|switch|change|take me? back? to? previous|last look|visualizer"]),
        (faster, ["SOME faster|quicker", "make|play|take it|song? SOME faster|quicker SOME", "speed it|song? up SOME"]),
        (slower, ["SOME slower", "make|play|take it|song? SOME slower SOME", "slow it|song? down SOME"]),
        (tempo, [
            "set|change|make|put? it|tempo|speed? to|at? NUMBER bpm", "set|change|make|put? it|tempo|speed? to|at? NUMBER beats per|a minute",
            "set|change|put? tempo|speed to|at? NUMBER",
        ]),
        (everything, ["unmute|unsolo everything|all|everybody tracks?", "bring|put everything|it all? back in?", "everything|everybody|all back? in?", "unsolo TRACK?"]),
        (mute, ["mute|silence TRACK", "turn|switch off TRACK", "turn|switch? TRACK off", "no|without TRACK"]),
        (unmute, ["unmute TRACK", "turn|switch on TRACK", "turn|switch? TRACK back? on", "bring|put back TRACK", "bring|put? TRACK back in?"]),
        (solo, ["solo|only|just TRACK", "play|hear|solo? just|only? TRACK alone|only|solo"]),
        (remove, ["remove|delete|lose TRACK", "take out TRACK", "take TRACK out", "get rid of TRACK"]),
        (louder, ["make|turn? TRACK SOME louder|up SOME", "turn|bring up TRACK SOME", "SOME more TRACK"]),
        (quieter, ["make|turn|bring? TRACK SOME quieter|softer|down SOME", "turn|bring down TRACK SOME", "SOME less TRACK"]),
    ]

    /// The ways to say that somebody is about to do something.
    private static func openings(_ phrases: [String]) -> [String] {
        ["let|have me|us", "i'll|i'd|i", "i want|wanna to?", "i'd like to", "can i", "listen to me|this", "hear me", ""].flatMap { opening in phrases.map { "\(opening) \($0)" } }
    }

    private static let patterns = phrases.flatMap { meaning, phrases in
        phrases.map { (pattern: $0.split(separator: " ").map(String.init), meaning: meaning) }
    }

    private static let neverMind: Meaning = { _, _ in .neverMind }
    private static let hum: Meaning = { match, _ in .hum(track: match.track?.name) }
    private static let sing: Meaning = { _, _ in .sing(track: nil, isAnother: false) }
    private static let anotherVoice: Meaning = { _, _ in .sing(track: nil, isAnother: true) }
    /// It was a voice that was sung, if there is one. Otherwise it was a melody.
    private static let singAgain: Meaning = { _, session in session.lastVoice == nil ? .hum(track: nil) : .sing(track: nil, isAnother: false) }
    /// The notes of an instrument can be sung too, but that is humming.
    private static let singTrack: Meaning = { match, _ in match.track.flatMap { $0.vocal == nil ? nil : .sing(track: $0.name, isAnother: false) } }

    /// Without a name it is the only voice there is, or the one that was changed last.
    private static let changeVoice: Meaning = { match, session in
        guard let voice = match.voice, let track = match.track ?? session.lastVoice.flatMap({ session.song.tracks[$0] }), track.vocal != nil else { return nil }
        return .use(tool: "vocals_set", ["track": .text(track.name), "voice": .text(voice.rawValue)])
    }

    private static let play = playback("play"), pause = playback("pause"), startOver = playback("start_over")

    private static func playback(_ action: String) -> Meaning {
        { _, _ in .use(tool: "playback_set", ["action": .text(action)]) }
    }

    private static let showStudio = view("studio"), showStage = view("stage"), showProjector = view("projector")
    private static let project: Meaning = { _, _ in .use(tool: "stage_set", ["project": true]) }
    private static let stopProjecting: Meaning = { _, _ in .use(tool: "stage_set", ["project": false]) }

    private static func view(_ name: String) -> Meaning {
        { _, _ in .use(tool: "stage_set", ["view": .text(name)]) }
    }

    /// The first look, and the place where it is.
    private static let showRing: Meaning = { _, _ in .use(tool: "stage_set", ["view": "stage", "look": "ring"]) }
    private static let showLook: Meaning = { match, _ in match.look.map { .use(tool: "stage_set", ["look": .text($0.rawValue)]) } }
    private static let nextLook: Meaning = { _, _ in .use(tool: "stage_set", ["look": "next"]) }
    private static let lastLook: Meaning = { _, _ in .use(tool: "stage_set", ["look": "previous"]) }

    private static let openTrack: Meaning = { match, _ in
        match.track.map { .use(tool: "stage_set", ["view": "studio", "track": .text($0.name)]) }
    }

    private static let undo: Meaning = { _, session in
        session.steps.contains(where: \.isOn) ? .use(tool: "undo", [:]) : nil
    }

    private static let redo: Meaning = { _, session in
        session.steps.last { !$0.isOn }.map { .use(tool: "undo", ["step": .number(Double($0.id)), "on": true]) }
    }

    private static let faster = speed(1), slower = speed(-1)

    private static func speed(_ sign: Double) -> Meaning {
        { match, session in
            let share = switch match.size { case .small: 0.03; case .plain: 0.07; case .large: 0.15 }
            return tempo((session.song.tempo * (1 + sign * share)).rounded())
        }
    }

    private static let tempo: Meaning = { match, _ in match.number.flatMap(tempo) }

    private static func tempo(_ bpm: Double) -> Order? {
        (40...240).contains(bpm) ? .use(tool: "tempo_set", ["bpm": .number(bpm)]) : nil
    }

    private static let mute: Meaning = { match, _ in
        match.track.map { $0.mix.isMuted ? .nothingToDo("\($0.name): already muted") : .use(tool: "mix_set", ["track": .text($0.name), "mute": true]) }
    }

    private static let unmute: Meaning = { match, _ in
        match.track.flatMap { $0.mix.isMuted ? .use(tool: "mix_set", ["track": .text($0.name), "mute": false]) : nil }
    }

    private static let solo: Meaning = { match, _ in
        match.track.map { .use(tool: "mix_set", ["track": .text($0.name), "solo": true]) }
    }

    /// Taking solo off any one track brings all of them back.
    private static let everything: Meaning = { _, session in
        Lane.allCases.lazy.compactMap { session.song.tracks[$0] }.first.map {
            .use(tool: "mix_set", ["track": .text($0.name), "solo": false, "caption": "Everything is back"])
        }
    }

    private static let remove: Meaning = { match, _ in
        match.track.map { .use(tool: "track_remove", ["track": .text($0.name)]) }
    }

    private static let louder = loudness(1), quieter = loudness(-1)

    private static func loudness(_ sign: Double) -> Meaning {
        { match, _ in
            guard let track = match.track else { return nil }
            let step = switch match.size { case .small: 2.0; case .plain: 3.0; case .large: 6.0 }
            let level = min(max(track.mix.level + sign * step, -40), 12)
            guard level != track.mix.level else { return nil }
            return .use(tool: "mix_set", ["track": .text(track.name), "level": .number(level), "caption": .text("\(track.name) \(sign > 0 ? "louder" : "quieter")")])
        }
    }

    // MARK: - Matching

    private static func match(_ words: ArraySlice<String>, _ pattern: ArraySlice<String>, in session: Session, so far: Match = Match()) -> Match? {
        guard var next = pattern.first else { return words.isEmpty ? far : nil }
        let rest = pattern.dropFirst()
        let isOptional = next.hasSuffix("?")
        if isOptional { next.removeLast() }

        switch next {
        case "TRACK":
            let song = session.song
            for count in stride(from: min(4, words.count), to: 0, by: -1) {
                guard let track = find(words.prefix(count).joined(separator: " "), in: song, lastVoice: session.lastVoice) else { continue }
                var match = far
                match.track = track
                if let found = Self.match(words.dropFirst(count), rest, in: session, so: match) { return found }
            }
        case "NUMBER":
            if let word = words.first, let number = Double(word) {
                var match = far
                match.number = number
                if let found = Self.match(words.dropFirst(), rest, in: session, so: match) { return found }
            }
        case "VOICE":
            for (name, voice) in voices where words.starts(with: name) {
                var match = far
                match.voice = voice
                if let found = Self.match(words.dropFirst(name.count), rest, in: session, so: match) { return found }
            }
        case "LOOK":
            for (name, look) in looks where words.starts(with: name) {
                var match = far
                match.look = look
                if let found = Self.match(words.dropFirst(name.count), rest, in: session, so: match) { return found }
            }
        case "SOME":
            for (amount, size) in amounts where words.starts(with: amount) {
                var match = far
                match.size = size
                if let found = Self.match(words.dropFirst(amount.count), rest, in: session, so: match) { return found }
            }
            return Self.match(words, rest, in: session, so: far)
        default:
            if let word = words.first, next.split(separator: "|").contains(Substring(word)), let found = Self.match(words.dropFirst(), rest, in: session, so: far) { return found }
        }
        return isOptional ? Self.match(words, rest, in: session, so: far) : nil
    }

    private static let amounts: [([String], Size)] = [
        ("a little bit", .small), ("a tiny bit", .small), ("a little", .small), ("a bit", .small), ("a touch", .small), ("slightly", .small),
        ("a lot", .large), ("much", .large), ("way", .large),
    ].map { ($0.split(separator: " ").map(String.init), $1) }

    private static let voices: [([String], Voice)] = [
        ("natural normal original raw", .natural), ("tuned autotuned autotune auto-tuned auto-tune", .tuned), ("helium chipmunk squeaky tiny", .helium), ("deep low giant monster", .deep), ("high small child", .high),
        ("choir crowd", .choir), ("harmony harmonies", .harmony), ("robot robotic vocoder", .robot), ("whisper whispering whispered", .whisper),
    ].flatMap { names, voice in names.split(separator: " ").map { ([String($0)], voice) } } + [(["auto", "tuned"], .tuned), (["auto", "tune"], .tuned)]

    private static let looks: [([String], Look)] = Look.allCases.map { ([$0.rawValue], $0) } + [(["cells"], .cell), (["pixels"], .pixel), (["pixel", "art"], .pixel), (["northern", "lights"], .aurora)]

    /// Puts the words right that sound like something else, and hardly ever mean that in a studio.
    static func corrected(_ sentence: String) -> String {
        let known = ["base": "bass", "bases": "bass", "baseline": "bass line", "cords": "chords", "cord": "chord"]
        return sentence.split(separator: " ", omittingEmptySubsequences: false).map { word in
            let core = word.trimmingCharacters(in: .punctuationCharacters)
            guard let right = known[core.lowercased()] else { return String(word) }
            return word.replacingOccurrences(of: core, with: core.first?.isUppercase == true ? right.prefix(1).uppercased() + right.dropFirst() : right)
        }.joined(separator: " ")
    }

    /// Words worth listening for: the names of the tracks, and what people say in a studio and nowhere else.
    public static func expected(in song: Song) -> [String] {
        let words = ["bass", "hi-hat", "clap", "snare", "kick drum", "cowbell", "tambourine", "arpeggiator", "arpeggio", "synth", "pad", "chord", "BPM", "reverb", "phaser", "off-beats", "livelier", "projector", "vocals", "vocoder", "auto-tune", "choir", "harmony"]
        return words + Look.allCases.map(\.name) + Instrument.played.map(\.name) + Lane.allCases.compactMap { song.tracks[$0]?.name }
    }

    /// Nobody ends a sentence on its last word. “On”, “in” and “more” are not among these, because people do end on them.
    static func isOpen(_ sentence: String) -> Bool {
        let never: Set = [
            "a", "an", "the", "and", "or", "but", "with", "of", "for", "from", "into", "than", "my", "every", "make", "add", "give", "put", "bring",
            "let's", "can", "could", "um", "uh",
        ]
        guard let last = sentence.split(separator: " ").last else { return false }
        return never.contains(last.lowercased().replacing("’", with: "'").trimmingCharacters(in: .punctuationCharacters))
    }

    /// Lower case and without punctuation.
    private static func words(in sentence: String) -> [String] {
        let known = ["bpms": "bpm"]
        let letters = corrected(sentence).lowercased().map { $0.isLetter || $0.isNumber || ".'’".contains($0) ? $0 : " " }
        return String(letters).split(separator: " ").map { $0.trimmingCharacters(in: .init(charactersIn: ".'’")) }
            .filter { !$0.isEmpty && $0 != "the" }.map { known[$0] ?? $0 }
    }

    private static let openings = ["hey helium", "helium", "okay", "ok", "and", "now", "so", "then", "please", "can you", "could you", "would you", "let's", "just"].map { $0.split(separator: " ").map(String.init) }
    private static let closings = ["please", "for now", "now", "for me", "again", "thanks", "thank you", "helium"].map { $0.split(separator: " ").map(String.init) }

    /// One polite word less, if there is one.
    private static func withoutPoliteness(_ words: [String]) -> [String]? {
        if let opening = openings.first(where: { words.count > $0.count && words.starts(with: $0) }) { return Array(words.dropFirst(opening.count)) }
        if let closing = closings.first(where: { words.count > $0.count && words.suffix($0.count).elementsEqual($0) }) { return words.dropLast(closing.count) }
        return nil
    }

    // MARK: - Tracks

    /// The one track somebody can mean by this. Nil if there is none, or more than one. Of several voices, it is the last one.
    public static func find(_ spoken: String, in song: Song, lastVoice: Lane? = nil) -> Track? {
        let wanted = plain(spoken), tracks = Lane.allCases.compactMap { lane in song.tracks[lane].map { (lane, $0) } }
        let named = tracks.filter { plain($0.1.name) == wanted }
        if !named.isEmpty { return named.count == 1 ? named[0].1 : nil }
        let known = tracks.filter { nicknames($0.0, $0.1.instrument).contains { plain($0) == wanted } }
        if known.count > 1, known.allSatisfy({ $0.1.vocal != nil }) { return known.first { $0.0 == lastVoice }?.1 }
        return known.count == 1 ? known[0].1 : nil
    }

    /// The tracks that a longer sentence talks about.
    public static func tracks(in sentence: String, of song: Song) -> [Track] {
        let words = words(in: sentence)
        let found = words.indices.flatMap { start in (1...3).filter { start + $0 <= words.count }.compactMap { find(words[start..<(start + $0)].joined(separator: " "), in: song) } }
        return Lane.allCases.compactMap { song.tracks[$0] }.filter { track in found.contains { $0.name == track.name } }
    }

    /// "Drums" and "drum track" are the same, and so are "bass line" and "bass".
    private static func plain(_ name: String) -> String {
        var name = String(name.lowercased().filter { $0.isLetter || $0.isNumber })
        for ending in ["track", "part", "line", "sound"] where name.hasSuffix(ending) && name.count > ending.count + 2 { name.removeLast(ending.count) }
        if name.hasSuffix("s"), name != "bass" { name.removeLast() }
        return name
    }

    private static func nicknames(_ lane: Lane, _ instrument: Instrument) -> [String] {
        let kind = switch instrument {
        case .discoKit, .eightOhEightKit: ["drums", "beat", "kit", "percussion"]
        case .analogBass, .subBass, .acidBass: ["bass"]
        case .housePiano, .electricPiano: ["piano", "keys"]
        case .softLead, .brightLead: ["lead", "melody"]
        case .polySynth, .superSaw: ["synth"]
        case .warmPad: ["pad"]
        case .glassPluck: ["pluck"]
        case .vocals: ["voice", "singing", "singer", "my voice", "my vocals", "my singing", "me"]
        default: [String]()
        }
        return [instrument.name] + kind + (lane == .arpeggiator ? ["arp", "arpeggio"] : [])
    }
}
