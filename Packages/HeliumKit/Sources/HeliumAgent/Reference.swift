import Foundation
import HeliumSong

/// A recording that somebody gave along, to have music made from it. It is no part of the song, and an agent listens to it
/// by itself.
public struct Reference: Sendable {
    /// What Helium has found out about it.
    public var file: Audio
    /// Where it is, in its full quality.
    public var place: URL
    /// What an agent gets to hear.
    public var recording: Recording
    /// Nobody has listened to it yet, so what the person says is about this.
    public var isNew = true
    /// It goes to the agent together with what they say. Some take sound only that way, and not from a tool.
    public var isAlong = false

    public init(_ file: Audio, at place: URL, recording: Recording) {
        self.file = file
        self.place = place
        self.recording = recording
    }
}

/// A recording on its way to an agent, together with a sentence.
public struct GivenRecording: Sendable {
    /// What to know about it.
    public var words: String
    public var sound: Recording
    /// The sentence is about it.
    public var isNew: Bool

    public init(words: String, sound: Recording, isNew: Bool) { (self.words, self.sound, self.isNew) = (words, sound, isNew) }
}

extension Tools {
    /// Agents take only so much at once. The rest is there when they ask for it.
    static let longestPart = 240.0

    @MainActor
    static func referenceGet(_ arguments: Arguments, _ desk: any Desk) throws -> ToolAnswer {
        guard let reference = desk.reference else { throw Refusal("They haven't given you a recording. They can drop a sound file on Helium, and then say what to make of it.") }
        let whole = reference.recording.seconds, from = try arguments.number("from", in: 0...3600) ?? 0, to = try arguments.number("to", in: 0...3600) ?? min(from + longestPart, whole)
        guard from < whole else { throw Refusal("The recording is only \(whole.short) seconds long, so nothing begins at \(from.plain).") }
        guard from < to else { throw Refusal("from should be less than to.") }

        let part = reference.recording.part(from: from, to: min(to, whole)), isAll = part.seconds > whole - 0.01, sound = FileManager.default.temporaryDirectory.appending(path: "Helium-\(UUID().uuidString).wav")
        try part.file.write(to: sound)
        desk.reference?.isNew = false
        let sent = isAll ? "The sound comes with this answer." : "Seconds \(from.short) to \(min(to, whole).short) come with this answer. Call reference_get with from and to for another part."
        var answer = ToolAnswer(about(reference, sent: """
            \(sent) If you got none, go by the one in their message. If there is none either, don't guess: tell them that you can't \
            listen to recordings, and that inside Helium, Codex can with GPT-6.3 Astra, and Antigravity too.
            """))
        answer.sound = sound
        return answer
    }

    /// The recording, for an agent that gets it together with the message. Nil if there is none, or if this agent asks for it.
    @MainActor
    public static func handOver(_ desk: any Desk) -> GivenRecording? {
        guard let reference = desk.reference, reference.isAlong else { return nil }
        desk.reference?.isNew = false
        let part = reference.recording.part(from: 0, to: longestPart), isAll = part.seconds > reference.recording.seconds - 0.01
        let sent = isAll ? "The sound comes next." : "Its first \(longestPart.plain) seconds come next. You can't hear the rest, so tell them where you stopped."
        let words = reference.isNew ? about(reference, sent: sent + " Work it out by ear: there is no file to open and no command to run.") : """
            “\(reference.file.name)” is \(describe(reference.file))
            \(sent) They gave it to you earlier, and it is here in case they talk about it now.
            """
        return GivenRecording(words: words, sound: part, isNew: reference.isNew)
    }

    private static func about(_ reference: Reference, sent: String) -> String {
        """
        “\(reference.file.name)” is \(describe(reference.file))
        \(sent)

        \(remaking)
        If they only want the recording itself in the song, call audio_add with file set to recording.
        """
    }

    /// What it takes for people to know it again.
    private static let remaking = """
        Making music from it:
        - Listen to all of it first. Find the chord of every bar, the bass, and the melody note by note. The key that Helium names is \
        a guess, so trust your ears.
        - If Helium names a speed and where a bar begins, it has measured them. Keep to that, or to twice or half the speed if it \
        counts better. Never bend the speed to make the recording fit, and never make it shorter: count its bars, and give the \
        song as many. Each part of it is a section, with the bars it needs. Leave out less than a bar that is left over at the end.
        - Put every note on a beat or a simple part of one, such as 0.5 or 0.25, even if it wasn't played that way. If many don't \
        fit there, the speed is wrong.
        - People want to know it again. Unless they ask for something else, keep its melody, chords, key and shape, and change the \
        instruments, the speed and the feel the way they said. Slower is only a lower bpm, with the notes on the same beats.
        - Tell Helium the chords with chords_set, too, so that whatever is added later fits.
        - For a piece of its own, start with session_new. If they want it in the song that is open, fit it to that song's speed and key.
        """

    /// For whoever reads the song.
    @MainActor
    static func mention(of reference: Reference) -> String {
        let name = "“\(reference.file.name)”, \(reference.recording.seconds.short) seconds long"
        return reference.isNew
            ? "They have just given you a recording to make music from: \(name). What they say is about it. \(reference.isAlong ? "Listen to it" : "Call reference_get to listen to it") before you do anything else."
            : "Earlier they gave you a recording: \(name). \(reference.isAlong ? "It came with their message." : "reference_get plays it to you again.")"
    }
}
