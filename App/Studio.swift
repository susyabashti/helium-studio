import Foundation
import HeliumSong
import HeliumSound
import HeliumStage
import Observation

/// The one song that is open, and where it is.
@MainActor @Observable
final class Studio {
    private(set) var isPlaying = false
    private(set) var hasStarted = false
    /// Every track is here, or on its way.
    private(set) var isComplete = false
    /// The last thing that changed, in a few words.
    private(set) var caption = "Play the session"
    /// What the stage should show.
    private(set) var stage = StageInput()

    /// Remembered between launches. The picture carries on without sound.
    var isSoundOn = !UserDefaults.standard.bool(forKey: "isSoundOff") {
        didSet {
            UserDefaults.standard.set(!isSoundOn, forKey: "isSoundOff")
            sound.setVolume(isSoundOn ? 1 : 0)
        }
    }

    let clock: SongClock
    private let sound = SoundEngine()
    private let steps = DiscoSession.steps
    private var arrangement = Arrangement()
    /// What to say, and from which beat on.
    private var captions: [(beat: Double, text: String)] = []
    private var follower: Task<Void, Never>?

    /// The ring gets half a bar to go dark before the first step lands.
    private static let countIn = 2.0

    init() {
        clock = sound.clock
        sound.setTempo(Song.tempo)
        sound.setVolume(isSoundOn ? 1 : 0)
        stage.arrangement = Arrangement(always: Song.fold(steps))
        if UserDefaults.standard.bool(forKey: "playOnLaunch") { startOver() }
    }

    // MARK: - Playing

    func togglePlaying() {
        if !hasStarted { return startOver() }
        isPlaying ? pause() : play()
    }

    /// Plays the session from the top: the steps land one after another, once round the loop each.
    func startOver() {
        arrangement = Arrangement(steps: steps, from: 0, spacing: Song.beats)
        captions = [(-Self.countIn, DiscoSession.title)]
            + steps.enumerated().map { (Double($0) * Song.beats, $1.did) }
            + [(Double(steps.count) * Song.beats, DiscoSession.title)]
        isComplete = false
        hasStarted = true
        stage.isIdle = false
        stage.take += 1
        sound.seek(to: -Self.countIn)
        apply()
        play()
    }

    /// Brings in everything that is still missing on the next bar.
    func skipToFullSong() {
        if !hasStarted { startOver() }
        let beat = Arrangement.nextBar(after: clock.now.beat)
        arrangement.change(to: Song.fold(steps), at: beat)
        captions = captions.filter { $0.beat < beat } + [(beat, "Added everything else"), (beat + Song.beats, DiscoSession.title)]
        isComplete = true
        apply()
        if !isPlaying { play() }
    }

    private func play() {
        isPlaying = true
        sound.play()
        follow()
    }

    private func pause() {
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
        let beat = clock.now.beat
        let text = captions.last { $0.beat <= beat }?.text ?? DiscoSession.title
        if caption != text { caption = text }
        if !isComplete, beat >= Double(steps.count - 1) * Song.beats { isComplete = true }
    }

    // MARK: - Tracks

    func isHeard(_ lane: Lane) -> Bool { !stage.muted.contains(lane) }

    func setHeard(_ isHeard: Bool, _ lane: Lane) {
        if isHeard { stage.muted.remove(lane) } else { stage.muted.insert(lane) }
        sound.setLevel(isHeard ? 1 : 0, of: lane)
    }
}
