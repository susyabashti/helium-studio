import Foundation
import HeliumAgent
import HeliumSong
import HeliumStage
import HeliumTalk
import Observation

/// What the person says, and who answers with music.
@MainActor @Observable
final class Conversation {
    private let studio: Studio

    init(with studio: Studio) {
        self.studio = studio
        singalong = Singalong(in: studio, with: ear)
        let settings = Studio.settings
        musician = Musician.all.first { $0.id == settings.string(forKey: "musician") }
        hasTalked = settings.bool(forKey: "hasTalked")
        listenForAgents()
        // Both take a moment, and nobody should have to wait for them in the middle of a song.
        if ear.isAllowed == true { Task { try? await ear.getReady() } }
        if let musician { getReady(musician) }
        for (key, start) in [("talkOnLaunch", { self.talk(untilQuiet: true) }), ("humOnLaunch", { self.hum() }), ("singOnLaunch", { self.sing() })] where UserDefaults.standard.bool(forKey: key) {
            Task {
                try? await Task.sleep(for: .seconds(2))
                start()
            }
        }
        if let place = UserDefaults.standard.string(forKey: "dropOnLaunch") { attach(URL(filePath: place)) }
    }

    // MARK: - What to show

    /// What is being said, as far as it is understood.
    private(set) var words = ""
    private(set) var isListening = false
    /// Takes the place of the caption for as long as it matters.
    private(set) var notice: String?
    /// The track the agent has its hands on.
    private var lane: Lane?

    var attention: StageInput.Attention { isListening ? .voice : singalong.isOn ? .hum : isWorking ? .agent(lane) : .music }
    /// There is a field to write in, for a room that is too loud or too quiet to talk.
    private(set) var isTyping = false
    /// Nothing is going on, so the controls may step aside.
    var isQuiet: Bool { !isListening && !singalong.isOn && notice == nil && attachment == nil }
    /// The agent is working on something the person said.
    var isWorking: Bool { request != nil }

    private var noticeEnd: Task<Void, Never>?

    /// Shows a notice, for good or for as long as it takes to read it.
    private func show(_ text: String?, briefly: Bool = false) {
        noticeEnd?.cancel()
        notice = text
        guard briefly, let text else { return }
        noticeEnd = Task {
            try? await Task.sleep(for: .seconds(2.5 + Double(text.count) * 0.05))
            if !Task.isCancelled { notice = nil }
        }
    }

    // MARK: - A recording to go with what is said

    /// A sound file that somebody dropped. It goes along with the next thing they say.
    struct Attachment: Identifiable {
        let id = UUID()
        let name: String
        /// Known once somebody has looked into the file.
        var seconds: Double?
        /// Nil if the song was only missing it.
        let reading: Task<Reference?, any Error>
    }

    private(set) var attachment: Attachment?

    func attach(_ place: URL) {
        detach()
        let attachment = Attachment(name: place.deletingPathExtension().lastPathComponent, reading: Task { [studio] in try await studio.refer(to: place) })
        self.attachment = attachment
        if !isWorking { show(nil) }
        Task {
            do {
                let reference = try await attachment.reading.value
                guard self.attachment?.id == attachment.id else { return }
                if let reference {
                    // The agent may still be listening to the last one.
                    if !isWorking { studio.reference = reference }
                    self.attachment?.seconds = reference.file.seconds
                } else {
                    self.attachment = nil
                }
            } catch {
                guard self.attachment?.id == attachment.id else { return }
                self.attachment = nil
                show(error.localizedDescription, briefly: true)
            }
        }
    }

    /// They don't want it after all.
    func detach() {
        guard let attachment else { return }
        attachment.reading.cancel()
        self.attachment = nil
        studio.reference = nil
    }

    // MARK: - Talking

    /// The person has talked to Helium before, so they know how.
    private(set) var hasTalked: Bool

    let ear = Ear(UserDefaults.standard.string(forKey: "microphone").map { .file(URL(filePath: $0)) } ?? .microphone)
    private var listening: (task: Task<Void, Never>, isDone: Flag)?

