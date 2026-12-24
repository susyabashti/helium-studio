import Foundation
import HeliumSong

/// The open song, as the tools see it. The app is one.
@MainActor
public protocol Desk: AnyObject {
    var session: Session { get }
    /// Where the song is now.
    var moment: Moment { get }
    /// Tracks the person silenced by hand. That is about what they want to hear, and not part of the song.
    var silenced: Set<Lane> { get }

    /// Adds a step to the session, and plays the result from the next bar on. Starts a song that never played.
    func add(did: String, _ changes: [Change]) -> Step
    func setStep(_ id: Step.ID, isOn: Bool)
    /// The beat the last change starts on.
    var landing: Double { get }
    /// The effects by others that are installed on this Mac.
    var plugIns: [PlugIn.Model] { get }
    /// Loads a plug-in, turns some of its knobs, and answers with what it is like then: all that is set in it, and its knobs.
    func turn(_ knobs: (PlugIn.Knob) -> Double?, of plugIn: PlugIn) async throws -> (settings: Data?, knobs: [PlugIn.Knob])
    /// Puts the open song away and starts an empty one.
    func startNewSong(title: String, tempo: Double)
    func play()
    func pause()
    func startOver()
    /// Shows the ring.
    func showStage()
    /// Shows the timeline, with one track open to see its notes, or none.
    func showStudio(opening lane: Lane?)
    /// Shows the picture on a wall, where the person can fit it to the real one.
    func showProjector()
    /// How the song is drawn.
    var look: Look { get }
    /// Draws it another way, in the window and on the wall, where the person can see it.
    func show(_ look: Look)
    /// Throws the ring on the projector, or takes it off. Answers with the name of the screen, or nil if there is no second one.
    func project(_ isOn: Bool) -> String?
    /// How bright the picture on the wall is and how much it moves. 1 is as designed, and nil leaves it as it is.
    func setWall(brightness: Double?, motion: Double?)
}

extension Desk {
    /// When the last change will be heard.
    var whenHeard: String {
        let moment = moment
        guard moment.isPlaying else { return "The song is paused, so it will be heard when it plays again." }
        let seconds = (max(landing - moment.beat, 0) / moment.beatsPerSecond * 10).rounded() / 10
        return "It is heard from the next bar on, in \(seconds.plain) \(seconds == 1 ? "second" : "seconds")."
    }
}
