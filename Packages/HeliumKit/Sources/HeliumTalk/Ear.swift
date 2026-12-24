import AVFAudio
import CoreMedia
import Speech
import Synchronization
import os

/// Listens to the person and turns what they say into words. All of it happens on this Mac.
///
/// macOS has two ways to understand speech. The one for dictation shows words about twice as often as
/// `SpeechTranscriber`, understands more of them while music plays, and can be told which words to expect.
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
        self.skill = skill
        hasSkill.store(true, ordering: .relaxed)
        return skill
    }

    private static func learn() async throws -> Skill {
        let language = try await language(), transcriber = transcriber(language)
        // Asked this way round, because the inventory only counts what an app has reserved for itself.
        if await !DictationTranscriber.installedLocales.contains(where: { $0.identifier(.bcp47) == language.identifier(.bcp47) }) {
            try await AssetInventory.assetInstallationRequest(supporting: [transcriber])?.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { throw Failure.noSpeech }
        let analyzer = analyzer(transcriber)
        try await analyzer.prepareToAnalyze(in: format)
        await analyzer.cancelAndFinishNow()
        return Skill(language: language, format: format)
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

    private static func transcriber(_ language: Locale) -> DictationTranscriber {
        DictationTranscriber(locale: language, contentHints: [.shortForm], transcriptionOptions: [], reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: [])
    }

    private static func analyzer(_ transcriber: DictationTranscriber) -> SpeechAnalyzer {
        SpeechAnalyzer(modules: [transcriber], options: .init(priority: .userInitiated, modelRetention: .processLifetime))
    }

    // MARK: - Listening

    /// How long things take, but never what is said. See it with `log stream --level debug --predicate 'subsystem == "HeliumStudio"'`.
    private static let log = Logger(subsystem: "HeliumStudio", category: "voice")

    /// Listens to one sentence and returns it. `onWords` gets all of it so far, each time there is more. `expecting`
    /// are words that are likely to be in it, and that people don't use elsewhere.
    public func hear(until end: End, expecting: [String] = [], onWords: @escaping @Sendable (String) -> Void) async throws -> String {
        let (sound, tap) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let begin = ContinuousClock.now, skill = try await learn(), quiet = Quiet(), level = level
        defer { level.value = 0 }

        // A little silence before and after. Without it, the first word can get lost and the last one cut short.
        @Sendable func rest(_ seconds: Double) {
            if let nothing = AVAudioPCMBuffer(silence: seconds, format: skill.format) { tap.yield(AnalyzerInput(buffer: nothing)) }
        }
        rest(0.5)
        let recorder = Recorder(source, format: skill.format) { buffer, _ in
            let loudness = buffer.loudness
            level.hear(loudness)
            if quiet.hear(loudness, for: buffer.seconds) { Self.log.debug("The first sound came after \(begin.milliseconds) ms") }
            tap.yield(AnalyzerInput(buffer: buffer))
        }
        let transcriber = Self.transcriber(skill.language), analyzer = Self.analyzer(transcriber), context = AnalysisContext()
        context.contextualStrings[.general] = expecting
        try await analyzer.setContext(context)

        return try await withTaskCancellationHandler {
            async let started: Void = recorder.start()
            async let isOver: Void = {
                while !Task.isCancelled, !recorder.isOver, !end.isReached(quiet.isOver) { try? await Task.sleep(for: .milliseconds(20)) }
                try? await Task.sleep(for: .milliseconds(180))                // people let go of the key on their last word
                recorder.stop()
                rest(0.3)
                tap.finish()
            }()
            async let words = {
                var settled = "", all = ""
                for try await result in transcriber.results {
                    let text = String(result.text.characters), whole = settled.isEmpty || settled.hasSuffix(" ") || text.hasPrefix(" ") ? settled + text : settled + " " + text
                    if result.isFinal { settled = whole }
                    let new = Phrases.corrected(whole.trimmingCharacters(in: .whitespacesAndNewlines))
                    guard new != all else { continue }
                    if all.isEmpty { Self.log.debug("The first words came after \(begin.milliseconds) ms") }
                    let isMore = new.lowercased() != all.lowercased()         // “Drums” can become “drums” much later
                    all = new
                    if isMore { quiet.hearWords(isOpen: Phrases.isOpen(new)) }
                    onWords(all)
                }
                return all
            }()

            do {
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
            let sentence = try await words
            Self.log.debug("The sentence was there after \(begin.milliseconds) ms")
            return sentence
        } onCancel: {
            tap.finish()
        }
    }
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

/// `Silence`, shared by the thread that hears and the one that waits.
private final class Quiet: Sendable {
    private let state = Mutex((silence: Silence(), hasSound: false))

    /// Whether this was the first sound.
    func hear(_ loudness: Double, for seconds: Double) -> Bool {
        state.withLock {
            $0.silence.hear(loudness, for: seconds)
            let isFirst = !$0.hasSound
            $0.hasSound = true
            return isFirst
        }
    }

    func hearWords(isOpen: Bool) { state.withLock { $0.silence.hearWords(isOpen: isOpen) } }
    var isOver: Bool { state.withLock { $0.silence.isOver } }
}

extension ContinuousClock.Instant {
    fileprivate var milliseconds: Int { Int(duration(to: .now) / .milliseconds(1)) }
}

extension Ear.End {
    fileprivate func isReached(_ isQuiet: Bool) -> Bool {
        switch self {
        case .when(let isOver): isOver()
        case .quiet(let isOver): isQuiet || isOver()
        }
    }
}