    /// Who makes sense of a voice. This Mac listens in any case, for the words on the stage and for short commands.
    enum Dictation: String { case mac, agent }

    /// Remembered between launches. An agent only gets to hear somebody who wants it to, because their voice leaves the Mac then.
    var dictation = Studio.settings.string(forKey: "dictation").flatMap(Dictation.init) ?? .mac {
        didSet { Studio.settings.set(dictation.rawValue, forKey: "dictation") }
    }

    /// Whether the chosen agent can listen to a voice. Nil until it has started and said so.
    var canAgentHear: Bool? { musician.flatMap { hearing[$0.id] } }
    private var hearing: [Musician.ID: Bool] = [:]

    /// Listens until `stopTalking`, or until the person has been quiet for a moment.
    func talk(untilQuiet: Bool = false) {
        guard listening == nil, !singalong.isOn else { return }
        guard ear.isAllowed == true, ear.isReady else { return getReadyToListen() }

        let isDone = Flag(), session = studio.session, turn = studio.turn, isAboutRecording = attachment != nil
        isTyping = false
        words = ""
        isListening = true
        show(nil)
        studio.stepBack(true)
        listening = (Task {
            do {
                let end: Ear.End = untilQuiet ? .quiet { isDone.isSet } : .when { isDone.isSet }
                let sentence = try await ear.hear(until: end, expecting: Phrases.expected(in: session.form), keepingVoice: dictation == .agent) {
                    Self.order(for: $0, in: session, turn: turn, isAboutRecording: isAboutRecording) != nil
                } onWords: { words in
                    Task { @MainActor in if self.listening?.isDone === isDone { self.words = words } }
                }
                guard !isDone.isDropped else { return }
                studio.stepBack(false)
                words = sentence.text
                if sentence.text.isEmpty {
                    endListening(isDone)
                    show("Didn’t catch that", briefly: true)
                } else {
                    say(sentence)
                    try? await Task.sleep(for: .milliseconds(300))            // to see it was understood
                    endListening(isDone)
                }
            } catch {
                guard !isDone.isDropped else { return }
                endListening(isDone)
                show(error.localizedDescription, briefly: true)
            }
        }, isDone)
    }

    static let invitation = "Hold Space and say what to play"

    /// The first time, macOS asks the person, and may have to fetch their language.
    private func getReadyToListen() {
        guard notice == nil || notice == Self.invitation else { return }
        Task {
            guard await ear.askToListen() else { return show("Allow the microphone in System Settings", briefly: true) }
            show("Getting ready to listen")
            do {
                try await ear.getReady()
                show(Self.invitation, briefly: true)
            } catch {
                show(error.localizedDescription, briefly: true)
            }
        }
    }

    func stopTalking() { listening?.isDone.set() }

    /// Forgets what is being said.
    func dropWords() {
        guard let (task, isDone) = listening else { return }
        isDone.drop()
        task.cancel()
        endListening(isDone)
    }

    /// Opens the field to write in, or closes it. Nobody listens meanwhile.
    func type(_ isTyping: Bool) {
        if isTyping { dropWords() }
        self.isTyping = isTyping
    }

    private func endListening(_ isDone: Flag) {
        guard listening?.isDone === isDone else { return }
        listening = nil
        isListening = false
        studio.stepBack(false)
    }

    // MARK: - Humming and singing

    let singalong: Singalong

    /// Counts the person in and turns what they hum into a track.
    func hum(for track: String? = nil) { sing { try await $0.hum(for: track) } }

    /// Counts the person in and records them.
    func sing(on track: String? = nil, isAnother: Bool = false) { sing { try await $0.sing(on: track, isAnother: isAnother) } }

    /// For a button: starts it, or ends it early.
    func toggle(_ kind: Singalong.Kind) {
        guard !singalong.isOn else { return singalong.finish() }
        switch kind { case .hum: hum(); case .sing: sing() }
    }

    private func sing(_ song: @escaping (Singalong) async throws -> Step) {
        dropWords()
        isTyping = false
        Task {
            do { _ = try await song(singalong) } catch Singalong.Failure.dropped {} catch { show(error.localizedDescription, briefly: true) }
        }
    }

