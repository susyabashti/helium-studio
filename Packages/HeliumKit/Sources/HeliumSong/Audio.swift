import Foundation

/// A sound file that somebody added to a song, such as a voice that an agent found. The song only knows what it is about.
/// The file itself is on a shelf next to the songs, because it can be large.
public struct Audio: Identifiable, Codable, Sendable {
    /// Follows from what is in the file, so the same file is kept once, however often it is added.
    public var id: String
    public var name: String
    /// What the name of the file ends with, such as wav.
    public var kind: String
    /// How long it is.
    public var seconds: Double
    /// Beats per minute, if anybody knows.
    public var tempo: Double?
    /// Where a bar begins, in seconds. The others follow from that and the tempo.
    public var bar: Double?
    /// The key it seems to be in, such as A minor.
    public var key: String?
    /// How loud it is at every moment, `loudnessRate` times a second. 0 is silence, and 255 the loudest there is.
    public var loudness: Data
    /// In decibels: how much it has to be turned up to be as loud as everything else.
    public var gain: Double
    /// Where it comes from: a link, or the name of the file it was.
    public var source: String?
    /// Who made it and what they allow, in the words of whoever added it.
    public var credit: String?
    /// The file itself. Only a copy of a song that goes somewhere else has it.
    public var file: Data?

    public static let loudnessRate = 40.0
    /// Anything below this is silence to a listener.
    static let quiet: UInt8 = 45
    public static let silence = Double(quiet) / 255

    public init(id: String, name: String, kind: String, seconds: Double, tempo: Double? = nil, bar: Double? = nil, key: String? = nil, loudness: Data = Data(), gain: Double = 0, source: String? = nil, credit: String? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.seconds = seconds
        self.tempo = tempo
        self.bar = bar
        self.key = key
        self.loudness = loudness
        self.gain = gain
        self.source = source
        self.credit = credit
    }

    /// What it is called on the shelf.
    public var fileName: String { "\(id).\(kind)" }

    /// How loud it is at a moment, from 0 to 1.
    public func loudness(at second: Double) -> Double {
        let place = second * Self.loudnessRate, index = Int(place.rounded(.down))
        guard second >= 0, index < loudness.count else { return 0 }
        let here = Double(loudness[loudness.startIndex + index]), next = index + 1 < loudness.count ? Double(loudness[loudness.startIndex + index + 1]) : 0
        return (here + (next - here) * (place - Double(index))) / 255
    }

    /// The stretches with something to hear in them, in seconds. Somebody who takes a breath hasn't stopped.
    public var sounding: [ClosedRange<Double>] {
        var stretches: [ClosedRange<Double>] = []
        for (index, level) in loudness.enumerated() where level >= Self.quiet {
            let from = Double(index) / Self.loudnessRate, to = min(Double(index + 1) / Self.loudnessRate, seconds)
            guard from < to else { continue }
            if let last = stretches.last, from - last.upperBound < 0.8 { stretches[stretches.count - 1] = last.lowerBound...to } else { stretches.append(from...to) }
        }
        return stretches.count > 1 ? stretches.filter { $0.upperBound - $0.lowerBound > 0.05 } : stretches
    }
}

/// The kinds of sound files that a song can be written to.
public enum SoundKind: String, CaseIterable, Sendable {
    /// Large, and nothing is lost.
    case wav
    /// Small enough to send it to somebody.
    case m4a
}

// MARK: - What its name says

extension Audio {
    /// Many files say how fast they are, such as “Vocals 124 BPM Am.wav”.
    public static func tempo(in name: String) -> Double? {
        let found = name.firstMatch(of: /(\d{2,3}(?:[.,]\d{1,3})?)[\s_-]*bpm/.ignoresCase()) ?? name.firstMatch(of: /bpm[\s_-]*(\d{2,3}(?:[.,]\d{1,3})?)/.ignoresCase())
        return found.flatMap { Double($0.1.replacing(",", with: ".")) }.flatMap { Song.tempos.contains($0) ? $0 : nil }
    }

    /// And some say what key they are in.
    public static func key(in name: String) -> String? { key(foundIn: name)?.key }

