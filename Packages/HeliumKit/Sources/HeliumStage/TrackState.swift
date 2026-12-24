import Foundation
import HeliumSong

/// What there is to see of one lane at one moment. It follows from the arrangement alone, so jumping anywhere in a
/// song shows exactly what playing up to that point would have shown.
struct TrackState {
    var lane: Lane
    /// What it plays now. The page is from the beat on which these notes arrived.
    var page: Page
    /// What was here before, for as long as some of it may be seen, and what comes next if the song says so.
    var before, next: Page?
    /// How much there is to see of what comes next. It is less than 1 if somebody only just decided that.
    var foresight = 1.0
    var entrance: Entrance
    /// Seconds since it came in.
    var age: Double
    /// The beat on which it was over, if it was, and seconds since then.
    var end: (beat: Double, age: Double)?
    /// Seconds since a turning speaker was switched on, if there is one.
    var turning: Double?
    /// 0 is gone and 1 is here. A new lane fades in while its ring grows out of the middle.
    var presence: Double
    var growth: Double
    /// How much light there is on the glass. A track with nothing to play rests in the half dark.
    var shine: Double

    enum Entrance {
        /// New notes are written by the needle, once round the loop.
        case written
        /// Somebody went to another section of the song.
        case turned
        /// This is how the song goes, so everybody could see them coming.
        case planned
    }

    /// What a lane plays for a while.
    struct Page {
        var track: Track
        /// How a sound file runs along, if it plays one.
        var reel: Arrangement.Reel?
        var from: Double
        /// How the lane looks with these notes in it.
        var look: LaneLook
        /// What is drawn as lines of light: a melody, a sound file, or everybody who sings.
        var lines: [VoiceLook] = []

        init(_ part: Arrangement.Part) { (track, reel, from, look) = (part.track, part.reel, part.from, part.lane.look.fitting(part.track.notes)) }

        /// The same lane, once this is over and nothing follows.
        func emptied(at beat: Double) -> Page {
            var page = self
            (page.track, page.reel, page.from) = (track.silent, nil, beat)
            return page
        }
    }

    var track: Track { page.track }
    var arrival: Double { page.from }
    var look: LaneLook {
        get { page.look }
        set { page.look = newValue }
    }

    init?(_ lane: Lane, in arrangement: Arrangement, at moment: Moment) {
        let parts = arrangement[lane], isPlanned = { arrangement.arrival(at: $0) == .planned }
        // Before the first beat of a song, one can see it coming.
        guard let last = parts.lastIndex(where: { $0.from <= moment.beat }) ?? (parts.first.map { isPlanned($0.from) } == true ? 0 : nil) else { return nil }
        let part = parts[last]

        // How far back this lane has been here without a gap, and how far back with the same notes.
        var appeared = last
        while appeared > 0, parts[appeared - 1].to == parts[appeared].from { appeared -= 1 }
        var written = last
        while written > appeared, parts[written].isEdit || parts[written].isWritten(like: parts[written - 1]) { written -= 1 }
        let turns = { (part: Arrangement.Part) in part.track.amount(of: .rotary) > 0.05 }
        var turned = last
        while turned > appeared, turns(parts[turned - 1]) { turned -= 1 }

        let seconds = { (beat: Double) in (moment.beat - beat) / moment.beatsPerSecond }, start = parts[appeared].from, wasThere = isPlanned(start)
        self.lane = lane
        page = Page(part)
        page.from = parts[written].from
        entrance = switch arrangement.arrival(at: page.from) { case .planned: .planned; case .chosen: .turned; case .first, nil: .written }
        age = max(seconds(page.from), 0)
        turning = turns(part) ? seconds(parts[turned].from) : nil
        end = part.to <= moment.beat ? (part.to, seconds(part.to)) : nil
        growth = wasThere ? 1 : 1 - exp(-3.4 * seconds(start))
        presence = wasThere ? 1 : 1 - exp(-5 * (min(moment.beat, part.to) - start) / moment.beatsPerSecond)
        let rest = 0.38, light = { (part: Arrangement.Part) in part.track.hasContent ? 1 : rest }
        shine = light(part)
        if last > appeared { shine += (light(parts[last - 1]) - shine) * exp(-3 * seconds(part.from)) }
        // A track that is taken away goes out. When a song is over, its rings stay, and only their light goes.
        if let end { if isPlanned(end.beat) { shine = rest + (shine - rest) * exp(-3 * end.age) } else { presence *= exp(-4 * end.age) } }
        if presence < 0.004 { return nil }

        if written > appeared, moment.beat - page.from < Song.beats { before = Page(parts[written - 1]) }
        // The far side of the ring shows what will be under the needle in half a turn.
        for index in last..<parts.count where next == nil && parts[index].to < moment.beat + Song.beats / 2 + 2 && isPlanned(parts[index].to) {
            let isLast = index + 1 == parts.count || parts[index + 1].from > parts[index].to
            if isLast { next = page.emptied(at: parts[index].to) } else if !parts[index + 1].isWritten(like: parts[index]) { next = Page(parts[index + 1]) }
        }
    }
}