    // MARK: - What was said

    /// With a recording, "make it slower" is about that, and not about the song. Only the music and the stage can still be told what to do.
    private nonisolated static func order(for sentence: String, in session: Session, turn: Int, isAboutRecording: Bool) -> Phrases.Order? {
        let order = Phrases.order(for: sentence, in: session, turn: turn)
        guard isAboutRecording, let order else { return order }
        return switch order {
        case .neverMind, .use(tool: "playback_set", _), .use(tool: "stage_set", _): order
        default: nil
        }
    }

    /// Said, or typed. Short commands are carried out at once, and everything else is for the agent.
    func say(_ sentence: Sentence) {
        guard !sentence.text.isEmpty else { return }
        if !hasTalked {
            hasTalked = true
            Studio.settings.set(true, forKey: "hasTalked")
        }
        let order = Self.order(for: sentence.text, in: studio.session, turn: studio.turn, isAboutRecording: attachment != nil)
        Request.$current.withValue(Request(sentence.text)) { carryOut(order, for: sentence) }
    }

    private func carryOut(_ order: Phrases.Order?, for sentence: Sentence) {
        switch order {
        case .neverMind:
            detach()
            stopWorking()
        case .hum(let track):
            hum(for: track)
        case .sing(let track, let isAnother):
            sing(on: track, isAnother: isAnother)
        case .nothingToDo(let why):
            show(why, briefly: true)
        case .use(let tool, let arguments):
            let answer = Tools.run(ToolCall(tool: tool, arguments), on: studio)
            if answer.isError, tool == "stage_set" {
                show("Connect a projector first", briefly: true)
            } else if answer.isError {
                hand(over: sentence)
            }
        case nil:
            hand(over: sentence)
        }
    }

    // MARK: - The agent that Helium starts

    /// The one the person chose.
    private(set) var musician: Musician?
    enum Readiness {
        case working, ready
        case blocked(any Error)
    }

    private(set) var readiness: [Musician.ID: Readiness] = [:]
    /// Somebody has to be chosen before the music can go on.
    var isChoosing = false

    private var workshop: Task<Workshop, Never>?
    private var partner: Task<Partner, any Error>?
    /// What the agent is working on, and what comes after it.
    private var request: Request?
    /// The last step before the agent went to work on it.
    private var lastStep = 0
    private var queue: [Errand] = []
    private var work: Task<Void, Never>?

    private struct Errand {
        var sentence: Sentence
        /// The recording it is about.
        var attachment: Attachment?
        var isSecondTry = false
    }

    /// Which agents are on this Mac.
    func findMusicians() async -> [Musician] {
        let workshop = await openWorkshop()
        return Musician.all.filter(workshop.has)
    }

    func choose(_ musician: Musician) {
        if self.musician != musician {
            leave()
            self.musician = musician
            Studio.settings.set(musician.id, forKey: "musician")
        }
        getReady(musician)
    }

    /// What the agent leaves to the person, such as its model. Empty until it has started.
    private(set) var choices: [Choice] = []
    /// Why it didn't take the last choice.
    private(set) var refusal: String?

    /// Counts from the next sentence on, and is remembered for this agent.
    func choose(_ option: Choice.Option.ID, for kind: Choice.Kind) {
        guard let musician, let partner, let index = choices.firstIndex(where: { $0.kind == kind }) else { return }
        choices[index].chosen = option                                       // it takes a moment, and is hardly ever refused
        refusal = nil
        Task {
            do {
                try await partner.value.choose(option, for: kind)
                Self.remember(option, for: kind, of: musician)
            } catch {
                guard self.partner == partner else { return }
                if let now = try? await partner.value.choices { choices = now }
                refusal = error.localizedDescription
            }
        }
    }

    private static func wishes(for musician: Musician) -> [Choice.Kind: Choice.Option.ID] {
        let all = Studio.settings.dictionary(forKey: "choices") as? [String: [String: String]]
        return Dictionary(uniqueKeysWithValues: (all?[musician.id] ?? [:]).compactMap { entry in Choice.Kind(rawValue: entry.key).map { ($0, entry.value) } })
    }

