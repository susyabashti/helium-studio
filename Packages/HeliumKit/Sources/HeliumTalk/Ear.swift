import AVFAudio
import CoreMedia
import Speech
import Synchronization
import os

/// Listens to the person and turns what they say into words. All of it happens on this Mac.
public actor Ear {
    public enum Source: Sendable {
        case microphone
        /// A recording that stands in for the microphone, at the speed it was made.
        case file(URL)
    }

    /// When a sentence is over.
    public enum End: Sendable {
        /// When this says so, such as when a key is let go.
        case when(@Sendable () -> Bool)
        /// When the person has been quiet for a moment, or when this says so.
        case quiet(or: @Sendable () -> Bool)
    }

    public enum Failure: LocalizedError, Equatable {
        case notAllowed, noMicrophone, noSpeech

        public var errorDescription: String? {
            switch self {
            case .notAllowed: "Helium may not use the microphone yet."
            case .noMicrophone: "This Mac has no microphone right now."
            case .noSpeech: "Speech recognition is not available on this Mac."
            }
        }
    }

    /// How loud the person is.
    public nonisolated let level = Level()
    private let source: Source

    public init(_ source: Source = .microphone) { self.source = source }

    /// Whether it may listen. Nil means that nobody has been asked yet.
    public nonisolated var isAllowed: Bool? {
        guard case .microphone = source else { return true }
        return Recorder.isAllowed
    }

    /// Has macOS ask the person, the first time.
    public nonisolated func askToListen() async -> Bool {
        if let isAllowed { return isAllowed }
        return await Recorder.askToListen()
    }

    // MARK: - Getting ready

    private struct Skill {
        var language: Locale
        var format: AVAudioFormat
        var isFluent: Bool
    }

    /// macOS has two ways to understand speech. `SpeechTranscriber` makes far fewer mistakes, above all while music plays.
    /// `DictationTranscriber` knows more languages, and stands in for it until macOS has fetched it.
    private enum Listener {
        case speech(SpeechTranscriber), dictation(DictationTranscriber)

        init(_ language: Locale, isFluent: Bool) {
            // It would speak up only every four seconds without its fast results. They cost it one or two words in a hundred.
            self = isFluent ? .speech(SpeechTranscriber(locale: language, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults, .alternativeTranscriptions], attributeOptions: []))
                : .dictation(DictationTranscriber(locale: language, contentHints: [.shortForm], transcriptionOptions: [], reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: []))
        }

        var module: any SpeechModule {
            switch self {
            case .speech(let transcriber): transcriber
            case .dictation(let transcriber): transcriber
            }
        }

        var analyzer: SpeechAnalyzer { SpeechAnalyzer(modules: [module], options: .init(priority: .userInitiated, modelRetention: .processLifetime)) }

        /// `onWords` gets all of it so far, each time that changes. Returns all of it in the end.
        func listen(with proof: Proof, onWords: @Sendable (String) async -> Void) async throws -> String {
            var script = Script()
            switch self {
            case .speech(let transcriber):
                for try await part in transcriber.results where script.hear(proof.best(of: part.alternatives.map { String($0.characters) }), isFinal: part.isFinal) { await onWords(script.text) }
            case .dictation(let transcriber):
                for try await part in transcriber.results where script.hear(String(part.text.characters), isFinal: part.isFinal) { await onWords(script.text) }
            }
            if !script.text.isEmpty { await onWords(script.text) }
            return script.text
        }
    }

    private var skill: Skill?
    private var learning: Task<Skill, any Error>?

    /// Loads what it needs to understand speech, and has macOS fetch it if it isn't there yet. The microphone stays off.
    public func getReady() async throws { _ = try await learn() }

    /// It can listen at once.
    public nonisolated var isReady: Bool { hasSkill.load(ordering: .relaxed) }
    private nonisolated let hasSkill = Atomic(false)

    private func learn() async throws -> Skill {
        if let skill { return skill }
        let task = learning ?? Task { try await Self.learn() }
        learning = task
        defer { learning = nil }
        let skill = try await task.value
        guard self.skill == nil else { return skill }
        self.skill = skill
        hasSkill.store(true, ordering: .relaxed)
        // It takes a while to fetch the better one, and nobody should have to wait for it.
        if !skill.isFluent { Task { if let better = try? await Self.learn(skill.language, fluently: true) { self.skill = better } } }
        return skill
    }

    private static func learn() async throws -> Skill {
        let language = try await language()
        // macOS wants to know which language an app needs, also when it is on this Mac already.
        _ = try? await AssetInventory.reserve(locale: language)
        return try await learn(language, fluently: SpeechTranscriber.installedLocales.has(language))
    }

    private static func learn(_ language: Locale, fluently: Bool) async throws -> Skill {
        if fluently, await !SpeechTranscriber.supportedLocales.has(language) { throw Failure.noSpeech }
        let listener = Listener(language, isFluent: fluently)
        // Asked this way round, because the inventory only counts what an app has reserved for itself.
        if await !(fluently ? SpeechTranscriber.installedLocales : DictationTranscriber.installedLocales).has(language) {
            try await AssetInventory.assetInstallationRequest(supporting: [listener.module])?.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [listener.module]) else { throw Failure.noSpeech }
        let analyzer = listener.analyzer
        try await analyzer.prepareToAnalyze(in: format)
        await analyzer.cancelAndFinishNow()
        return Skill(language: language, format: format, isFluent: fluently)
    }

    /// The first of the person's languages that macOS understands. Where it knows the language but not the way it is
    /// spoken in their country, English means American English, which it was trained on most.
    private static func language() async throws -> Locale {
        let known = await DictationTranscriber.supportedLocales
        guard !known.isEmpty else { throw Failure.noSpeech }
        for name in Locale.preferredLanguages {
            let wanted = Locale(identifier: name)
            if let same = known.first(where: { $0.identifier(.bcp47) == wanted.identifier(.bcp47) }) { return same }
            if wanted.language.languageCode == .english { break }
            if let near = await DictationTranscriber.supportedLocale(equivalentTo: wanted) { return near }
        }
        return Locale(identifier: "en-US")
    }

    // MARK: - Listening

    /// Listens to one sentence and returns it. `onWords` gets all of it so far, each time there is more or it reads better.
    /// `expecting` are words that are likely to be in it, and that people don't use elsewhere. A sentence that `isClear` as it was
    /// heard doesn't wait to be tidied up.
    public func hear(
        until end: End, expecting: [String] = [], keepingVoice: Bool = false, isClear: @escaping @Sendable (String) -> Bool = { _ in false }, onWords: @escaping @Sendable (String) -> Void
    ) async throws -> Sentence {
        let (sound, tap) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let hearing = Hearing(), skill = try await learn(), level = level, memo = keepingVoice ? Memo() : nil
        defer { level.value = 0 }

        // A little silence before and after. Without it, the first word can get lost and the last one cut short.
        @Sendable func rest(_ seconds: Double) {
            if let nothing = AVAudioPCMBuffer(silence: seconds, format: skill.format) { tap.yield(AnalyzerInput(buffer: nothing)) }
        }
        rest(0.5)
        let recorder = Recorder(source, format: skill.format) { buffer, _ in
            let loudness = buffer.loudness
            level.hear(loudness)
            memo?.add(buffer.samples, rate: buffer.format.sampleRate)
            hearing.hear(loudness, for: buffer.seconds)
            tap.yield(AnalyzerInput(buffer: buffer))
        }

        return try await withTaskCancellationHandler {
            // People speak as soon as they hold the key, so the microphone comes first. The rest catches up with it.
            async let started: Void = recorder.start()
            async let isOver: Void = {
                while !Task.isCancelled, !recorder.isOver, !end.isReached(hearing.isOver) { try? await Task.sleep(for: .milliseconds(20)) }
                try? await Task.sleep(for: .milliseconds(180))                // people let go of the key on their last word
                recorder.stop()
                hearing.reach(.end)
                rest(0.3)
                tap.finish()
            }()
            let listener = Listener(skill.language, isFluent: skill.isFluent), analyzer = listener.analyzer
            let proof = Proof(names: expecting, isEnglish: skill.language.language.languageCode == .english), scribe = Scribe(skill.language, proof, onText: onWords)
            async let words = listener.listen(with: proof) {
                hearing.hear($0)
                await scribe.hear($0)
            }

            do {
                if case .dictation = listener {
                    let context = AnalysisContext()
                    context.contextualStrings[.general] = expecting
                    try await analyzer.setContext(context)
                }
                try await started
                if let last = try await analyzer.analyzeSequence(sound) {
                    try await analyzer.finalizeAndFinish(through: last)
                } else {
                    await analyzer.cancelAndFinishNow()
                }
            } catch {
                recorder.stop()
                tap.finish()
                await analyzer.cancelAndFinishNow()
                throw error
            }
            await isOver
            let heard = try await words
            hearing.reach(.all)
            let text = await scribe.finish(unless: isClear)
            hearing.reach(.sentence)
            Self.log.notice("\(hearing.story, privacy: .public)")
            return Sentence(text, heard: heard, voice: memo?.recording)
        } onCancel: {
            tap.finish()
        }
    }

    /// How it went, but never what was said. macOS keeps this for a few days, in case somebody wonders why they were misheard. See
    /// it with `log show --last 1d --predicate 'subsystem == "HeliumStudio"'`.
    private static let log = Logger(subsystem: "HeliumStudio", category: "voice")
}

