import Foundation
import HeliumAgent
import HeliumSong
import HeliumSound
import HeliumStage
import Observation

/// The one song that is open, and where it is.
@MainActor @Observable
final class Studio: Desk {
    private(set) var session = DiscoSession.session { didSet { song = session.song } }
    /// What the session comes to.
    private(set) var song = DiscoSession.session.song
    private(set) var isPlaying = false
    /// Every step is here, or on its way.
    private(set) var isComplete = false { didSet { if isComplete, !waiting.isEmpty { waiting = [] } } }
    /// The steps that come later, while the session is told from the start.
    private(set) var waiting: [Step.ID] = []
    /// The last thing that changed, in a few words.
    private(set) var caption = ""
    /// What the stage should show.
    private(set) var stage = StageInput()
    /// Turns the ring by hand, in the window and on the wall.
    let hand = StageHand()

    /// What the window shows: the ring, the timeline, or the picture on a wall to fit it there.
    enum View: String, CaseIterable { case stage, studio, projector }
    var view = View.stage { didSet { stage.view = view == .studio ? .timeline : .ring } }

    let projector = Projector()

    /// Opens a track in the timeline, or closes the one that is open.
    @ObservationIgnored var open: (Lane?) -> Void = { _ in }

    func showStage() { view = .stage }

    func showStudio(opening lane: Lane?) {
        view = .studio
        open(lane)
    }

    func showProjector() { view = .projector }

    /// How the song is drawn, in the window and on the wall. Remembered between launches.
    private(set) var look = Studio.settings.string(forKey: "look").flatMap(Look.init(rawValue:)) ?? .ring {
        didSet {
            stage.look = look
            Self.settings.set(look.rawValue, forKey: "look")
        }
    }

    /// Whoever chooses a look wants to see it. If neither the window nor a wall shows the stage, the window does now.
    func show(_ look: Look) {
        self.look = look
        if view == .studio, !projector.isOn { view = .stage }
    }

    func project(_ isOn: Bool) -> String? {
        guard isOn else {
            projector.stop()
            return projector.screen?.name
        }
        guard let other = projector.other else { return nil }
        if projector.screen != other { projector.pick(other) }
        projector.start()
        return other.name
    }

    func setWall(brightness: Double?, motion: Double?) {
        if let brightness { projector.brightness = brightness }
        if let motion { projector.motion = motion }
    }