    private static func remember(_ option: Choice.Option.ID, for kind: Choice.Kind, of musician: Musician) {
        var all = Studio.settings.dictionary(forKey: "choices") as? [String: [String: String]] ?? [:]
        all[musician.id, default: [:]][kind.rawValue] = option
        Studio.settings.set(all, forKey: "choices")
    }

    /// Starts the agent, so that it is there by the time somebody speaks.
    private func getReady(_ musician: Musician) {
        guard partner == nil else { return playNext() }
        readiness[musician.id] = .working
        let starting = Task(priority: .userInitiated) { try await start(musician) }
        partner = starting
        Task {
            do {
                let canHear = try await starting.value.canHear
                guard partner == starting else { return }
                readiness[musician.id] = .ready
                hearing[musician.id] = canHear
                Studio.settings.set(true, forKey: "hasMetAgent")
                if !queue.isEmpty { isChoosing = false }
                playNext()
            } catch {
                guard partner == starting else { return }
                partner = nil
                readiness[musician.id] = .blocked(error)
                workshop = nil                                               // whatever is missing may be there next time
                if !queue.isEmpty { needSomebody() }
            }
        }
    }

    private func start(_ musician: Musician) async throws -> Partner {
        let command = try await openWorkshop().prepare(musician)
        let home = ProcessInfo.processInfo.environment["HELIUM_HOME"].map { ["HELIUM_HOME": $0] } ?? [:]
        let partner = try Partner(command, tools: .init(helper: Agent.helper, environment: home), folder: Songbook.home.appending(path: "Agents/Stage"), wishes: Self.wishes(for: musician)) { [weak self] event in
            Task { @MainActor in self?.follow(event, of: musician) }
        }
        do { try await partner.getReady() } catch {
            await partner.stop()
            throw error
        }
        return partner
    }

    private func openWorkshop() async -> Workshop {
        let opening = workshop ?? Task { await Workshop.open() }
        workshop = opening
        return await opening.value
    }

    /// Ends the agent's program.
    @discardableResult
    private func leave() -> Task<Void, Never> {
        let leaving = partner
        partner = nil
        (choices, refusal) = ([], nil)
        leaving?.cancel()
        show(nil)
        return Task { if let partner = try? await leaving?.value { await partner.stop() } }
    }

    private func needSomebody() {
        show(nil)
        isChoosing = true
    }

    /// The panel was closed. Without an agent, there is nobody to ask. With one, it is time to ask for something.
    func doneChoosing() {
        guard let musician, partner != nil else { return queue = [] }
        if case .ready = readiness[musician.id], !isWorking { show(Self.invitation, briefly: hasTalked) }
    }

    private func hand(over sentence: Sentence) {
        let errand = Errand(sentence: sentence, attachment: attachment)
        attachment = nil
        if hasListener { return tellListener(errand) }
        queue.append(errand)
        guard let musician else { return needSomebody() }
        getReady(musician)
        if case .working = readiness[musician.id], work == nil { show("Getting \(musician.name) ready") }
    }

    /// Takes the sentences one by one, in the order they were said.
    private func playNext() {
        guard work == nil, !queue.isEmpty, let musician, let partner, case .ready = readiness[musician.id] else { return }
        work = Task {
            while !queue.isEmpty, self.partner == partner {
                let next = queue.removeFirst()
                await play(next, musician, partner)
            }
            work = nil
            playNext()
        }
    }