    /// The last word of “Who I Am” is no key.
    private static func key(foundIn name: String) -> (key: String, place: Range<String.Index>)? {
        for found in name.matches(of: /(?:^|[^A-Za-z0-9#♯♭])([A-G])([#♯b♭]?)[\s_-]?(minor|major|min|maj|m)(?![A-Za-z])/) {
            if found.1 == "A", found.3 == "m", name[..<found.1.startIndex].last(where: \.isLetter) == "I" { continue }
            return ("\(found.1)\(found.2.isEmpty ? "" : "#♯".contains(found.2) ? "♯" : "♭") \(found.3.hasPrefix("maj") ? "major" : "minor")", found.range)
        }
        return nil
    }

    /// What to call its track. Nobody wants to read all that is in the name of a file, such as “DRY_Lead_Vocals_124bpm_Am (1)”.
    public var title: String {
        let edges = CharacterSet(charactersIn: " -–.,()[]"), name = name.removingPercentEncoding ?? name
        var text = name.replacing("_", with: " ")
        if !text.contains(" ") { text = text.replacing("-", with: " ") }
        for tempo in [/\d{2,3}(?:[.,]\d{1,3})?[\s-]*bpm(?![A-Za-z])/.ignoresCase(), /\bbpm[\s-]*\d{2,3}(?:[.,]\d{1,3})?/.ignoresCase(), /\(\d+\)$/] { text = text.replacing(tempo, with: " ") }
        if let place = Self.key(foundIn: text)?.place { text.replaceSubrange(place, with: " ") }
        text = text.split(whereSeparator: \.isWhitespace).filter { $0.contains(where: { $0.isLetter || $0.isNumber }) }.joined(separator: " ").trimmingCharacters(in: edges)
        if text.count > 32 {
            let short = text.prefix(32)
            text = short[..<(short.lastIndex(of: " ") ?? short.endIndex)].trimmingCharacters(in: edges)
        }
        return text.isEmpty ? "Audio" : text.prefix(1).uppercased() + text.dropFirst()
    }

    /// How many semitones up or down it has to go to fit in with a song. Nil if nobody knows one of the two keys.
    ///
    /// Best is the key that the song begins in, if its first chord tells, and then one with as many of its tones as possible. Every
    /// semitone costs something, because it takes a little away from any voice.
    public func shift(toKeyOf song: Song) -> Int? {
        guard let parts = key?.split(separator: " "), parts.count == 2, let (tonic, rest) = Pitch.parseTone(parts[0]), rest.isEmpty, let its = Key(of: song)?.tones else { return nil }
        let isMinor = parts[1] == "minor", tones = (isMinor ? [0, 2, 3, 5, 7, 8, 10] : [0, 2, 4, 5, 7, 9, 11]).map { $0 + tonic }, home = song.chords.first?.root
        func fit(_ shift: Int) -> Double {
            let isHome = home.map { $0.isMinor == isMinor && $0.tone == (tonic + shift + 12) % 12 } == true
            return Double(tones.count { its.contains(($0 + shift + 12) % 12) }) + (isHome ? 2 : 0) - Double(abs(shift)) / 4
        }
        return (-6...6).max { fit($0) < fit($1) }
    }

    /// What a file is, from the way it begins. Its name can be wrong, and a link may not end with one.
    public static func kind(of start: Data) -> String? {
        let bytes = Array(start.prefix(12)), text = { (range: Range<Int>) in bytes.count >= range.upperBound ? String(decoding: bytes[range], as: UTF8.self) : "" }
        return switch (text(0..<4), text(8..<12)) {
        case ("RIFF", "WAVE"), ("RF64", "WAVE"): "wav"
        case ("FORM", "AIFF"), ("FORM", "AIFC"): "aiff"
        case ("fLaC", _): "flac"
        case ("OggS", _): "ogg"
        case ("caff", _): "caf"
        case _ where text(4..<8) == "ftyp": "m4a"
        case _ where WebM.isOne(start): "webm"
        case _ where text(0..<3) == "ID3" || bytes.count > 1 && bytes[0] == 0xFF && bytes[1] & 0xE6 == 0xE2: "mp3"
        case _ where bytes.count > 1 && bytes[0] == 0xFF && bytes[1] & 0xF6 == 0xF0: "aac"
        default: nil
        }
    }
}

/// Everything that is said about a file can be corrected later, but it stays the same file.
extension Audio: Hashable {
    public static func == (a: Audio, b: Audio) -> Bool { a.id == b.id && a.name == b.name && a.tempo == b.tempo && a.bar == b.bar && a.key == b.key && a.source == b.source && a.credit == b.credit }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// What a track plays of a sound file, and when.
public struct Clip: Hashable, Codable, Sendable {
    public var audio: Audio.ID
    /// The part of the file that plays, in seconds.
    public var from: Double
    public var to: Double
    /// The beat it begins on, counted from where its section starts.
    public var beat = 0.0
    /// The speed of the file, in beats per minute. It is stretched until it goes as fast as the song. Without one it plays at its own speed.
    public var tempo: Double?
    /// Semitones up or down.
    public var shift = 0.0
    /// It starts again after this many beats. Without a number, that is when the loop is over in which it ended.
    public var every: Double?
    /// It carries on through the sections that follow, until it is over or the track has something else to play.
    public var runsOn = false

    public init(audio: Audio.ID, from: Double = 0, to: Double, beat: Double = 0, tempo: Double? = nil, shift: Double = 0, every: Double? = nil, runsOn: Bool = false) {
        self.audio = audio
        self.from = from
        self.to = to
        self.beat = beat
        self.tempo = tempo
        self.shift = shift
        self.every = every
        self.runsOn = runsOn
    }

    private enum CodingKeys: CodingKey { case audio, from, to, beat, tempo, shift, every, runsOn }

    /// Only what is out of the ordinary is written down, and what is missing is as usual.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        audio = try values.decode(String.self, forKey: .audio)
        from = try values.decodeIfPresent(Double.self, forKey: .from) ?? 0
        to = try values.decode(Double.self, forKey: .to)
        beat = try values.decodeIfPresent(Double.self, forKey: .beat) ?? 0
        tempo = try values.decodeIfPresent(Double.self, forKey: .tempo)
        shift = try values.decodeIfPresent(Double.self, forKey: .shift) ?? 0
        every = try values.decodeIfPresent(Double.self, forKey: .every)
        runsOn = try values.decodeIfPresent(Bool.self, forKey: .runsOn) ?? false
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(audio, forKey: .audio)
        if from != 0 { try values.encode(from, forKey: .from) }
        try values.encode(to, forKey: .to)
        if beat != 0 { try values.encode(beat, forKey: .beat) }
        try values.encodeIfPresent(tempo, forKey: .tempo)
        if shift != 0 { try values.encode(shift, forKey: .shift) }
        try values.encodeIfPresent(every, forKey: .every)
        if runsOn { try values.encode(runsOn, forKey: .runsOn) }
    }

    /// How far up or down it can go. Beyond that, nothing sounds like itself any more.
    public static let shifts = -12.0...12

    /// The same part, for somebody who knows better how fast the file is. If it goes round, just as much of it is heard as before.
    public func counted(at tempo: Double?) -> Clip {
        var clip = self
        clip.tempo = tempo
        if let tempo, let old = self.tempo { clip.every = every.map { max($0 * tempo / old, 1) } }
        return clip
    }

    /// The same, but from another second of the file on. The bars of the file stay on the bars of the song, so it may begin a few
    /// beats later or earlier.
    public func starting(at second: Double) -> Clip {
        var clip = self
        clip.from = second
        guard let tempo else { return clip }
        let bar = Song.beatsPerBar, bars = (beat / bar).rounded(.down) * bar, place = (beat - bars + (second - from) * tempo / 60 + 0.05).truncatingRemainder(dividingBy: bar)
        clip.beat = bars + max(((place < 0 ? place + bar : place) - 0.05) * 10_000, 0).rounded() / 10_000       // or 0 is hardly ever 0
        return clip
    }

    /// How much faster than in the file it plays.
    public func speed(at songTempo: Double) -> Double { tempo.map { songTempo / $0 } ?? 1 }

    /// How many beats it plays for, once.
    public func length(at songTempo: Double) -> Double { max(to - from, 0) * (tempo ?? songTempo) / 60 }

    /// After how many beats it starts again, in a loop of so many beats. One that is a hair too long for the loop still belongs in it.
    public func period(at songTempo: Double, in loop: Double = Song.beats) -> Double {
        every ?? max(((beat + length(at: songTempo) - 0.1) / loop).rounded(.up), 1) * loop
    }

    /// The same sound, whenever and however often it plays.
    public func soundsLike(_ other: Clip) -> Bool {
        audio == other.audio && from == other.from && to == other.to && tempo == other.tempo && shift == other.shift
    }
}

extension Audio {
    /// A link that leads out into the web, and not to something in the person's own house. Agents read a lot of pages, and
    /// not all of those mean well.
    public static func isPublic(_ link: URL) -> Bool {
        guard link.scheme?.lowercased() == "https", link.user == nil, let host = link.host()?.lowercased(), (link.port ?? 443) == 443 else { return false }
        let names = host.split(separator: ".")
        // A number at the end is the address of one machine, and these names only mean something at home.
        guard names.count > 1, let last = names.last, last.allSatisfy({ $0.isLetter || $0 == "-" || $0.isNumber }), last.contains(where: \.isLetter), !last.hasPrefix("0x") else { return false }
        return !["local", "localhost", "localdomain", "internal", "intranet", "lan", "home", "corp", "private", "arpa"].contains(String(last))
    }

    /// The sound files that a web page links to, in the order they come. Agents get to read what a page says, but often not where
    /// its links lead.
    public static func links(in page: String, at address: URL) -> [URL] {
        var links: [URL] = [], before = ""
        for piece in page.split(whereSeparator: { "\"'<>".contains($0) }) {
            // Some are written into a script, where a slash looks like \/ and an & like \u0026.
            let text = piece.replacing("\\/", with: "/").replacing("&amp;", with: "&").replacing("\\u0026", with: "&").trimmingCharacters(in: .whitespacesAndNewlines)
            let isLink = before.hasSuffix("href=") || before.hasSuffix("src=")
            before = text.suffix(8).lowercased()
            for word in isLink ? [text[...]] : text.split(whereSeparator: \.isWhitespace) {
                guard isLink || word.hasPrefix("http://") || word.hasPrefix("https://"), let kind = word.prefix(while: { $0 != "?" && $0 != "#" }).split(separator: ".").last?.lowercased() else { continue }
                guard ["wav", "aif", "aiff", "caf", "flac", "m4a", "mp3", "webm"].contains(kind), let url = URL(string: String(word), relativeTo: address) ?? word.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap({ URL(string: $0, relativeTo: address) }) else { continue }
                // Old pages have old links, and most of those servers have a lock by now.
                guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { continue }
                if parts.scheme == "http" { parts.scheme = "https" }
                if let link = parts.url, isPublic(link), !links.contains(link) { links.append(link) }
            }
        }
        return links
    }
}

extension Clip {
    /// How a file goes along with a song when nobody says otherwise: as fast as the song if its speed is known, with its bars
    /// on the bars of the song, and from the first bar in which there is something to hear.
    public init(_ file: Audio, at songTempo: Double) {
        let sounding = file.sounding, first = sounding.first?.lowerBound ?? 0, last = min((sounding.last?.upperBound ?? file.seconds) + 0.15, file.seconds)
        // An MP3 has a little silence at both ends, which nobody asked for.
        let silence = ["mp3", "aac", "m4a"].contains(file.kind) ? 0.09 : 0
        // A file that nobody knows anything about may still be exactly as long as a few bars of this song.
        let loop = [1.0, 2, 4, 8, 16].lazy.compactMap { bars -> Double? in
            let tempo = bars * 240 / file.seconds, rest = file.seconds - bars * 240 / songTempo
            return rest > 0 && rest < silence ? songTempo : abs(tempo / songTempo - 1) < 0.02 ? tempo : nil
        }.first
        // Nobody can hear whether a song has 70 beats a minute or 140. The one that is closer needs less stretching.
        guard let tempo = file.tempo.flatMap({ [$0 / 2, $0, $0 * 2].min { abs(log2($0 / songTempo)) < abs(log2($1 / songTempo)) } }) ?? loop else {
            self.init(audio: file.id, from: max(first - 0.01, 0), to: last)
            runsOn = length(at: songTempo) > Song.beats
            return
        }
        let bar = 240 / tempo, bars = file.seconds / bar, whole = bars.rounded(), rest = file.seconds - whole * bar
        if (0.5..<16.5).contains(bars), rest > -0.02 * bar, rest < max(0.02 * bar, silence) {
            // It goes round by itself, and its beginning is the beginning of a bar.
            let from = file.bar.flatMap { $0 > 0 && $0 < min(rest, silence) ? $0 : nil } ?? 0
            self.init(audio: file.id, from: from, to: min(from + whole * bar, file.seconds), tempo: tempo)
            if whole < 3 { every = whole * Song.beatsPerBar }
        } else {
            let line = file.bar ?? 0, from = line + ((first - line + 0.03) / bar).rounded(.down) * bar
            // If the bar began before the file did, the song waits for the rest of it.
            self.init(audio: file.id, from: max(from, 0), to: last, beat: max(-from, 0) * tempo / 60, tempo: tempo)
            runsOn = length(at: songTempo) + beat > Song.beats
        }
    }
}
