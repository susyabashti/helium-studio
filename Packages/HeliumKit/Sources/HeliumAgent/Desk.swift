import Foundation
import HeliumSong

/// The open song, as the tools see it. The app is one.
@MainActor
public protocol Desk: AnyObject, Sendable {
    var session: Session { get }
    /// The song as it is put together: its sections, and the order they are played in.
    var form: SongForm { get }
    /// The place in the order that plays, or that would.
    var turn: Int { get }
    /// That section goes round and round. Otherwise the song goes on to the next one.
    var isLooping: Bool { get }
    /// Another one for every song that is opened, to know whether it is still the same.
    var number: Int { get }
    /// Where the song is now.
    var moment: Moment { get }
    /// Tracks the person silenced by hand. That is about what they want to hear, and not part of the song.
    var silenced: Set<Lane> { get }

    /// Adds a step to the session, and plays the result from the next bar on. Starts a song that never played.
    func add(did: String, _ changes: [Change]) -> Step
    /// Leaves steps out of the song, or puts them back.
    func setSteps(_ ids: [Step.ID], isOn: Bool)
    /// The beat the last change starts on.
    var landing: Double { get }
    /// The song that is heard meanwhile, if the last change waits until all is done that somebody asked for in the same breath.
    var stillHeard: SongForm? { get }
    /// What a loop sounds like, for an agent that can't hear it. Nobody hears it meanwhile. Nil if there is no telling.
    func listen(to song: Song) async -> Impression?
    /// The sounds that they have made with an agent, for any song.
    var sounds: Sounds { get set }
    /// What agents have done with them, the last of it at the end.
    var soundChanges: [SoundChange] { get set }
    /// What somebody asked for, while it is being done. Nil if there is no telling.
    var request: UUID? { get }
    /// What one of those is like on its own. Nobody hears it meanwhile. Nil if there is no telling.
    func taste(_ sound: OwnSound) async -> Taste?
    /// The same for a recording, to compare them.
    func portray(_ recording: Recording) async -> Portrait?
    /// Gets a sound file and puts it on the shelf, and finds the part of it that is meant and the note in there.
    func snip(_ place: URL, from: Double?, to: Double?) async throws -> (file: Audio, part: Snippet)
    /// Takes in a pack of samples from a folder, a zip file or a link to one. `left` is how many of its files were left out.
    func addPack(_ place: URL, named name: String?, credit: String?) async throws -> (pack: Pack, left: Int)
    /// Plays sounds to the person, one after the other and outside of the song.
    func audition(_ sounds: [OwnSound])
    /// The effects by others that are installed on this Mac.
    var plugIns: [PlugIn.Model] { get }
    /// The instruments by others that are installed on this Mac.
    var instruments: [PlugIn.Model] { get }
    /// What one of them can be told to sound like.
    func presets(of instrument: PlugIn.Model) async throws -> [String]
    /// Plays one of them, a note at a time, and keeps what it sounds like. With a `key`, only that one is played.
    func record(_ instrument: PlugIn.Model, preset: String?, program: Int?, parameters: [String: Double], key: Int?) async throws -> (file: Audio, parts: [Snippet])
    /// Loads a plug-in, turns some of its knobs, and answers with what it is like then: all that is set in it, and its knobs.
    func turn(_ knobs: (PlugIn.Knob) -> Double?, of plugIn: PlugIn) async throws -> (settings: Data?, knobs: [PlugIn.Knob])
    /// Finds out what there is to know about a sound file, which is on this Mac or on the web, and keeps a copy of it.
    func learn(_ place: URL) async throws -> Audio
    /// Has a part of a sound file ready, so that it can be heard from its first moment on.
    func prepare(_ clip: Clip, of file: Audio, at tempo: Double) async
    /// Adds a step that uses a sound file.
    func add(did: String, _ changes: [Change], with file: Audio) -> Step
    /// The sound files that the song plays and that are not on this Mac, because it was brought here without them.
    var missing: Set<Audio.ID> { get }
    /// The recording that the person gave along last, for an agent to listen to.
    var reference: Reference? { get set }
    /// Writes the song to a sound file, without the tracks that are silenced, and answers where it is.
    func export(as kind: SoundKind) async throws -> URL
    /// Puts the open song away and starts an empty one.
    func startNewSong(title: String, tempo: Double)
    func play()
    func pause()
    /// From the first beat on: of the song, or of the section that goes round.
    func startOver()
    /// The whole song, from its first beat to its last.
    func playSong()
    /// Tells how the song came to be, one step after another.
    func replay()
    /// Goes to another place in the order.
    func go(to turn: Int)
    /// Stays with the section that plays, or goes on from here to the end of the song.
    func setLooping(_ isLooping: Bool)
    /// The person looks back at how the song was after so many steps. A change there starts another version. Nil if they don't.
    var back: Int? { get }
    /// Starts another version of the song, from how it is now or from how it was after a step. Answers false if that can't be done now.
    func startVersion(named name: String?, after step: Step.ID?) -> Bool
    /// Goes to another version of the song.
    func openVersion(_ id: Version.ID) -> Bool
    func renameVersion(_ id: Version.ID, to name: String)
    /// What the person has chosen on the screen. It is what they mean by “this”. Nil if that is nothing.
    var pointing: String? { get }
    /// Shows the ring.
    func showStage()
    /// Shows the timeline, with one track open to see its notes, or none.
    func showStudio(opening lane: Lane?)
    /// Shows the picture on a wall, where the person can fit it to the real one.
    func showProjector()
    /// Shows the whole song from its start to its end, with every track in it.
    func showSong()
    /// Shows the sounds that they have made with an agent.
    func showSounds()
    /// How the song is drawn.
    var look: Look { get }
    /// Draws it another way, in the window and on the wall, where the person can see it.
    func show(_ look: Look)
    /// Throws the ring on the projector, or takes it off. Answers with the name of the screen, or nil if there is no second one.
    func project(_ isOn: Bool) -> String?
    /// How bright the picture on the wall is and how much it moves. 1 is as designed, and nil leaves it as it is.
    func setWall(brightness: Double?, motion: Double?)
}