    private func play(_ errand: Errand, _ musician: Musician, _ starting: Task<Partner, any Error>) async {
        let sentence = errand.sentence
        request = Request(sentence.text, patience: .seconds(20), in: studio.session.song)
        lane = nil
        show("\(musician.name) is on it")
        defer {
            (request, lane) = (nil, nil)
            studio.release()
        }
        guard await hasReady(errand.attachment), request?.isDropped == false else { return }
        let steps = studio.session.steps
        lastStep = steps.last?.id ?? 0
        do {
            let partner = try await starting.value
            // One that listens by itself gets the recording right away, and hears none that a tool brings.
            studio.reference?.isAlong = await partner.canHear
            let song = summary(for: sentence.text), given = Tools.handOver(studio)
            if given?.isNew == true { show("\(musician.name) is listening to “\(studio.reference?.file.name ?? "it")”") }
            let reply = try await partner.ask(sentence, song: song, with: given, number: { [studio] in await studio.number }), hasChanged = studio.session.steps != steps
            var line = reply.line(besideAChange: hasChanged)
            if var recording = errand.attachment, reply.isComplete, !hasChanged {
                line = line ?? "\(musician.name) made nothing of it. Try it again"
                recording.seconds = studio.reference?.file.seconds
                if attachment == nil { attachment = recording }               // the next sentence is about it, too
            }
            show(line, briefly: true)
        } catch {
            guard partner == starting else { return }
            partner = nil
            Task { await (try? starting.value)?.stop() }
            if case Partner.Failure.needsSignIn = error {
                readiness[musician.id] = .blocked(error)
                queue.insert(errand, at: 0)
                needSomebody()
            } else if !errand.isSecondTry, studio.session.steps == steps {
                queue.insert(Errand(sentence: sentence, attachment: errand.attachment, isSecondTry: true), at: 0)   // it may have ended long ago, unnoticed
                getReady(musician)
            } else {
                show("\(musician.name) stopped. \(error.localizedDescription)", briefly: true)
            }
        }
    }

    /// Puts the recording where an agent finds it. Without it, there is no sense in asking.
    private func hasReady(_ attachment: Attachment?) async -> Bool {
        guard let attachment else { return true }
        do {
            studio.reference = try await attachment.reading.value
            studio.reference?.isNew = true
            return true
        } catch {
            show(error.localizedDescription, briefly: true)
            return false
        }
    }

    /// The song, with the notes of the tracks that the sentence is about. It saves the agent from asking.
    private func summary(for sentence: String) -> String {
        let tracks = Phrases.tracks(in: sentence, of: studio.session.song)
        let notes = tracks.map { Tools.run(ToolCall(tool: "session_get", ["track": .text($0.name)]), on: studio).text }
        return ([Tools.run(ToolCall(tool: "session_get", [:]), on: studio).text] + notes).joined(separator: "\n\n")
    }

    private func follow(_ event: Partner.Event, of musician: Musician) {
        guard musician == self.musician else { return }
        if case .offers(let choices) = event { self.choices = choices }
        guard isWorking else { return }
        switch event {
        case .looksUp:
            show("\(musician.name) is looking on the web")
        case .reaches(let tool, let name):
            show(tool == "reference_get" ? "\(musician.name) is listening to “\(studio.reference?.file.name ?? "it")”" : "\(musician.name) is on it")
            let song = studio.session.song
            if let name, let track = Phrases.find(name, in: song) { lane = Lane.allCases.first { song.tracks[$0]?.name == track.name } }
        case .hears(let words):
            guard !words.isEmpty, let heard = request?.said else { return }
            // It hears better, so the steps should say this. Some agents only tell when they are done, and the steps are there by then.
            request?.said = words
            studio.correct(said: heard, to: words, after: lastStep)
        case .says, .offers:
            break
        }
    }

    /// Never mind. What the agent has done for it so far is taken back.
    func stopWorking() {
        singalong.drop()
        queue = []
        show(nil)
        guard let request, let partner else { return }
        studio.drop(request)
        Task { await (try? partner.value)?.cancel() }
    }

    // MARK: - Agents that people start themselves

    /// The agent that played last, by the name people know it by.
    private(set) var agent: String?
    /// Why agents can't reach the app.
    private(set) var agentFailure: String?
    private var server: BridgeServer?

    /// An agent that waits for the person to speak, and what it is working on.
    private var listener: (wake: CheckedContinuation<String?, Never>, id: UUID)?
    private var listenerSentence: (text: String, at: ContinuousClock.Instant)?
    private var unheard: [String] = []
    /// What an agent has been asked to do somewhere else, and when it last did something for it.
    private var visit: (request: Request, agent: String?, turn: String?, last: ContinuousClock.Instant)?

