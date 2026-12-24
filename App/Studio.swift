import Foundation
import HeliumAgent
import HeliumSong
import HeliumSound
import HeliumStage
import Observation

/// The one song that is open, and where it is.
@MainActor @Observable
final class Studio: Desk {
    private(set) var session = DiscoSession.session
    private(set) var isPlaying = false
    /// Every step is here, or on its way.
    private(set) var isComplete = false
    /// The last thing that changed, in a few words.
    private(set) var caption = ""
    /// What the stage should show.
    private(set) var stage = StageInput()

    /// Remembered between launches. The picture carries on without sound.
    var isSoundOn = !UserDefaults.standard.bool(forKey: "isSoundOff") {
        didSet {
            UserDefaults.standard.set(!isSoundOn, forKey: "isSoundOff")
            sound.setVolume(isSoundOn ? 1 : 0)
        }
    }

    /// What is remembered between launches. A second copy of the app, opened for testing, has settings of its own.
    static let settings = ProcessInfo.processInfo.environment["HELIUM_HOME"] == nil ? UserDefaults.standard : UserDefaults(suiteName: "HeliumStudioTest") ?? .standard

    let clock: SongClock
    private let sound = SoundEngine()
    private var hasStarted = false
    private var arrangement = Arrangement()
    /// What to say, and from which beat on.
    private var captions: [(beat: Double, text: String)] = []
    private var follower: Task<Void, Never>?
    private(set) var landing = 0.0

    /// The ring gets half a bar to go dark before the first note lands.
    private static let countIn = 2.0

    init() {
        clock = sound.clock
        sound.setVolume(isSoundOn ? 1 : 0)
        if let last = Self.settings.string(forKey: "song"), let session = try? songbook.open(songbook.folder.appending(path: last)) {
            show(session, from: songbook.folder.appending(path: last))
        } else {
            show(DiscoSession.session, from: nil)
        }
        if UserDefaults.standard.bool(forKey: "playOnLaunch") { startOver() }
        listenForAgents()
    }

    // MARK: - Playing

    var moment: Moment {
        var moment = clock.now
        moment.isPlaying = isPlaying
        return moment
    }

    func togglePlaying() {
        isPlaying ? pause() : play()
    }

    func play() {
        if hasStarted {
            resume()
        } else if file == nil {
            startOver()                                                       // the demo tells its story
        } else {
            var whole = Arrangement(tempo: session.song.tempo)
            whole.change(to: session.song, at: 0)
            start(whole, captions: session.song.tracks.isEmpty ? [(Self.countIn, "Ask your agent for a beat")] : [])
        }
    }

    /// Plays the session from the top: the steps land one after another, once round the loop each.
    func startOver() {
        let steps = session.steps.filter(\.isOn)
        start(
            Arrangement(session, from: 0, spacing: Song.beats),
            captions: steps.enumerated().map { (Double($0) * Song.beats, $1.did) } + [(Double(steps.count) * Song.beats, session.title)],
            isComplete: steps.count < 2
        )
    }

    /// Brings in everything that is still missing on the next bar.
    func skipToFullSong() {
        if !hasStarted { startOver() }
        land("Added everything else")
        if !isPlaying { resume() }
    }

    private func start(_ arrangement: Arrangement, captions: [(beat: Double, text: String)], isComplete: Bool = true) {
        self.arrangement = arrangement
        self.captions = [(-Self.countIn, session.title)] + captions
        self.isComplete = isComplete
        hasStarted = true
        stage.isIdle = false
        stage.take += 1
        sound.seek(to: -Self.countIn)
        apply()
        resume()
    }

    private func resume() {
        isPlaying = true
        sound.play()
        follow()
    }

    func pause() {
        isPlaying = false
        sound.pause()
        follower?.cancel()
    }

    /// For quitting in the middle of a song.
    func fallSilent() async {
        isPlaying = false
        follower?.cancel()
        await sound.pause().value
    }

    private func apply() {
        sound.setArrangement(arrangement)
        stage.arrangement = arrangement
    }

