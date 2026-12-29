import Foundation
import HeliumSong

/// What somebody asked for, while it is being done. However many steps that takes, it is one change to the song: it is heard
/// at once, and taken back at once.
final class Request {
    let id = UUID()
    /// Their own words, if they said them to Helium.
    var said: String?
    /// How long its changes wait for more of them. Nil for what is done with a single one.
    let patience: Duration?
    /// The tracks that were there before it.
    private var old: Set<Lane>
    /// The first step that came of it.
    var first: Step.ID?
    /// Never mind. Whatever is still on its way for it has come too late.
    var isDropped = false

    /// The one that the changes being made right now are for. It is nil when they are made by hand.
    @TaskLocal static var current: Request?

    init(_ said: String? = nil, patience: Duration? = nil, in song: Song = Song()) {
        (self.said, self.patience, old) = (said, patience, Set(song.tracks.keys))
    }

    /// Another song was opened for it, and there is nothing in that one yet.
    func startOver() { (first, old) = (nil, []) }

    /// Whether changes touch what was there before. Half of them could sound wrong, such as new chords with the old bass. A track
    /// that is new can only add something.
    func touchesOld(_ changes: [Change]) -> Bool { !old.isEmpty && changes.contains { change in change.lane.map(old.contains) ?? true } }
}
