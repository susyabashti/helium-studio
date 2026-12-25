import Foundation
import HeliumSong

/// A recording that somebody gave along, to have music made from it. It is no part of the song, and an agent listens to it
/// by itself.
public struct Reference: Sendable {
    /// What Helium has found out about it.
    public var file: Audio
    /// Where it is, for a track that plays it as it is.
    public var place: URL
    /// What an agent gets to hear.
    public var recording: Recording
    /// Nobody has listened to it yet, so what the person says is about this.
    public var isNew = true

    public init(_ file: Audio, at place: URL, recording: Recording) {
        self.file = file
        self.place = place
        self.recording = recording
    }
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

        let part = reference.recording.part(from: from, to: min(to, whole)), sound = FileManager.default.temporaryDirectory.appending(path: "Helium-\(UUID().uuidString).wav")
        try part.file.write(to: sound)
        desk.reference?.isNew = false
        let isAll = part.seconds > whole - 0.01
        var answer = ToolAnswer("""
            “\(reference.file.name)” is \(describe(reference.file))
            \(isAll ? "The sound comes with this answer." : "Seconds \(from.short) to \(min(to, whole).short) come with this answer. Call reference_get with from and to for another part.") If you can't hear it, don't guess: tell them that you can't listen to recordings, and that Codex can with GPT-6.3 Astra, and Antigravity too.

            \(remaking)
            If they only want the recording itself in the song, call audio_add with the file \(reference.place.path)
            """)
        answer.sound = sound
        return answer
    }

    /// What it takes for people to know it again.
    private static let remaking = """
        Making music from it:
        - Listen to all of it first. Find the speed, where bar 1 begins, the chord of every bar, the bass, and the melody note by note. \
        What Helium says about speed and key is a guess, so trust your ears.
        - People want to know it again. Unless they ask for something else, keep its melody, chords, key and shape, and change the \
        instruments, the speed and the feel the way they said.
        - 4 bars are a section. A longer recording takes more than one, in the same order. Put notes on the beat, even if they \
        weren't played that way.
        - For a piece of its own, start with session_new. If they want it in the song that is open, fit it to that song's speed and key.
        """

    /// For whoever reads the song.
    @MainActor
    static func mention(of reference: Reference) -> String {
        let name = "“\(reference.file.name)”, \(reference.recording.seconds.short) seconds long"
        return reference.isNew
            ? "They have just given you a recording to make music from: \(name). What they say is about it. Call reference_get to listen to it before you do anything else."
            : "Earlier they gave you a recording: \(name). reference_get plays it to you again."
    }
}