private extension Arrangement.Part {
    /// It sounds different at most. The notes are the same, or the recording is, and it is where it would be anyway.
    func isWritten(like other: Self) -> Bool {
        track.notes == other.track.notes && track.vocal?.take == other.track.vocal?.take && track.clip == other.track.clip && reel == other.reel
    }
}

// MARK: - What is to be seen of its pages

/// The part of a song that is in the picture: the last half of a turn and the coming one on the ring, and one whole round in the timeline.
struct Scenery {
    /// The beat that is played, and the one in the middle of the picture.
    var now, middle: Double
    /// 0 on the ring and 1 in the timeline.
    var flat: Double

    /// The first beat that is in the picture.
    var start: Double { middle - Song.beats / 2 }

    /// How far into the picture a beat of the loop is.
    func place(of beat: Double) -> Double { (beat - start).wrapped(to: Song.beats) }
}

extension TrackState {
    enum Leaf: CaseIterable { case before, now, next }

    subscript(leaf: Leaf) -> Page? { switch leaf { case .before: before; case .now: page; case .next: next } }

    /// How much of the way from the page before to this one is still ahead. The needle writes its notes one by one, so this is for
    /// the others. In the timeline, all of a new page is there at once.
    private func swap(_ flat: Double) -> Double {
        before == nil ? 0 : exp(-9 * age) * (entrance == .planned ? flat : 1)
    }

    /// Whether a page is the one that plays at a beat, as far as anybody can know by now.
    private func plays(_ leaf: Leaf, at beat: Double) -> Bool {
        switch leaf {
        case .before: entrance == .written ? beat < next?.from ?? .infinity : beat < arrival
        case .now: (entrance == .written || beat >= arrival) && beat < next?.from ?? .infinity
        case .next: beat >= next?.from ?? .infinity
        }
    }

    /// How brightly to draw what a page has at a beat. `place` is where its middle is, in beats from the left end of the picture.
    ///
    /// On the ring, what is over leaves at the far side, and there the next page comes into view. What was replaced by hand makes way at
    /// once, wherever it is yet to be played.
    func light(of leaf: Leaf, at beat: Double, place: Double, in scenery: Scenery) -> Double {
        let isAhead = beat > scenery.now, swap = swap(scenery.flat), coming = next?.from ?? .infinity
        var light = plays(leaf, at: beat) ? 1.0 : 0
        switch leaf {
        case .now where beat >= coming: light = end.map { scenery.flat * exp(-9 * $0.age) } ?? (1 - foresight)
        case .next: light *= foresight
        case .now where entrance != .written: light = beat >= arrival ? isAhead ? 1 - swap : 1 : entrance == .turned ? scenery.flat * (1 - swap) : 0
        case .before where entrance != .written: light = beat >= arrival ? isAhead ? swap : 0 : entrance == .turned ? 1 - scenery.flat * (1 - swap) : 1
        default: break
        }
        guard light > 0, scenery.flat < 1 else { return light }
        var edge = 1.0
        if leaf != .before, !plays(leaf, at: beat - Song.beats) { edge *= smooth(0, 1.5, Song.beats - place) }
        if !plays(leaf, at: beat + Song.beats) { edge *= 1 - (leaf == .now || entrance == .written ? foresight : 1 - swap) * (1 - smooth(0, 1.5, place)) }
        return light * (edge + (1 - edge) * scenery.flat)
    }

    /// Whether a page is what was heard at a beat.
    func wasHeard(_ leaf: Leaf, at beat: Double) -> Bool {
        switch leaf {
        case .before: before.map { beat >= $0.from - 0.001 && beat < arrival - 0.001 } ?? false
        case .now: beat >= arrival - 0.001 && beat < (end?.beat ?? .infinity) - 0.001
        case .next: false
        }
    }
}
