import Foundation
import FoundationModels

/// Puts the words right that were misheard, while somebody is still talking. The ear only knows what words sound like, but the scribe
/// knows what makes sense in a studio. Apple’s language model does that, on this Mac.
actor Scribe {
    private var draft: Draft
    private let onText: @Sendable (String) -> Void
    /// Nil on a Mac without the model, and in every language but English.
    private let model: SystemLanguageModel?
    /// For the next question. Every question gets a new one: in a long conversation, words that somebody has already changed their mind
    /// about come back. It reads the examples ahead of time, but not while there is a question, because that would take longer then.
    private var session: LanguageModelSession?
    private var work: Task<Void, Never>?
    /// The letters of what it is reading right now.
    private var reading: String?

    /// How long the end of a sentence may take. The words are there by then, so nobody should have to wait long for a few better ones.
    private static let patience = Duration.seconds(1)

    /// One is needed for each sentence, a moment before it starts.
    init(_ language: Locale, _ proof: Proof, onText: @escaping @Sendable (String) -> Void) {
        self.onText = onText
        draft = Draft(proof)
        // Without this, it could take the “kick” for violence.
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        self.model = proof.isEnglish && model.isAvailable && model.supportsLocale(language) ? model : nil
        session = self.model.map(Self.session)
        session?.prewarm()
    }

    /// All that was heard so far.
    func hear(_ words: String) {
        draft.hear(words)
        onText(draft.text)
        if work == nil, model != nil {
            work = Task {
                try? await Task.sleep(for: .milliseconds(50))                 // a few words come right after each other
                await read()
            }
        }
    }

    /// Nothing more comes. Returns all of it, as good as it got. What `isClear` doesn’t have to get any better.
    func finish(unless isClear: @Sendable (String) -> Bool) async -> String {
        let end = ContinuousClock.now + Self.patience
        guard model != nil, !draft.isRead, !isClear(draft.text) else { return stop() }
        // There is no time to read less than all of it.
        if reading != Draft.plain(draft.heard) {
            work?.cancel()
            work = Task { await read() }
        }
        while !draft.isRead, work != nil, .now < end { try? await Task.sleep(for: .milliseconds(10)) }
        return stop()
    }

    private func stop() -> String {
        work?.cancel()
        return draft.text
    }

    /// Goes through it again as long as there is something new.
    private func read() async {
        while let model, !draft.isRead, !Task.isCancelled {
            let words = draft.heard, session = session ?? Self.session(model)
            self.session = nil
            reading = Draft.plain(words)
            guard let answer = try? await session.respond(to: words, options: GenerationOptions(temperature: 0)).content, !Task.isCancelled else { break }
            draft.read(words, as: answer)
            onText(draft.text)
            self.session = Self.session(model)
            self.session?.prewarm()
        }
        if !Task.isCancelled { (work, reading) = (nil, nil) }
    }

    private static func session(_ model: SystemLanguageModel) -> LanguageModelSession { LanguageModelSession(model: model, transcript: briefing) }

    /// What it has to do, and how that looks. Most sentences are right already, so most of these are too.
    private static let briefing = {
        let rules = """
            You proofread what speech recognition wrote down in a music studio. Repeat each sentence word for word. Only change a word if \
            it makes no sense there and another word that sounds the same does. Leave out filler words and words said twice. If they \
            correct themselves, keep the correction. Never shorten, rephrase or answer a sentence.
            """
        let examples = [
            ("Bring in a choir for the last chorus.", "Bring in a choir for the last chorus."),
            ("Can you like make the cards a bit warmer?", "Can you make the chords a bit warmer?"),
            ("I want it to feel like a slow walk home at night.", "I want it to feel like a slow walk home at night."),
            ("The base comes in too late and the streams are too quiet.", "The bass comes in too late and the strings are too quiet."),
            ("Turn up the piano, no wait, the lead synth.", "Turn up the lead synth."),
            ("Add a shaker on every second beat.", "Add a shaker on every second beat."),
            ("Which instrument plays the melody?", "Which instrument plays the melody?"),
            ("Take it down a little after the bridge and keep the claps.", "Take it down a little after the bridge and keep the claps."),
        ]
        return Transcript(entries: [.instructions(.init(segments: [.text(.init(content: rules))], toolDefinitions: []))] + examples.flatMap { heard, meant -> [Transcript.Entry] in
            [.prompt(.init(segments: [.text(.init(content: heard))])), .response(.init(assetIDs: [], segments: [.text(.init(content: meant))]))]
        })
    }()
}