    /// Codex says which of its calls belong together. With the others, it is a new request once they have been quiet for a while,
    /// or have asked for the next sentence.
    private func request(of call: ToolCall) -> Request {
        if let visit, visit.agent == call.agent, visit.turn == call.turn, call.turn != nil || visit.last.duration(to: .now) < .seconds(10) { return visit.request }
        // Nobody tells when they are done, so the music doesn't wait long for more.
        let request = Request(listenerSentence?.text, patience: .seconds(3), in: studio.session.song)
        visit = (request, call.agent, call.turn, .now)
        return request
    }

    private func listenForAgents() {
        do {
            server = try BridgeServer { [weak self] call in
                await self?.answer(call) ?? ToolAnswer("Helium Studio is closing.", isError: true)
            }
        } catch {
            agentFailure = error.localizedDescription
        }
    }

    private func answer(_ call: ToolCall) async -> ToolAnswer {
        let isPartner = isPartner(call), name = isPartner ? musician?.name ?? "Your agent" : Agent.name(call.agent)
        if agent != name {
            agent = name
            Studio.settings.set(true, forKey: "hasMetAgent")
        }
        let request = isPartner ? request : request(of: call), steps = studio.session.steps
        if request?.isDropped == true { return ToolAnswer("The person changed their mind, and everything you did for this is undone. Stop here.", isError: true) }
        let answer = await Request.$current.withValue(request) {
            await Tools.answer(call, on: studio) { [self] in await nextSentence(within: $0) } hum: { [self] in
                try await singalong.hum(for: $0)
            } sing: { [self] name in
                // A name that no track has yet is one for a new track.
                try await singalong.sing(on: name, isAnother: name.map { Phrases.find($0, in: studio.session.song, lastVoice: studio.lastVoice) == nil } ?? false)
            }
        }
        if let visit, visit.request === request { self.visit?.last = .now }
        if !isPartner, call.tool == "reference_get", !answer.isError { attachment = nil }                   // they told their agent elsewhere what to make of it
        if isPartner, isWorking, studio.session.steps != steps, let changed = studio.session.steps.last?.changes.last?.lane { lane = changed }
        return answer
    }

    /// Codex and Antigravity start their own copy of the helper when the person added Helium to them before, so their name has to do.
    private func isPartner(_ call: ToolCall) -> Bool {
        if call.isPartner == true { return true }
        guard isWorking, let musician, let agent = call.agent else { return false }
        return agent.lowercased().hasPrefix(musician.name.lowercased())
    }

    /// It is waiting, or it took the last sentence and will be back for the next one.
    private var hasListener: Bool {
        listener != nil || listenerSentence.map { $0.at.duration(to: .now) < .seconds(90) } == true
    }

    private func tellListener(_ errand: Errand) {
        guard errand.attachment == nil else {
            Task { if await hasReady(errand.attachment) { tellListener(Errand(sentence: errand.sentence)) } }
            return
        }
        let sentence = errand.sentence.text
        guard let listener else { return unheard.append(sentence) }
        self.listener = nil
        listenerSentence = (sentence, .now)
        listener.wake.resume(returning: sentence)
    }

    private func nextSentence(within seconds: Double) async -> String? {
        (listenerSentence, visit) = (nil, nil)
        studio.release()
        if !unheard.isEmpty {
            let sentence = unheard.removeFirst()
            listenerSentence = (sentence, .now)
            return sentence
        }
        listener?.wake.resume(returning: nil)
        let id = UUID()
        return await withCheckedContinuation { wake in
            listener = (wake, id)
            Task {
                try? await Task.sleep(for: .seconds(seconds))
                guard let listener, listener.id == id else { return }
                self.listener = nil
                listener.wake.resume(returning: nil)
            }
        }
    }

    /// For quitting.
    func close() async {
        server?.stop()
        dropWords()
        singalong.drop()
        await leave().value
    }
}
