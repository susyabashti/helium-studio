import Foundation
import HeliumAgent
import HeliumSong
import HeliumSound
import HeliumStage
import Observation

/// The one song that is open, and where it is.
@MainActor @Observable
final class Studio: Desk {
    private(set) var session = DiscoSession.session { didSet { form = back.map(session.form(after:)) ?? session.form } }
    /// Somebody looks back at how the song was once. So many of its steps are heard then.
    private(set) var back: Int? { didSet { if back != oldValue { form = back.map(session.form(after:)) ?? session.form } } }
    /// What the session comes to: its sections, and the order they are played in.
    private(set) var form = DiscoSession.session.form { didSet { song = section.loop } }
    /// The place in the order that plays, or that would.
    private(set) var turn = 0 { didSet { song = section.loop } }
    /// One section goes round and round. Otherwise the song is played from start to end.
    private(set) var isLooping = true
    var section: SongForm.Section { form.section(in: turn) }
    /// The song with what a hand is trying out in it, until it lets go.
    private(set) var trial: SongForm?
    /// What goes round in the section that plays.
    private(set) var song = DiscoSession.session.song
    private(set) var isPlaying = false
    /// The section that somebody chose is heard by now. Until the next bar, that is still the one before it.
    private(set) var hasArrived = true
    /// The session is told from the start, step by step.
    private(set) var isTelling = false
    /// The steps that come later in the story.
    private(set) var waiting: [Step.ID] = []
    /// The last thing that changed, in a few words.
    private(set) var caption = ""
    /// What the stage should show.
    private(set) var stage = StageInput() { didSet { hand.hold(stage) } }
    /// Turns the ring by hand, in the window and on the wall.
    let hand = StageHand()

    /// What the window shows: the ring, the timeline of one section, the picture on a wall to fit it there, the whole song, or sounds of
    /// their own.
    enum View: String, CaseIterable { case stage, studio, projector, song, sounds }
    var view = View.stage {
        didSet {
            if view != oldValue { cameFrom = oldValue }
            stage.view = view == .studio || view == .song ? .timeline : .ring
            stay()
        }
    }

    /// The view before this one. What is on top of the stage waits until that is ready for it.
    private(set) var cameFrom = View.stage

    let projector = Projector()

    /// Opens a track in the timeline, or closes the one that is open.
    @ObservationIgnored var open: (Lane?) -> Void = { _ in }
    /// Has the timeline show a beat of the section.
    @ObservationIgnored var reveal: (Double) -> Void = { _ in }

    func showStage() { view = .stage }

    func showStudio(opening lane: Lane?) {
        view = .studio
        open(lane)
    }

    func showStudio(opening lane: Lane?, at beat: Double) {
        showStudio(opening: lane)
        reveal(beat)
    }

    func showProjector() { view = .projector }
    func showSong() { view = .song }
    func showSounds() { view = .sounds }

    /// What is chosen on the screen that they see.
    var pointing: String? { points[view]?() ?? offering() }
    @ObservationIgnored var offering: () -> String? = { nil }
    @ObservationIgnored var points: [View: () -> String?] = [:]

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
        if view != .stage, view != .projector, !projector.isOn { view = .stage }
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
    /// The lanes that the timeline has room for: those of the song, and of somebody who hums or sings.
    var lanes: [Lane] { TimelineLayout.lanes(for: here.union(song.tracks.keys).union([room].compactMap(\.self))) }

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
    /// The sounds that they have made, for any song.
    let bench: Bench
    /// How the song is played.
    @ObservationIgnored private var course = Course(DiscoSession.session.form)
    /// What to say, and from which beat on. Nil is what there is to say when nothing happens.
    private var captions: [(beat: Double, text: String?)] = []
    private var follower: Task<Void, Never>?
    private(set) var landing = 0.0

    /// The ring gets half a bar to go dark before the first note lands, and the last one gets a bar to ring out.
    private static let countIn = 2.0, echo = Song.beatsPerBar