    /// Keeps the caption in step with the song.
    private func follow() {
        follower?.cancel()
        follower = Task { [weak self] in
            while !Task.isCancelled, let self {
                self.update()
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    private func update() {
        if sound.failure != nil {
            pause()
            caption = "No sound output is available"
            return
        }
        let beat = clock.now.beat, text = captions.last { $0.beat <= beat }?.text ?? session.title
        if caption != text { caption = text }
        if !isComplete, !arrangement.parts.contains(where: { $0.from > beat }) { isComplete = true }
    }

    // MARK: - Changing the song

    func add(did: String, _ changes: [Change]) -> Step {
        let step = session.add(did: did, changes)
        songChanged(did)
        return step
    }

    func setStep(_ id: Step.ID, isOn: Bool) {
        guard let step = session.steps.first(where: { $0.id == id }) else { return }
        session.setStep(id, isOn: isOn)
        songChanged(isOn ? step.did : "Without “\(step.did)”")
    }

    private func songChanged(_ did: String) {
        save()
        if hasStarted {
            land(did)
        } else {
            play()                                                            // a first change starts the music
            land(did)
        }
    }

    /// Plays the session as it is now from the next bar on. In the count-in that is the very first beat.
    private func land(_ did: String) {
        let beat = clock.now.beat
        landing = Arrangement.nextBar(after: beat)
        arrangement.forget(before: beat - 2 * Song.beats)
        arrangement.change(to: session.song, at: landing)
        captions = Array(captions.filter { $0.beat < landing }.suffix(4)) + [(landing, did), (landing + Song.beats, session.title)]
        isComplete = true
        if !isPlaying { caption = did }
        apply()
    }

    // MARK: - Songs

    private let songbook = Songbook()
    /// Where the song is kept. The demo has no file until somebody changes it.
    private(set) var file: URL?
    private(set) var songs: [URL] = []
    /// Why the last change could not be written to disk.
    private(set) var saveFailure: String?

    func startNewSong(title: String, tempo: Double) {
        show(Session(title: title, tempo: tempo), from: songbook.file(for: title))
        save()
        play()
    }

    func newSong() {
        startNewSong(title: "New song", tempo: Song.defaultTempo)
    }

    func openSong(_ file: URL) {
        do {
            show(try songbook.open(file), from: file)
        } catch {
            caption = "“\(file.deletingPathExtension().lastPathComponent)” can’t be opened"
        }
    }

    func openDemo() {
        show(DiscoSession.session, from: nil)
    }

    /// Puts a song on the stage, turning in silence until it is played.
    private func show(_ session: Session, from file: URL?) {
        if isPlaying { pause() }
        self.session = session
        self.file = file
        Self.settings.set(file?.lastPathComponent, forKey: "song")
        songs = songbook.songs
        hasStarted = false
        isComplete = false
        caption = file == nil ? "Play the session" : session.title
        arrangement = Arrangement(always: session.song)
        stage.arrangement = arrangement
        stage.isIdle = true
        stage.take += 1
    }

    private func save() {
        let file = file ?? songbook.file(for: session.title)
        do {
            try songbook.save(session, to: file)
            saveFailure = nil
        } catch {
            saveFailure = error.localizedDescription
        }
        if self.file != file {
            self.file = file
            Self.settings.set(file.lastPathComponent, forKey: "song")
        }
        songs = songbook.songs
    }

    // MARK: - Tracks

    var silenced: Set<Lane> { stage.muted }

    func isHeard(_ lane: Lane) -> Bool { !stage.muted.contains(lane) }

    func setHeard(_ isHeard: Bool, _ lane: Lane) {
        if isHeard { stage.muted.remove(lane) } else { stage.muted.insert(lane) }
        sound.setLevel(isHeard ? 1 : 0, of: lane)
    }

    // MARK: - Agents

    /// The agent that played last, by the name people know it by.
    private(set) var agent: String?
    /// Why agents can't reach the app.
    private(set) var agentFailure: String?
    private var server: BridgeServer?

    private func listenForAgents() {
        do {
            server = try BridgeServer { [weak self] call in
                await self?.answer(call) ?? ToolAnswer("Helium Studio is closing.", isError: true)
            }
        } catch {
            agentFailure = error.localizedDescription
        }
    }

    private func answer(_ call: ToolCall) -> ToolAnswer {
        let name = Agent.name(call.agent)
        if agent != name {
            agent = name
            Self.settings.set(true, forKey: "hasMetAgent")
        }
        return Tools.run(call, on: self)
    }

    func stopListening() {
        server?.stop()
    }
}