/// What an agent has done with the sounds, so that it can be taken back like a step of the song.
public struct SoundChange: Identifiable, Sendable {
    public let id = UUID()
    /// In a few words.
    public var did: String
    var before, after: Sounds
    /// The step that gave the sound to the tracks that play it, if there are any.
    var step: Step.ID?
    /// The steps that were in the song then.
    var steps: [Step.ID]
    /// What it was done for.
    var request: UUID?
    var isOn = true
}

extension Desk {
    public var request: UUID? { nil }

    var heardSteps: [Step.ID] { session.steps.filter(\.isOn).map(\.id) }

    /// Notes what was done with the sounds since they were like `before`. All that is done for one request, one after another, is a single
    /// change. What was taken back until now can't be done again after that.
    @discardableResult
    func remember(_ did: String, since before: Sounds, for step: Step.ID? = nil) -> SoundChange.ID {
        soundChanges.removeAll { !$0.isOn }
        var new = SoundChange(did: did, before: before, after: sounds, step: step, steps: heardSteps, request: request)
        if let last = soundChanges.last, last.step == nil, step == nil, last.steps == new.steps, last.request == new.request, last.request != nil, last.after.isLike(before) {
            new = SoundChange(did: "\(last.did), and \(did)", before: last.before, after: new.after, steps: new.steps, request: new.request)
            soundChanges.removeLast()
        }
        soundChanges = soundChanges.suffix(49) + [new]
        return new.id
    }

    /// The last thing that happened, if that was about a sound and not about the song. Or what was taken back last, if it should be on again.
    /// Whoever undoes everything in its order wants the song to be just as it was then. For others it is enough that no step came later.
    public func soundChange(isOn: Bool = true, inOrder: Bool = true) -> SoundChange? {
        let steps = heardSteps
        guard let change = isOn ? soundChanges.last(where: \.isOn) : soundChanges.first(where: { !$0.isOn }),
              change.steps == steps || !inOrder && (steps.last ?? 0) <= (change.steps.last ?? 0),
              change.step.map({ steps.contains($0) != isOn }) ?? true,
              sounds.isLike(isOn ? change.after : change.before) else { return nil }
        return change
    }

    /// Takes back what was done with the sounds, or does it again. Whatever happened to them since then stays.
    @discardableResult
    public func setSoundChange(_ id: SoundChange.ID, isOn: Bool) -> Bool {
        guard let index = soundChanges.firstIndex(where: { $0.id == id }), soundChanges[index].isOn != isOn else { return false }
        let change = soundChanges[index]
        guard sounds.isLike(isOn ? change.before : change.after) else { return false }
        soundChanges[index].isOn = isOn
        sounds = isOn ? change.after : change.before
        return true
    }

    /// The same for the sounds that were changed for some steps.
    @discardableResult
    public func setSoundChanges(for steps: some Collection<Step.ID>, isOn: Bool) -> Bool {
        let changes = soundChanges.filter { $0.step.map(steps.contains) ?? false }.map(\.id)
        return (isOn ? changes : changes.reversed()).map { setSoundChange($0, isOn: isOn) }.contains(true)
    }

    /// Everything that plays a file is heard again, now that the file is no longer missing.
    public func bringBack(_ file: Audio) async {
        let form = form, clips = Set(form.sections.flatMap { $0.loop.tracks.values.compactMap(\.clip) }.filter { $0.audio == file.id })
        for clip in clips { await prepare(clip, of: session.audio.first { $0.id == file.id } ?? file, at: form.tempo) }
    }

    /// When the last change will be heard: in some of the sections, or everywhere.
    func whenHeard(in sections: [SongForm.Section] = []) -> String {
        let moment = moment, form = form, here = form.section(in: turn).id
        if stillHeard != nil { return "It is heard together with the rest of what they asked for, once you are done." }
        guard moment.isPlaying else { return "The song is paused, so it will be heard when it plays again." }
        // A section that goes round makes way for the one that has changed. A song that is played to its end does not.
        if !isLooping, let first = sections.first, !sections.contains(where: { $0.id == here }) {
            let next = form.order[min(turn + 1, form.order.count)...].first { turn in sections.contains { $0.id == turn.section } }
            return next.flatMap { form[$0.section] }.map { "It is heard when “\($0.name)” comes." } ?? "“\(first.name)” is over already, so it is heard the next time the song gets there."
        }
        let seconds = (max(landing - moment.beat, 0) / moment.beatsPerSecond * 10).rounded() / 10
        return "It is heard from the next bar on, in \(seconds.plain) \(seconds == 1 ? "second" : "seconds")."
    }
}