    init() {
        clock = sound.clock
        bench = Bench(sound)
        stage.look = look
        sound.setVolume(isSoundOn ? 1 : 0)
        if let last = Self.settings.string(forKey: "song"), let session = try? songbook.open(songbook.locate(last)) {
            show(AudioFile.unpack(session, shelf: shelf), from: songbook.locate(last))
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
        if !course.isUnderWay { moment.beat = 0 }
        return moment
    }

    func togglePlaying() {
        isPlaying ? pause() : play()
    }

    func play() {
        if course.isUnderWay {
            resume()
        } else if file == nil, form.isLoop {
            replay()                                                          // the demo tells its story
        } else {
            course.begin()
            start(captions: song.tracks.isEmpty ? [(Self.countIn, "\(Self.howToTalk) ask for a beat")] : [])
        }
    }

    /// From the first beat on: of the song, or of the section that goes round. A song that is nothing but a loop has none, and
    /// tells how it came to be.
    func startOver() {
        guard !form.isLoop else { return replay() }
        course.begin(at: isLooping ? nil : 0)
        start(captions: [])
    }

    /// The whole song, from its first beat to its last.
    func playSong() {
        goesOn = false
        course.setLooping(false, at: clock.now.beat)
        course.begin(at: 0)
        start(captions: [])
    }

    /// Plays the session from the top: the steps land one after another, once round the loop each.
    func replay() {
        release()
        back = nil
        let steps = session.steps.filter(\.isOn)
        waiting = steps.map(\.id)
        course.tell(session)
        start(captions: steps.enumerated().map { (Double($0) * Song.beats, $1.did) } + [(Double(steps.count) * Song.beats, "\(Self.howToTalk) say what to change")])
    }

    /// Moves the needle to a beat of the whole song.
    func seek(toSong beat: Double) {
        guard room == nil else { return }
        captions = []
        stage.take += 1
        stage.isIdle = false
        seek(to: course.seek(to: beat))
        apply()
    }

    /// Which beat of the whole song is heard.
    var place: Double { course.place(at: moment.beat) }

    /// Moves the needle to a beat of the round that plays. A section that waits for the next bar is there at once then.
    func jump(to beat: Double) {
        guard room == nil, course.isUnderWay else { return }
        if !hasArrived { stage.take += 1 }
        seek(to: course.jump(to: beat, at: clock.now.beat))
        apply()
    }

    /// Goes to another place in the order. A section that goes round makes way for it on the next bar, and a song that is
    /// played to its end goes on from there.
    func go(to turn: Int) {
        guard room == nil, form.order.indices.contains(turn), turn != self.turn || !isLooping else { return }
        head(for: turn)
        apply()
    }

    /// Without any music, there is no next bar to wait for, so it is there at once.
    private func head(for turn: Int) {
        landing = Arrangement.nextBar(after: clock.now.beat)
        guard let beat = course.go(to: turn, at: isPlaying ? landing : nil) else { return }
        (captions, landing) = ([], beat)
        stage.take += 1
        seek(to: beat)
    }

    /// Puts the needle somewhere else. The stage knows before that what it will find there.
    private func seek(to beat: Double) {
        stage.arrangement = course.arrangement
        sound.seek(to: beat)
    }

    /// Stays with the section that plays, or goes on from here to the end of the song. Nobody hears a difference yet.
    func setLooping(_ isLooping: Bool) {
        guard room == nil else { return }
        goesOn = false
        course.setLooping(isLooping, at: clock.now.beat)
        apply()
    }

    /// Somebody has opened a track. The next section would take it out of their hands, so the song stays with this one until they
    /// are done.
    @ObservationIgnored var isAtWork = false { didSet { if isAtWork != oldValue { stay() } } }
    /// It goes on after that, unless they have used Loop themselves meanwhile.
    @ObservationIgnored private var goesOn = false

    private func stay() {
        let stays = isAtWork && view == .studio
        guard stays != goesOn, !stays || !isLooping else { return }
        setLooping(stays)
        goesOn = stays
    }

    /// Brings in everything that is still missing on the next bar.
    func skipToFullSong() {
        guard isTelling else { return }
        land(["Added everything else"])
        if !isPlaying { resume() }
    }

    private func start(captions: [(beat: Double, text: String?)]) {
        self.captions = [(-Self.countIn, session.title), (0, nil)] + captions
        stage.take += 1
        stage.isIdle = false
        (room, stage.singer) = (nil, nil)
        seek(to: -Self.countIn)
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
        guard !hasArrived else { return }
        head(for: turn)
        apply()
    }

    /// The song is over. The stage goes back to turning in silence.
    private func rest() {
        pause()
        course.stop()
        captions = []
        stage.take += 1
        stage.isIdle = true
        (room, stage.singer) = (nil, nil)
        stage.arrangement = course.arrangement                               // the last echo is left alone
        lookAround()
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

    private func apply() {
        // Without any music, nothing leads over to another section. The old one fades out behind it.
        if !isPlaying, course.section.id != section.id { stage.take += 1 }
        if trial != nil { trial = nil }
        put(course.arrangement)
        sound.balance(course.form)
    }

    private func put(_ arrangement: Arrangement) {
        sound.setArrangement(arrangement)
        stage.arrangement = arrangement
        lookAround()
    }

    /// Everything that follows from where the song is.
    private func lookAround() {
        if turn != course.turn { turn = course.turn }
        if isLooping != course.isLooping { isLooping = course.isLooping }
        if isTelling != course.isTelling { isTelling = course.isTelling }
        if !isTelling, !waiting.isEmpty { waiting = [] }
        let beat = clock.now.beat, lanes = Set(stage.arrangement.tracks(at: min(beat, course.arrangement.end.nextDown)).keys)
        if here != lanes { here = lanes }
        let isThere = !isPlaying || course.arrangement.stretch(at: beat).map { $0.section == course.section.id } ?? true
        if hasArrived != isThere { hasArrived = isThere }
        say()
    }

    private func say() {
        let beat = clock.now.beat, text = captions.last { $0.beat <= beat }?.text ?? usual
        if caption != text { caption = text }
    }

    /// What there is to say when nothing happens.
    private var usual: String {
        if back != nil { return "The song as it was then" }
        guard course.isUnderWay else { return file == nil ? "Play the session" : session.title }
        return form.sections.count > 1 ? course.section.name : session.title
    }
    var isUsual: Bool { caption == usual || caption.hasPrefix(Self.howToTalk) }
    /// The caption says something that the person hasn't seen yet.
    var isNews: Bool { caption != section.name && caption != session.title }

    /// Keeps up with the song.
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
        let beat = clock.now.beat
        if course.isOver(at: beat - Self.echo) { return rest() }
        if course.follow(to: beat) { put(course.arrangement) }
        if let next = waiting.first, beat >= Double(session.steps.count { $0.isOn && $0.id < next }) * Song.beats { waiting.removeFirst() }
        lookAround()
        onBeat()
    }

    /// Whoever has to keep up with the song as well.
    @ObservationIgnored var onBeat: () -> Void = {}

    /// How much of its turn the section that plays has behind it, from 0 to 1.
    func progress(at beat: Double) -> Double {
        let beats = course.form.beats(of: course.turn)
        return course.passed(at: beat) / (beats.upperBound - beats.lowerBound)
    }

    // MARK: - Changing the song

    func add(did: String, _ changes: [Change]) -> Step {
        let before = form
        remember(did)
        let step = addStep(did, changes)
        songChanged(did, by: changes, from: before)
        return step
    }

    private func addStep(_ did: String, _ changes: [Change]) -> Step {
        let request = Request.current, first = request?.first.flatMap { id in session.steps.contains { $0.id == id } ? id : nil }
        let step = session.add(said: request?.said, did: did, changes, with: first, after: highestStep)
        request?.first = first ?? step.id
        highestStep = step.id
        return step
    }

    /// It turns out that somebody said something else. The song stays as it is, and so do the steps up to a certain one.
    func correct(said wrong: String, to right: String, after step: Step.ID) {
        guard session.steps.contains(where: { $0.id > step && $0.said == wrong }) else { return }
        session.correct(said: wrong, to: right, after: step)
        for index in past.indices { past[index].session.correct(said: wrong, to: right, after: step) }
        for index in future.indices { future[index].session.correct(said: wrong, to: right, after: step) }
        save()
    }

    func setSteps(_ ids: [Step.ID], isOn: Bool) {
        back = nil
        let steps = session.steps.filter { ids.contains($0.id) && $0.isOn != isOn }, before = form
        guard let first = steps.first else { return }
        let what = steps.count == 1 ? first.did : first.said?.short ?? "\(first.did) and more", did = isOn ? what : "Without \(what.quoted)"
        remember(did)
        session.setSteps(ids, isOn: isOn)
        songChanged(did, by: steps.flatMap(\.changes), from: before)
    }

    private func songChanged(_ did: String, by changes: [Change], from before: SongForm) {
        save()
        let section = section(of: changes)
        if hold(did, changes, from: before, goingTo: section) { return }
        if !course.isUnderWay { play() }                                      // a first change starts the music
        land([did], goingTo: section)
    }

    // MARK: - Changes that wait for each other

    /// Changes that nobody hears yet, because an agent is still at work on the same request.
    private struct Held {
        /// What is heard meanwhile.
        var form: SongForm
        var did: [String] = []
        /// Where to go when they are heard.
        var section: SongForm.Section.ID?
        /// They don't wait any longer than this, even if the agent takes its time.
        let end = ContinuousClock.now + .seconds(20)
        var timer: Task<Void, Never>?
    }

    private var held: Held? { didSet { if held == nil { oldValue?.timer?.cancel() } } }
    var isHolding: Bool { held != nil }
    var stillHeard: SongForm? { held?.form }

    /// Has a change wait for the rest of what was asked for, if it is worth waiting for. Sections come and go at once, because the
    /// needle has to know the way.
    private func hold(_ did: String, _ changes: [Change], from before: SongForm, goingTo section: SongForm.Section.ID?) -> Bool {
        guard let request = Request.current, let patience = request.patience, room == nil, isPlaying || !course.isUnderWay else { return false }
        guard held != nil || request.touchesOld(changes), !changes.contains(where: \.isAboutOrder) else { return false }
        var held = held ?? Held(form: before)
        held.did.append(did)
        held.section = section ?? held.section
        held.timer?.cancel()
        held.timer = Task { [end = min(held.end, .now + patience)] in
            try? await Task.sleep(until: end)
            if !Task.isCancelled { release() }
        }
        self.held = held
        if !course.isUnderWay { tell(did) }                                   // there is nothing to hear yet, but something happens
        return true
    }

    /// Nothing more will come. What has waited is heard together, from the next bar on.
    func release() {
        guard let held else { return }
        if !course.isUnderWay { play() }
        land([], goingTo: held.section)
    }

    /// Never mind: takes back what was done for a request that isn't finished.
    func drop(_ request: Request) {
        request.isDropped = true
        if past.last?.request === request { undoStep() }
    }

    /// The section that changes can be heard in, if they are about one. If they are about several, the one that plays will do.
    private func section(of changes: [Change]) -> SongForm.Section.ID? {
        let sections = changes.filter { if case .renameSection = $0 { false } else { true } }.compactMap(\.section)
        return sections.contains(course.section.id) ? course.section.id : sections.last
    }

    /// Plays the session as it is now from the next bar on, or from another one. In the count-in that is the very first beat.
    /// If one section goes round and round, that is the one in which something has changed.
    private func land(_ did: [String], at bar: Double? = nil, goingTo section: SongForm.Section.ID? = nil) {
        landing = bar ?? Arrangement.nextBar(after: clock.now.beat)
        let before = course.section.id, did = (held?.did ?? []) + did
        held = nil
        course.change(to: heard(form), at: landing, goingTo: room == nil ? section : nil)
        course.follow(to: clock.now.beat)
        if !isPlaying, course.section.id != before { head(for: course.turn) }
        for (index, text) in did.enumerated() { tell(text, from: landing + Double(index) * Song.beatsPerBar, for: Song.beats) }
        apply()
    }

    /// Something the person should know, though it changes nothing.
    func tell(_ text: String) { tell(text, from: clock.now.beat, for: Song.beats / 2) }

    private func tell(_ text: String, from beat: Double, for beats: Double) {
        let text = leftBehind.map { "\(text). “\($0)” is still there" } ?? text
        leftBehind = nil
        let start = isPlaying ? beat : min(beat, clock.now.beat), later = course.isTelling ? captions.filter { $0.beat > beat } : [(beat + beats, nil)]
        captions = captions.filter { $0.beat < start }.suffix(4) + [(start, text)] + later
        say()
    }

    // MARK: - Changing it by hand

    /// The last step, for as long as the same track is changed by hand. More of the same goes into that step.
    private var byHand: (step: Step.ID, before: Track?)?

    /// Shows and plays a change to a track while it is still being made.
    func rehearse(_ changes: [Change]) {
        guard let lane = changes.first?.lane else { return }
        var form = held?.form ?? form, trial = course
        for change in changes { form.apply(change) }
        self.trial = form
        trial.change(lane, in: heard(form), at: clock.now.beat)
        put(trial.arrangement)
    }

    func rehearse(_ change: Change) { rehearse([change]) }

    /// Back to the song as it is.
    func stopRehearsing() { apply() }

    /// Changes a track by hand. It is heard at once, because the hand is on the beat already.
    func edit(_ changes: [Change]) {
        guard let change = changes.first, let lane = change.lane, let track = form[change.section ?? section.id]?.loop.tracks[lane] else { return }
        let isMore = isMore(changes), before = isMore ? byHand?.before ?? track : track
        let place = form.sections.count > 1 ? change.section.flatMap { form[$0] }.map { " in “\($0.name)”" } ?? "" : ""
        let did = switch change.plain {
        case .level(_, let level): "\(track.name) \(level < before.mix.level ? "quieter" : "louder")"
        case .mute(_, let isMuted): "\(track.name) \(isMuted ? "muted" : "is back")"
        case .vocal(_, let vocal): "\(track.name), now \(vocal.voice.rawValue)"
        case .clip(_, let clip): "\(track.name)\(before.clip.map { Self.describe(clip, after: $0) } ?? ", another part")\(place)"
        case .plugIns(_, let plugIns):
            { on in "\(track.name) \(on.isEmpty ? "without plug-ins" : "through \(on.map(\.name).formatted(.list(type: .and)))")" }(plugIns.filter(\.isOn))
        default: "\(track.name), edited by hand\(place)"
        }
        note(did, changes, isMore: isMore, before: track)
        for change in changes { held?.form.apply(change) }
        course.change(lane, in: heard(held?.form ?? form), at: clock.now.beat)
        tell(did)
        apply()
    }

    func edit(_ change: Change) { edit([change]) }

    /// What somebody has done to a part of a sound file.
    private static func describe(_ new: Clip, after old: Clip) -> String {
        if new.shift != old.shift { return new.shift == 0 ? " at its own pitch" : ", \(abs(new.shift).formatted()) \(abs(new.shift) == 1 ? "semitone" : "semitones") \(new.shift > 0 ? "higher" : "lower")" }
        if new.tempo != old.tempo { return new.tempo == nil ? " at its own speed" : " at another speed" }
        if new.beat != old.beat { return new.beat < old.beat ? " earlier" : " later" }
        return new.runsOn != old.runsOn ? new.runsOn ? " runs on" : " stays in its section" : ", another part"
    }

    /// These changes take the place of those that were made by hand a moment ago.
    private func isMore(_ changes: [Change]) -> Bool {
        guard let last = session.steps.last, last.isOn, last.id == byHand?.step else { return false }
        return last.changes.allSatisfy { old in changes.contains { old.isLike($0) } }
    }

    /// Makes a step of what a hand did, or makes it a part of the last one.
    private func note(_ did: String, _ changes: [Change], isMore: Bool, before track: Track? = nil) {
        remember(did)
        if isMore { for change in changes { session.extendLast(did: did, change) } } else { byHand = (addStep(did, changes).id, track) }
        save()
    }

    /// Changes what is where in the song by hand. It is heard at once, too. More of the same goes into the last step.
    func lay(_ did: String, _ changes: [Change], isMore: Bool = false) {
        guard !changes.isEmpty, room == nil else { return }
        note(did, changes, isMore: isMore && self.isMore(changes))
        for change in changes { held?.form.apply(change) }
        course.change(to: heard(held?.form ?? form), at: clock.now.beat, isEdit: true)
        tell(did)
        apply()
    }

    /// Makes a whole song out of the loop, and plays it from its first beat.
    func makeSong() {
        let changes = form.arranged(from: session.nextSection)
        guard !changes.isEmpty, room == nil else { return }
        held = nil
        note("A whole song from your loop", changes, isMore: false)
        course.change(to: form, at: clock.now.beat, isEdit: true)
        playSong()
        tell("A whole song from your loop, \(Int(form.beats / Song.beatsPerBar)) bars", from: 0, for: Song.beats)
    }

    // MARK: - Sections

    /// Changes how the song is put together. While it plays, that is heard from the next bar on. Otherwise it stays quiet.
    func arrange(_ did: String, _ changes: [Change], goingTo place: Int? = nil) {
        guard !changes.isEmpty else { return }
        note(did, changes, isMore: isMore(changes))
        if isPlaying {
            land([did], goingTo: self.section(of: changes))
        } else {
            held = nil
            course.change(to: heard(form), at: clock.now.beat, goingTo: room == nil ? self.section(of: changes) : nil, isEdit: true)
            tell(did)
            apply()
        }
        if let place, isLooping { go(to: place) }
    }

    /// One more section, right after the one that plays, or after another one. It starts as a copy of it, because the verses and
    /// the choruses of a song have a lot in common.
    func addSection(_ name: String, after turn: Int? = nil) {
        let name = form.freeName(like: name), turn = turn ?? self.turn
        arrange("Added “\(name)”", form.adding(name, as: session.nextSection, like: form.section(in: turn).id, after: turn))
    }

    /// Plays a section once more, right after the one that plays now, or after another one.
    func playAgain(_ id: SongForm.Section.ID, after turn: Int? = nil) {
        guard let section = form[id] else { return }
        var order = form.order
        let place = (turn ?? self.turn) + 1
        order.insert(SongForm.Turn(id), at: place)
        arrange("“\(section.name)” once more", [.order(order)], goingTo: place)
    }

    func setTimes(_ times: Int, of turn: Int) {
        var order = form.order
        guard order.indices.contains(turn) else { return }
        order[turn].times = times
        arrange("“\(form.section(in: turn).name)” \(times == 1 ? "once" : "\(times) times")", [.order(order)])
    }

    /// Takes a turn out of the order, and puts it in at another place.
    func move(_ turn: Int, to place: Int) {
        var order = form.order
        guard order.indices.contains(turn), order.indices.contains(place) else { return }
        order.insert(order.remove(at: turn), at: place)
        guard order != form.order else { return }
        arrange("“\(form.section(in: turn).name)” moved", [.order(order)])
    }

    func removeTurn(_ turn: Int) {
        let name = form.section(in: turn).name, changes = form.removing(turn)
        if case .removeSection? = changes.first { arrange("Without “\(name)”", changes) } else { arrange("“\(name)” once less", changes) }
    }

    func renameSection(_ id: SongForm.Section.ID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let old = form[id]?.name, name != old else { return }
        arrange("“\(old)” is “\(name)” now", [.renameSection(id, name)])
    }

    /// Leaves a track out of a section, or lets it in again.
    func setResting(_ isResting: Bool, _ lane: Lane, in id: SongForm.Section.ID) {
        guard let section = form[id], let track = section.loop.tracks[lane] else { return }
        let place = form.sections.count > 1 ? " in “\(section.name)”" : ""
        arrange("\(track.name) \(isResting ? "rests" : "plays")\(place)", [Change.rest(lane, isResting).within(id)])
    }

    /// Gives a track the same to play in the section that plays as it has in another one.
    func copy(_ lane: Lane, from id: SongForm.Section.ID) {
        guard let change = form.copying(lane, from: id, to: section.id), let track = song.tracks[lane], let other = form[id] else { return }
        arrange("\(track.name) as in “\(other.name)”", [change])
    }

    func removeTrack(_ lane: Lane) {
        guard let track = song.tracks[lane] else { return }
        arrange("Took out \(track.name)", [.remove(lane)])
    }

    // MARK: - Undo

    /// The session before a change, or after one that was undone.
    private struct Memory {
        var session: Session
        /// What the change did.
        var did: String
        /// All that is done for one request, one after another, is a single change.
        var request: Request?
        var isMore = false
        /// Nothing was changed. Somebody has gone to another version.
        var isVisit = false

        var name: String { isMore ? request?.said?.short ?? "\(did) and more" : did }
    }

    private var past: [Memory] = []
    private var future: [Memory] = []
    /// Numbers of steps are never used twice, because an agent may still remember what had them.
    private var highestStep = 0

    var undoable: String? { soundChange()?.did.short ?? past.last?.name }
    var redoable: String? { soundChange(isOn: false)?.did.short ?? future.last?.name }

    /// Whoever changes something in the past starts another version, so that the one they have looked back in stays as it is.
    private func remember(_ did: String, isVisit: Bool = false) {
        future = []
        if let request = Request.current, let last = past.indices.last, past[last].request === request {
            back = nil                                                        // the rest of it belongs to where it has begun
            return past[last].isMore = true
        }
        past = past.suffix(199) + [Memory(session: session, did: did, request: Request.current, isVisit: isVisit)]
        guard let back, !isVisit else { return }
        leftBehind = versionName
        session.branch(after: back)
        self.back = nil
    }

    func undo() {
        guard back == nil else { return lookBack(at: nil) }
        if let change = soundChange() {
            setSoundChange(change.id, isOn: false)
            return tell("Without \(change.did.short.quoted)")
        }
        undoStep()
    }

    private func undoStep() {
        guard var last = past.popLast() else { return }
        let session = last.session, name = last.name
        last.session = self.session
        future.append(last)
        // Taking something out can be undone as well, and then it is there again.
        let isBack = name.hasPrefix("Without “") && name.hasSuffix("”")
        go(to: session, last.isVisit ? versionName(in: session) : isBack ? "With\(name.dropFirst(7)) again" : "Without \(name.quoted)", isVisit: last.isVisit)
    }

    func redo() {
        if let change = soundChange(isOn: false) {
            setSoundChange(change.id, isOn: true)
            return tell(change.did)
        }
        guard var next = future.popLast() else { return }
        let session = next.session
        next.session = self.session
        past.append(next)
        go(to: session, next.name, isVisit: next.isVisit)
    }

    /// Everything as it was in another session, at once.
    private func go(to other: Session, _ text: String, isVisit: Bool) {
        let title = session.title, versions = session.versions, old = Set(session.steps.filter(\.isOn).map(\.id))
        back = nil
        session = other
        session.title = title
        for version in versions { session.renameVersion(version.id, to: version.name) }
        if !isVisit {
            // Sounds that were changed for a step go with it.
            let new = Set(session.steps.filter(\.isOn).map(\.id))
            setSoundChanges(for: old.subtracting(new), isOn: false)
            setSoundChanges(for: new.subtracting(old), isOn: true)
        }
        gather()
        save()
        hear(text)
    }

    /// The song is another one from now on, at the same place in it.
    private func hear(_ text: String) {
        (byHand, held) = (nil, nil)
        course.change(to: heard(form), at: clock.now.beat, isEdit: true)
        tell(text)
        apply()
    }

    // MARK: - Versions

    /// The version that somebody has just left, because they went back in it and changed something.
    private var leftBehind: String?
    private var versionName: String { versionName(in: session) }
    private func versionName(in session: Session) -> String { session.versions.first { $0.id == session.version }?.name ?? "" }

    /// Goes back to how the song was after a step, or to how it is now. Nothing is lost by that.
    func lookBack(at step: Step.ID?) {
        guard room == nil else { return }
        let count = step.flatMap { id in session.steps.firstIndex { $0.id == id } }.map { $0 + 1 }, new = count == session.steps.count ? nil : count
        guard new != back else { return }
        release()
        back = new
        hear(new == nil ? "The latest again" : "The song as it was then")
    }

    /// Starts another version that is the same up to where they are. The one that was open stays as it is.
    @discardableResult
    func startVersion(named name: String? = nil, after step: Step.ID? = nil) -> Bool {
        guard room == nil else { return false }
        release()
        let old = versionName, count = step.flatMap { id in session.steps.firstIndex { $0.id == id } }.map { $0 + 1 } ?? back
        remember("Another version", isVisit: true)
        session.branch(named: name, after: count ?? session.steps.count)
        back = nil
        save()
        hear("“\(versionName)” \(count == nil ? "begins here" : "goes on from here"). “\(old)” stays as it is")
        return true
    }

    @discardableResult
    func openVersion(_ id: Version.ID) -> Bool {
        guard room == nil else { return false }
        guard id != session.version else {
            lookBack(at: nil)
            return true
        }
        release()
        remember("Another version", isVisit: true)
        session.open(id)
        back = nil
        save()
        hear(versionName)
        return true
    }

    func renameVersion(_ id: Version.ID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        session.renameVersion(id, to: name)
        save()
    }

    func removeVersion(_ id: Version.ID) {
        guard id != session.version, let name = session.versions.first(where: { $0.id == id })?.name else { return }
        back = nil
        remember("Without “\(name)”")
        session.removeVersion(id)
        save()
        tell("Without “\(name)”")
    }

    // MARK: - Humming and singing along

    /// The track that is silent while somebody hums what it should play, or sings it anew.
    private(set) var room: Lane?

    /// The recorded voice that was sung or changed last.
    var lastVoice: Lane? { session.lastVoice }

    /// What plays: the song, or the song with room for somebody who hums or sings.
    private func heard(_ form: SongForm) -> SongForm {
        guard let room else { return form }
        var form = form
        form.apply(.remove(room))
        let tracks = form.section(in: turn).loop.tracks, hasBeat = tracks.values.contains { $0.instrument.isKit && $0.isPlaying && !$0.mix.isMuted }
        if !hasBeat, let free = Lane.drums.relatives.first(where: { $0 != room && tracks[$0]?.instrument.isKit != false }) { form.apply(Change.add(free, Self.ticks(for: song.length)).within(section.id)) }
        return form
    }

    /// Something to keep time by, for a song that has no beat yet.
    private static func ticks(for beats: Double) -> Track { Track(name: "Ticks", instrument: .discoKit, notes: (0..<Int(beats)).map { Note(.rim, beat: Double($0), length: 0.12, velocity: $0 % 4 == 0 ? 1 : 0.5) }) }

    /// Nobody but the person hears the music, so a microphone doesn't either.
    var isPrivate: Bool { sound.isPrivate }

    /// Counts somebody in, and takes the track they hum for out of the music from that bar on. The section that plays goes
    /// round until they are done. What they sing is drawn in the octave that is closest to `middle`. `stepBack` is how far the
    /// music steps back for them, up to 1.
    func makeRoom(on lane: Lane, near middle: Double, stepBack: Double) -> StageInput.Singer {
        if !isPlaying { play() }
        if !isLooping { setLooping(true) }
        let from = Arrangement.nextBar(after: clock.now.beat, ahead: 2.2)
        (room, held) = (lane, nil)
        course.change(to: heard(form), at: from)
        captions = Array(captions.filter { $0.beat < from }.suffix(4)) + [(from, nil)]
        let start = (course.arrangement.place(at: from)?.beat ?? 0).rounded()
        let singer = StageInput.Singer(hum: LiveHum(start: start), lane: lane, from: from, middle: middle)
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

    /// The recordings and the sound files of the session can be heard and seen, and no others.
    private func gather() {
        sound.keep(session.takes, session.audio)
        stage.takes = Dictionary(session.takes.map { ($0.id, $0.line) }) { $1 }
        stage.audio = Dictionary(session.audio.map { ($0.id, $0) }) { $1 }
        lost = Set(session.audio.filter { !shelf.has($0) }.map(\.id))
    }

    /// Has the section ready for the moment somebody stops, so that what they did carries on without a gap.
    func prepare(_ changes: [Change], at bar: Double) async {
        var form = form
        for change in changes { form.apply(change.within(section.id)) }
        await sound.prepare(Arrangement(always: form.section(in: turn).loop))
        guard room != nil else { return }
        course.change(to: form, at: bar)
        apply()
    }

    /// What somebody hummed or sang becomes a step of the song, in the section that plays. It is heard from `bar` on, which
    /// may have begun a moment ago.
    func add(did: String, _ changes: [Change], at bar: Double, keeping keep: (inout Session) -> Void) -> Step {
        room = nil
        stepBack(false)
        remember(did)
        keep(&session)
        gather()
        let step = addStep(did, changes.map { $0.within(section.id) })
        save()
        land([did], at: bar)
        return step
    }

    /// Nothing came of it. The song goes on as it was.
    func closeRoom() {
        stepBack(false)
        guard room != nil else { return }
        (room, stage.singer) = (nil, nil)
        course.change(to: form, at: Arrangement.nextBar(after: clock.now.beat))
        apply()
    }

    // MARK: - Sound files

    private let shelf = Shelf()

    /// Adds sound files as tracks of their own, in the section that plays.
    func addAudio(_ files: [URL]) {
        let number = number
        run(files.count == 1 ? "Listening to “\(files[0].deletingPathExtension().lastPathComponent)”" : "Listening to \(files.count) sound files") { [self] in
            for place in files {
                let gone = missing, file = try await learn(place)
                if gone.contains(file.id) {
                    await bringBack(file)
                    continue
                }
                let tempo = form.tempo(with: file), clip = Clip(file, at: tempo)
                await prepare(clip, of: file, at: tempo)
                guard !Task.isCancelled, number == self.number else { return }
                guard let changes = form.adding(clip, of: file, in: section.id), let lane = changes.last?.lane else { return tell("All \(Lane.count) tracks are in use") }
                let step = add(did: "Added \(file.title)", changes, with: file)
                if view == .studio, step.id == session.steps.last?.id { open(lane) }
            }
        }
    }

    /// The recording that the person gave along last, for an agent to listen to.
    var reference: Reference?

    /// Gets a recording ready for an agent. It doesn't become a track. Nil if it is a file that the song was missing, which is back now.
    func refer(to place: URL) async throws -> Reference? {
        let gone = missing, file = try await learn(place)
        if gone.contains(file.id) {
            await bringBack(file)
            return nil
        }
        return Reference(file, at: shelf.place(of: file) ?? place, recording: try await AudioFile.recording(of: file, shelf: shelf))
    }

    /// Without its files, a song is silent in places. Whoever has them can bring them back.
    var missing: Set<Audio.ID> {
        let played = form.audio
        return Set(session.audio.filter { played.contains($0.id) && !shelf.has($0) }.map(\.id))
    }

    /// The sound files of the song that nobody had when it last looked for them. The timeline says so next to their tracks.
    private(set) var lost: Set<Audio.ID> = []

    func listen(to song: Song) async -> Impression? { await sound.listen(to: song) }

    /// Finds out what there is to know about a sound file, which is on this Mac or on the web, and keeps a copy of it.
    func learn(_ place: URL) async throws -> Audio { try await learn(place, isMusic: true) }

    private func learn(_ place: URL, isMusic: Bool) async throws -> Audio {
        let file = place.isFileURL ? try await AudioFile.learn(place, isMusic: isMusic, shelf: shelf) : try await fetch(place, isMusic: isMusic)
        if lost.remove(file.id) != nil, let known = session.audio.first(where: { $0.id == file.id }) {
            tell("“\(known.name)” is back")
            apply()                                                          // a sound that is made of it can be heard again
        }
        return file
    }

    private func fetch(_ link: URL, isMusic: Bool) async throws -> Audio {
        let (file, name) = try await Download.fetch(link)
        defer { try? FileManager.default.removeItem(at: file) }
        return try await AudioFile.learn(file, name: name, source: link.absoluteString, isMusic: isMusic, shelf: shelf)
    }

    /// Has a part of a sound file ready, so that it can be heard from its first moment on.
    func prepare(_ clip: Clip, of file: Audio, at tempo: Double) async {
        var song = Song()
        (song.tempo, song.tracks) = (tempo, [.vocals: Track(name: file.name, clip)])
        sound.keep(file)
        await sound.prepare(Arrangement(always: song))
    }

    func add(did: String, _ changes: [Change], with file: Audio) -> Step {
        let before = form
        remember(did)
        session.keep(file)
        gather()
        let step = addStep(did, changes)
        songChanged(did, by: changes, from: before)
        return step
    }

    /// Writes the whole song to a sound file, without the tracks that are silenced right now.
    func export(to file: URL) {
        run("Exporting") { [self] in
            try await write(to: file)
            let missing = missing.count
            tell("“\(file.lastPathComponent)” is ready" + (missing == 0 ? "" : missing == 1 ? ", but a sound file is missing" : ", but \(missing) sound files are missing"))
        }
    }

    /// The same for an agent, into a folder for such files. Nothing that is there already is written over.
    func export(as kind: SoundKind) async throws -> URL {
        try FileManager.default.createDirectory(at: Songbook.exports, withIntermediateDirectories: true)
        let file = songbook.file(for: session.title, in: Songbook.exports, as: kind.rawValue)
        try await write(to: file)
        return file
    }

    private func write(to file: URL) async throws {
        let kind = SoundKind(rawValue: file.pathExtension.lowercased()) ?? .wav
        try await Mixdown.write(form, without: silenced, takes: session.takes, audio: session.audio, as: kind, to: file, shelf: shelf) { [weak self] way in
            if self?.errand != nil { self?.errand = "Exporting, \(Int(way * 100)) %" }
        }
    }

    // MARK: - Errands

    /// What the studio is busy with, if that takes a while. The music goes on meanwhile.
    private(set) var errand: String?
    /// They are run one after another.
    private var errands: [Task<Void, Never>] = []

    private func run(_ text: String, _ work: @escaping @MainActor () async throws -> Void) {
        let last = errands.last
        errands.append(Task {
            await last?.value
            if !Task.isCancelled {
                errand = text
                do { try await work() } catch { if !Task.isCancelled { tell(error.localizedDescription) } }
            }
            errands.removeFirst()
            if errands.isEmpty { errand = nil }
        })
    }

    func stopErrands() { for errand in errands { errand.cancel() } }

    // MARK: - Songs

    private let songbook = Songbook()
    var folder: URL { songbook.folder }
    /// Another one for every song that is opened, to know whether it is still the same.
    private(set) var number = 0
    /// Where the song is kept. The demo has no file until somebody changes it.
    private(set) var file: URL?
    private(set) var songs: [URL] = []
    /// Somebody is typing another name for the song.
    var isRenaming = false
    /// Why the last change could not be written to disk.
    private(set) var saveFailure: String?

    func startNewSong(title: String, tempo: Double) {
        show(Session(title: title, tempo: tempo), from: songbook.file(for: title))
        Request.current?.startOver()
        save()
        play()
    }

    func newSong() {
        startNewSong(title: "New song", tempo: Song.defaultTempo)
    }

    func openSong(_ file: URL) {
        do {
            show(AudioFile.unpack(try songbook.open(file), shelf: shelf), from: file)
        } catch {
            tell("“\(file.deletingPathExtension().lastPathComponent)” can’t be opened")
        }
    }

    func openDemo() {
        show(DiscoSession.session, from: nil)
    }

    /// Gives the song another name, and its file as well.
    func rename(to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != session.title else { return }
        if let packer {                                                       // it would write to a file that isn't there any more
            Task {
                await packer.value
                rename(to: title)
            }
            return
        }
        session.title = title
        if let old = file {
            let new = songbook.file(for: title, in: old.deletingLastPathComponent())
            if (try? FileManager.default.moveItem(at: old, to: new)) != nil { keep(new) }
        }
        save()
        tell(title, from: clock.now.beat, for: 0)
    }

    /// Writes the song to another file as well, together with its sound files. Changes still go to the first one.
    func saveCopy(to file: URL) { pack(session, to: file) }

    private func keep(_ file: URL?) {
        self.file = file
        Self.settings.set(file.map(songbook.address(of:)), forKey: "song")
    }

    /// Puts a song on the stage, turning in silence until it is played. One that has more than one section is a whole song, and
    /// is played as one.
    private func show(_ session: Session, from file: URL?) {
        if isPlaying { pause() }
        goesOn = false
        open(nil)
        number += 1
        back = nil
        self.session = session
        bench.settle()
        // An agent may begin a song for the recording it has just heard. Otherwise that belongs to the last song.
        if Request.current == nil, reference?.isNew == false { reference = nil }
        sound.rack.empty()
        gather()
        keep(file)
        (past, future, byHand, held, highestStep, captions, leftBehind, soundChanges) = ([], [], nil, nil, 0, [], nil, [])
        songs = songbook.songs
        course = Course(form, isLooping: form.isLoop)
        stage.take += 1
        stage.isIdle = true
        (room, stage.singer) = (nil, nil)
        stage.arrangement = course.arrangement
        sound.balance(form)                                                   // so that it knows how loud it is before the first beat
        lookAround()
        let missing = missing
        guard let first = session.audio.first(where: { missing.contains($0.id) }) else { return }
        tell(missing.count == 1 ? "“\(first.name)” is missing. Drop the file here to bring it back" : "\(missing.count) sound files are missing. Drop them here to bring them back")
    }

    private func save() {
        let file = file ?? songbook.file(for: session.title)
        if isElsewhere(file), !session.tidy.audio.isEmpty {
            pack(session, to: file)
        } else {
            do {
                try songbook.save(session, to: file)
                saveFailure = nil
            } catch {
                saveFailure = error.localizedDescription
            }
        }
        if self.file != file { keep(file) }
        songs = songbook.songs
    }

    /// Outside of the songbook, a song has its sound files with it, because it can go on from there to another Mac.
    private func isElsewhere(_ file: URL) -> Bool { songbook.address(of: file).hasPrefix("/") }

    /// Songs on their way to a place outside of the songbook. With all of their sound files, that can take a moment.
    private var packing: [URL: Session] = [:]
    private var packer: Task<Void, Never>?

    /// If a song changes again before it is written, only the last version is.
    private func pack(_ session: Session, to file: URL) {
        packing[file] = session
        guard packer == nil else { return }
        packer = Task {
            while let (file, session) = packing.popFirst() {
                let problem = await Task.detached(priority: .userInitiated) { [songbook, shelf] () -> String? in
                    do { try songbook.save(shelf.packed(session), to: file) } catch { return error.localizedDescription }
                    return nil
                }.value
                if file == self.file { saveFailure = problem } else if problem != nil { tell("The copy could not be saved") }
            }
            packer = nil
        }
    }

    /// For quitting: returns once everything is on the disk.
    func finishSaving() async {
        stopErrands()
        await packer?.value
    }

    // MARK: - Sounds of their own

    var sounds: Sounds {
        get { bench.sounds }
        set { bench.sounds = newValue }
    }

    var soundChanges: [SoundChange] = []
    var request: UUID? { Request.current?.id }

    func audition(_ sounds: [OwnSound]) { bench.audition(sounds) }

    func taste(_ sound: OwnSound) async -> Taste? {
        let taste = await bench.taste(of: sound).value
        return Taste(portraits: taste.portraits, recording: await Task.detached { Recording(taste) }.value)
    }

    func addPack(_ place: URL, named name: String?, credit: String?) async throws -> (pack: Pack, left: Int) {
        var file = place, link: (file: URL, name: String)?
        if !place.isFileURL {
            link = try await Download.fetch(place, isPack: true)
            file = link!.file
        }
        defer { if let link { try? FileManager.default.removeItem(at: link.file) } }
        return try await bench.add(file, named: name ?? link?.name, credit: credit, source: place.isFileURL ? nil : place.absoluteString)
    }

    /// The same for packs that somebody drops on the window.
    func addPacks(_ places: [URL]) {
        for place in places {
            let name = place.deletingPathExtension().lastPathComponent
            run("Unpacking “\(name)”") { [self] in
                let (pack, _) = try await bench.add(place) { [weak self] way in Task { @MainActor in if self?.errand != nil { self?.errand = "Listening to “\(name)”, \(Int(way * 100)) %" } } }
                tell("“\(pack.name)” is one of your packs now, with \(pack.sounds.count) sounds")
            }
        }
    }

    func snip(_ place: URL, from: Double?, to: Double?) async throws -> (file: Audio, part: Snippet) {
        let file = try await learn(place, isMusic: false), shelf = shelf
        return (file, try await Task.detached(priority: .userInitiated) { try Cutter.snippet(of: file, from: from, to: to, shelf: shelf) }.value)
    }

    func portray(_ recording: Recording) async -> Portrait? { await Task.detached { Portrait(recording) }.value }

    // MARK: - Plug-ins

    var plugIns: [PlugIn.Model] { sound.rack.installed }

    var instruments: [PlugIn.Model] { sound.rack.instruments }

    func presets(of instrument: PlugIn.Model) async throws -> [String] { try await PlugInPlayer.presets(of: instrument) }

    func record(_ instrument: PlugIn.Model, preset: String?, program: Int?, parameters: [String: Double], key: Int?) async throws -> (file: Audio, parts: [Snippet]) {
        try await PlugInPlayer.play(instrument, preset: preset, program: program, parameters: parameters, key: key, shelf: shelf)
    }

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
