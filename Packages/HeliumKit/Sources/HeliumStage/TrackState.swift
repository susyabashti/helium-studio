import Foundation
import HeliumSong

/// What there is to see of one lane at one moment. It follows from the arrangement alone, so jumping anywhere in a
/// song shows exactly what playing up to that point would have shown.
struct TrackState {
    var lane: Lane
    var track: Track
    /// The beat these notes arrived on. The needle writes them from there.
    var arrival: Double
    /// Seconds since then.
    var age: Double
    /// Seconds since a turning speaker was switched on, if there is one.
    var turning: Double?
    /// How the lane looks with these notes in it.
    var look: LaneLook
    /// The notes that were here before, until the needle has written over them.
    var previous: [Note]?
    /// Who sings, on a track with a recorded voice.
    var voices: [VoiceLook]?
    /// 0 is gone and 1 is here. A new lane fades in while its ring grows out of the middle.
    var presence: Double
    var growth: Double

    init?(_ lane: Lane, in parts: [Arrangement.Part], at moment: Moment) {
        let parts = parts.filter { $0.lane == lane && $0.from <= moment.beat }
        guard let last = parts.indices.last else { return nil }
        let part = parts[last]

        // How far back this lane has been here without a gap, and how far back with the same notes.
        var appeared = last
        while appeared > 0, parts[appeared - 1].to == parts[appeared].from { appeared -= 1 }
        var written = last
        while written > appeared, parts[written].isEdit || parts[written - 1].track.isWritten(like: parts[written].track) { written -= 1 }
        let turns = { (part: Arrangement.Part) in part.track.amount(of: .rotary) > 0.05 }
        var turned = last
        while turned > appeared, turns(parts[turned - 1]) { turned -= 1 }

        let seconds = { (beat: Double) in (moment.beat - beat) / moment.beatsPerSecond }
        self.lane = lane
        track = part.track
        arrival = parts[written].from
        age = seconds(arrival)
        turning = turns(part) ? seconds(parts[turned].from) : nil
        look = lane.look.fitting(part.track.notes)
        growth = 1 - exp(-3.4 * seconds(parts[appeared].from))
        presence = 1 - exp(-5 * (min(moment.beat, part.to) - parts[appeared].from) / moment.beatsPerSecond)
        if part.to <= moment.beat { presence *= exp(-4 * seconds(part.to)) }
        if written > appeared, lane != .lead, moment.beat - arrival < Song.beats { previous = parts[written - 1].track.notes }
        if presence < 0.004 { return nil }
    }
}

private extension Track {
    /// It sounds different at most. The notes are the same, or the recording is.
    func isWritten(like other: Track) -> Bool { notes == other.notes && vocal?.take == other.vocal?.take }
}