extension Ear {
    // MARK: - Humming and singing

    /// Follows a voice that hums or sings, until `isOver` says so. `onReading` gets a reading a hundred times a second, with the
    /// time it is from, in seconds on the clock of `CACurrentMediaTime`. The sound itself goes on `tape`, if there is one. A
    /// recording that stands in for the microphone starts at `time`.
    public nonisolated func follow(from time: Double, onto tape: Tape? = nil, until isOver: @escaping @Sendable () -> Bool, onReading: @escaping @Sendable (_ time: Double, _ pitch: Double?, _ loudness: Double) -> Void) async throws {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: tape == nil ? PitchFinder.rate : Tape.rate, channels: 1, interleaved: false) else { return }
        let level = level, pitch = Pitch(PitchFinder(rate: PitchFinder.rate))
        defer { level.value = 0 }
        let recorder = Recorder(source, format: format) { buffer, end in
            guard let samples = buffer.floatChannelData?[0] else { return }
            level.hear(buffer.loudness)
            var sound = Array(UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength)))
            if let tape { sound = tape.record(sound, until: end) }
            let (readings, heard) = pitch.finder.withLock { ($0.hear(sound), $0.heard) }
            for reading in readings { onReading(end - heard + reading.seconds, reading.pitch, reading.loudness) }
        }
        try await recorder.start(at: time)
        while !Task.isCancelled, !isOver() { try? await Task.sleep(for: .milliseconds(20)) }
        recorder.stop()
    }

    private final class Pitch: Sendable {
        let finder: Mutex<PitchFinder>
        init(_ finder: PitchFinder) { self.finder = Mutex(finder) }
    }
}

extension [Locale] {
    /// The same language and country, however they are written.
    fileprivate func has(_ other: Locale) -> Bool { contains { $0.identifier(.bcp47) == other.identifier(.bcp47) } }
}

extension Ear.End {
    fileprivate func isReached(_ isQuiet: Bool) -> Bool {
        switch self {
        case .when(let isOver): isOver()
        case .quiet(let isOver): isQuiet || isOver()
        }
    }
}
