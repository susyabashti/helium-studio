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
    /// Puts the open song away and starts an empty one.
    func startNewSong(title: String, tempo: Double)
    func play()
    func pause()
    func startOver()
    /// Shows the ring.
    func showStage()
    /// Shows the timeline, with one track open to see its notes, or none.
    func showStudio(opening lane: Lane?)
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