    /// The lanes that have a track right now. While the demo tells its story, that isn't all of them.
    private(set) var here: Set<Lane> = []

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
        stage.look = look
        sound.setVolume(isSoundOn ? 1 : 0)
        if let last = Self.settings.string(forKey: "song"), let session = try? songbook.open(songbook.locate(last)) {
            show(session, from: songbook.locate(last))
        } else {
            show(DiscoSession.session, from: nil)
        }
        if UserDefaults.standard.bool(forKey: "playOnLaunch") { startOver() }
        if let first = UserDefaults.standard.string(forKey: "viewOnLaunch").flatMap(View.init(rawValue:)) { show(first) }
    }

    private func show(_ view: View) { self.view = view }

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
            var whole = Arrangement(tempo: song.tempo)
            whole.change(to: song, at: 0)
            start(whole, captions: song.tracks.isEmpty ? [(Self.countIn, "\(Self.howToTalk) ask for a beat")] : [])
        }
    }

    /// Plays the session from the top: the steps land one after another, once round the loop each.
    func startOver() {
        let steps = session.steps.filter(\.isOn)
        waiting = steps.map(\.id)
        start(
            Arrangement(session, from: 0, spacing: Song.beats),
            captions: steps.enumerated().map { (Double($0) * Song.beats, $1.did) } + [(Double(steps.count) * Song.beats, "\(Self.howToTalk) say what to change")],
            isComplete: steps.count < 2
        )
    }

    /// Moves the needle to a beat of the loop. The loop goes round and round, so that is always just ahead.
    func jump(to beat: Double) {
        guard hasStarted else { return }
        let loop = (clock.now.beat / Song.beats).rounded(.down) * Song.beats
        sound.seek(to: max(loop, 0) + beat)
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
        (room, stage.singer) = (nil, nil)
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

    /// The music makes room for somebody who talks.
    func stepBack(_ isBack: Bool) { sound.stepBack(isBack ? 1 : 0) }

    private static var howToTalk: String { "Hold Space and" }

    /// For quitting in the middle of a song.
    func fallSilent() async {
        isPlaying = false
        follower?.cancel()
        await sound.pause().value
    }

    private func apply() { put(arrangement) }

    private func put(_ arrangement: Arrangement) {
        sound.setArrangement(arrangement)
        stage.arrangement = arrangement
        lookAround()
    }

    private func lookAround() {
        let lanes = Set(hasStarted ? stage.arrangement.tracks(at: clock.now.beat).keys : song.tracks.keys)
        if here != lanes { here = lanes }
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
        if let next = waiting.first, beat >= Double(session.steps.count { $0.isOn && $0.id < next }) * Song.beats { waiting.removeFirst() }
        if !isComplete, !arrangement.parts.contains(where: { $0.from > beat }) { isComplete = true }
        lookAround()
    }

    // MARK: - Changing the song

    /// The words that ask for the changes being made right now.
    var saying: String?

    func add(did: String, _ changes: [Change]) -> Step {
        remember(did)
        let step = addStep(did, changes)
        songChanged(did)
        return step
    }

    private func addStep(_ did: String, _ changes: [Change]) -> Step {
        let step = session.add(said: saying, did: did, changes, after: highestStep)
        highestStep = step.id
        return step
    }

    func setStep(_ id: Step.ID, isOn: Bool) {
        guard let step = session.steps.first(where: { $0.id == id }) else { return }
        let did = isOn ? step.did : "Without “\(step.did)”"
        remember(did)
        session.setStep(id, isOn: isOn)
        songChanged(did)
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

    /// Plays the session as it is now from the next bar on, or from another one. In the count-in that is the very first beat.
    private func land(_ did: String, at bar: Double? = nil) {
        let beat = clock.now.beat
        landing = bar ?? Arrangement.nextBar(after: beat)
        arrangement.forget(before: beat - 2 * Song.beats)
        arrangement.change(to: heard, at: landing)
        isComplete = true
        tell(did, from: landing, for: Song.beats)
        apply()
    }

    /// Something the person should know, though it changes nothing.
    func tell(_ text: String) { tell(text, from: clock.now.beat, for: Song.beats / 2) }

    private func tell(_ text: String, from beat: Double, for beats: Double) {
        let later = isComplete ? [(beat + beats, session.title)] : captions.filter { $0.beat > beat }
        captions = captions.filter { $0.beat < beat }.suffix(4) + [(beat, text)] + later
        if !isPlaying { caption = text }
    }

    // MARK: - Changing it by hand

    /// The last step, for as long as the same track is changed by hand. More of the same goes into that step.
    private var byHand: (step: Step.ID, before: Track)?

    /// Shows and plays a change to a track while it is still being made.
    func rehearse(_ change: Change) {
        guard let lane = change.lane else { return }
        var song = song
        song.apply(change)
        put(arrangement(with: song.tracks[lane], on: lane))
    }

    /// Back to the song as it is.
    func stopRehearsing() { apply() }

    /// Changes a track by hand. It is heard at once, because the hand is on the beat already.
    func edit(_ change: Change) {
        guard let lane = change.lane, let track = song.tracks[lane] else { return }
        let last = session.steps.last, isMore = last?.isOn == true && last?.id == byHand?.step && last?.changes.allSatisfy { $0.isLike(change) } == true
        let before = isMore ? byHand?.before ?? track : track
        let did = switch change {
        case .level(_, let level): "\(track.name) \(level < before.mix.level ? "quieter" : "louder")"
        case .mute(_, let isMuted): "\(track.name) \(isMuted ? "muted" : "is back")"
        case .vocal(_, let vocal): "\(track.name), now \(vocal.voice.rawValue)"
        case .plugIns(_, let plugIns):
            { on in "\(track.name) \(on.isEmpty ? "without plug-ins" : "through \(on.map(\.name).formatted(.list(type: .and)))")" }(plugIns.filter(\.isOn))
        default: "\(track.name), edited by hand"
        }
        remember(did)
        if isMore { session.extendLast(did: did, change) } else { byHand = (addStep(did, [change]).id, track) }
        save()
        arrangement = arrangement(with: self.song.tracks[lane], on: lane)
        tell(did, from: clock.now.beat, for: Song.beats / 2)
        apply()
    }

    private func arrangement(with track: Track?, on lane: Lane) -> Arrangement {
        guard hasStarted else {
            var song = song
            song.tracks[lane] = track
            return Arrangement(always: song)
        }
        var arrangement = arrangement
        arrangement.change(lane, to: track, at: clock.now.beat, isEdit: true)
        return arrangement
    }

    // MARK: - Undo

    /// The session before a change, or after one that was undone.
    private struct Memory {
        var session: Session
        /// What the change did.
        var did: String
    }

    private var past: [Memory] = []
    private var future: [Memory] = []
    /// Numbers of steps are never used twice, because an agent may still remember what had them.
    private var highestStep = 0

    var undoable: String? { past.last?.did }
    var redoable: String? { future.last?.did }

    private func remember(_ did: String) {
        past = past.suffix(199) + [Memory(session: session, did: did)]
        future = []
    }

    func undo() {
        guard let last = past.popLast() else { return }
        future.append(Memory(session: session, did: last.did))
        go(to: last.session, "Without “\(last.did)”")
    }

    func redo() {
        guard let next = future.popLast() else { return }
        past.append(Memory(session: session, did: next.did))
        go(to: next.session, next.did)
    }

    /// Everything as it was in another session, at once.
    private func go(to other: Session, _ text: String) {
        let title = session.title
        session = other
        session.title = title
        gatherTakes()
        byHand = nil
        save()
        if hasStarted {
            arrangement.change(to: heard, at: clock.now.beat, isEdit: true)
            isComplete = true
        } else {
            arrangement = Arrangement(always: song)
        }
        tell(text, from: clock.now.beat, for: Song.beats / 2)
        apply()
    }

    // MARK: - Humming and singing along

    /// The track that is silent while somebody hums what it should play, or sings it anew.
    private(set) var room: Lane?

    /// The recorded voice that was sung or changed last.
    var lastVoice: Lane? { session.lastVoice }

    /// The timeline has a lane for vocals.
    var hasVocals: Bool { song.tracks[.vocals] != nil || here.contains(.vocals) || room == .vocals }

    /// What plays: the song, or the song with room for somebody who hums or sings.
    private var heard: Song {
        var song = song
        guard let room else { return song }
        song.tracks[room] = nil
        let hasBeat = song.tracks.values.contains { $0.instrument.isKit && !$0.mix.isMuted }
        if !hasBeat, room != .drums, song.tracks[.drums]?.instrument.isKit != false { song.tracks[.drums] = Self.ticks }
        return song
    }

    /// Something to keep time by, for a song that has no beat yet.
    private static let ticks = Track(name: "Ticks", instrument: .discoKit, notes: (0..<16).map { Note(.rim, beat: Double($0), length: 0.12, velocity: $0 % 4 == 0 ? 1 : 0.5) })

    /// Nobody but the person hears the music, so a microphone doesn't either.
    var isPrivate: Bool { sound.isPrivate }

    /// Counts somebody in, and takes the track they hum for out of the music from that bar on. What they sing is drawn in
    /// the octave that is closest to `middle`. `stepBack` is how far the music steps back for them, up to 1.
    func makeRoom(on lane: Lane, near middle: Double, stepBack: Double) -> StageInput.Singer {
        if !isPlaying { play() }
        let beat = clock.now.beat, from = Arrangement.nextBar(after: beat, ahead: 2.2)
        room = lane
        arrangement.forget(before: beat - 2 * Song.beats)
        arrangement.change(to: heard, at: from)
        captions = Array(captions.filter { $0.beat < from }.suffix(4)) + [(from, session.title)]
        isComplete = true
        let singer = StageInput.Singer(hum: LiveHum(start: from.truncatingRemainder(dividingBy: Song.beats)), lane: lane, from: from, middle: middle)
        stage.singer = singer
        apply()
        sound.stepBack(stepBack)
        return singer
    }

    /// Lets a recording be heard and seen, before it is a part of the song. `clean` is the same without the music.
    func bring(_ take: Take, samples: [Float], clean: [Float]?) {
        sound.keep(take, samples: samples, clean: clean)
        stage.takes[take.id] = take.line
    }

    /// The recordings of the session can be heard and seen, and no others.
    private func gatherTakes() {
        sound.keep(session.takes)
        stage.takes = Dictionary(session.takes.map { ($0.id, $0.line) }) { $1 }
    }

    /// Has the song ready for the moment somebody stops, so that what they did carries on without a gap.
    func prepare(_ changes: [Change], at bar: Double) async {
        var song = song
        for change in changes { song.apply(change) }
        await sound.prepare(Arrangement(always: song))
        guard room != nil else { return }
        arrangement.change(to: song, at: bar)
        apply()
    }

    /// What somebody hummed or sang becomes a step of the song. It plays from `bar` on, which may have begun a moment ago.
    func add(did: String, _ changes: [Change], at bar: Double, keeping keep: (inout Session) -> Void) -> Step {
        room = nil
        stepBack(false)
        remember(did)
        keep(&session)
        gatherTakes()
        let step = addStep(did, changes)
        save()
        land(did, at: bar)
        return step
    }

    /// Nothing came of it. The song goes on as it was.
    func closeRoom() {
        stepBack(false)
        guard room != nil else { return }
        (room, stage.singer) = (nil, nil)
        arrangement.change(to: song, at: Arrangement.nextBar(after: clock.now.beat))
        apply()
    }

    // MARK: - Songs

    private let songbook = Songbook()
    var folder: URL { songbook.folder }
    /// Where the song is kept. The demo has no file until somebody changes it.
    private(set) var file: URL?
    private(set) var songs: [URL] = []
    /// Somebody is typing another name for the song.
    var isRenaming = false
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

    /// Gives the song another name, and its file as well.
    func rename(to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != session.title else { return }
        session.title = title
        if let old = file {
            let new = songbook.file(for: title, in: old.deletingLastPathComponent())
            if (try? FileManager.default.moveItem(at: old, to: new)) != nil { keep(new) }
        }
        save()
        tell(title, from: clock.now.beat, for: 0)
    }

    /// Writes the song to another file as well. Changes still go to the first one.
    func saveCopy(to file: URL) {
        do {
            try songbook.save(session, to: file)
        } catch {
            caption = "The copy could not be saved"
        }
    }

    private func keep(_ file: URL?) {
        self.file = file
        Self.settings.set(file.map(songbook.address(of:)), forKey: "song")
    }

    /// Puts a song on the stage, turning in silence until it is played.
    private func show(_ session: Session, from file: URL?) {
        if isPlaying { pause() }
        self.session = session
        sound.rack.empty()
        gatherTakes()
        keep(file)
        (past, future, byHand, highestStep) = ([], [], nil, 0)
        songs = songbook.songs
        hasStarted = false
        (isComplete, waiting) = (false, [])
        caption = file == nil ? "Play the session" : session.title
        arrangement = Arrangement(always: song)
        stage.arrangement = arrangement
        lookAround()
        stage.isIdle = true
        stage.take += 1
        (room, stage.singer) = (nil, nil)
    }

    private func save() {
        let file = file ?? songbook.file(for: session.title)
        do {
            try songbook.save(session, to: file)
            saveFailure = nil
        } catch {
            saveFailure = error.localizedDescription
        }
        if self.file != file { keep(file) }
        songs = songbook.songs
    }

    // MARK: - Plug-ins

    var plugIns: [PlugIn.Model] { sound.rack.installed }

    /// The plug-in itself, once it has loaded.
    func open(_ plugIn: PlugIn) async throws -> Rack.Unit { try await sound.rack.open(plugIn) }

    func turn(_ knobs: (PlugIn.Knob) -> Double?, of plugIn: PlugIn) async throws -> (settings: Data?, knobs: [PlugIn.Knob]) {
        let unit = try await open(plugIn)
        for knob in unit.knobs { if let value = knobs(knob) { unit.turn(knob, to: value) } }
        return (unit.changes() ?? plugIn.settings, unit.knobs)
    }

    // MARK: - Tracks

    /// The tracks nobody hears, because they were silenced or because another one plays alone.
    var silenced: Set<Lane> { stage.muted }
    private var off: Set<Lane> = [] { didSet { listen() } }
    private(set) var alone: Set<Lane> = [] { didSet { listen() } }

    func isHeard(_ lane: Lane) -> Bool { !off.contains(lane) }

    func setHeard(_ isHeard: Bool, _ lane: Lane) {
        if isHeard { off.remove(lane) } else { off.insert(lane) }
    }

    /// One or more tracks can play while the others are silent.
    func setAlone(_ isAlone: Bool, _ lane: Lane) {
        if isAlone { alone.insert(lane) } else { alone.remove(lane) }
    }

    func hearAll() { (off, alone) = ([], []) }

    private func listen() {
        stage.muted = alone.isEmpty ? off : Set(Lane.allCases).subtracting(alone)
        for lane in Lane.allCases { sound.setLevel(stage.muted.contains(lane) ? 0 : 1, of: lane) }
    }
}
