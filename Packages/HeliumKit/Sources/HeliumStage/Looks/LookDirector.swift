import Foundation
import HeliumSong

/// Keeps the looks beside the ring going. Each remembers a little from one picture to the next, for as long as it is to be seen.
struct LookDirector {
    private var fade: LookFade
    private var orb = OrbLook(), aurora = AuroraLook(), bloom = BloomLook(), pixel = PixelLook(), cell = CellLook(), dream = DreamLook()

    /// The moment they show. When the music jumps, this rings out until it is dark, and then the new one takes its place.
    private var shown: LookMoment?
    private var isLeaving = false
    private var light = 1.0
    private var chords = ChordReader()

    /// How long it takes to go dark, and how long to come back, in seconds.
    private static let out = 0.28, back = 0.6

    init(_ look: Look) { fade = LookFade(look) }

    /// `inHaste` says that somebody waits for it.
    mutating func move(to look: Look, over seconds: Double, inHaste: Bool = false) {
        fade.move(to: look, over: seconds, inHaste: inHaste)
        forget(Look.allCases.filter { !shows($0) })
    }

    /// Shows a look at once, and nothing else.
    mutating func show(_ look: Look) {
        fade = LookFade(look)
        forget(Look.allCases.filter { $0 != look })
    }

    /// The look that is to be seen, unless there are two.
    var only: Look? { fade.shares.count == 1 ? fade.to : nil }
    /// The one that comes, or is there.
    var goal: Look { fade.to }

    func shows(_ look: Look) -> Bool { fade.shows(look) }
    var showsOnlyRing: Bool { fade.shares.allSatisfy { $0.look == .ring } }

    /// The pictures of the looks that are to be seen. `hasJumped` says that this moment doesn't follow from the last one.
    mutating func layers(at moment: LookMoment?, hasJumped: Bool) -> [StageFrame.Layer] {
        if var moment, !showsOnlyRing {
            moment.chords = chords.read(moment)
            show(moment, hasJumped)
        } else {
            (shown, isLeaving, light) = (nil, false, 1)
        }
        return fade.shares.map { look, share in
            guard look != .ring, let shown else { return StageFrame.Layer(look: .ring, share: share, picture: .ring) }
            return StageFrame.Layer(look: look, share: share * smooth(0, 1, light), picture: picture(of: look, shown))
        }
    }

    private mutating func show(_ moment: LookMoment, _ hasJumped: Bool) {
        // Before the first picture there was nothing, and after a pause in drawing nobody remembers the last one. With less motion
        // asked for, a look doesn't move when somebody starts to talk. It changes in the dark.
        if let shown, moment.seconds > 0, hasJumped || moment.isCalm && moment.floor != shown.floor { isLeaving = true }
        guard isLeaving, var old = shown else {
            light = min(light + moment.seconds / Self.back, 1)
            return shown = moment
        }
        light -= moment.seconds / Self.out
        if light > 0 {
            old.ringOut(over: moment.seconds)
            shown = old
        } else {
            (shown, isLeaving, light) = (moment, false, 0)
            forget(Look.allCases)
        }
    }

    /// The next time they start afresh.
    private mutating func forget(_ looks: [Look]) {
        for look in looks {
            switch look {
            case .ring: break
            case .orb: orb = OrbLook()
            case .aurora: aurora = AuroraLook()
            case .bloom: bloom = BloomLook()
            case .pixel: pixel = PixelLook()
            case .cell: cell = CellLook()
            case .dream: dream = DreamLook()
            }
        }
    }

    private mutating func picture(of look: Look, _ moment: LookMoment) -> LookPicture {
        switch look {
        case .ring: .ring
        case .orb: .orb(orb.picture(of: moment))
        case .aurora: .aurora(aurora.picture(of: moment))
        case .bloom: .bloom(bloom.picture(of: moment))
        case .pixel: .pixel(pixel.picture(of: moment))
        case .cell: .cell(cell.picture(of: moment))
        case .dream: .dream(dream.picture(of: moment))
        }
    }
}

/// Finds the chords of a song. A track that plays them knows best, then one that strikes them, and then what the song says about itself.
private struct ChordReader {
    private var pages: [(notes: [Note], chords: [ChordShape])] = []
    private var harmony: (name: Harmony, chords: [ChordShape])?
    /// The chords that are shown. When others take over, these go away first.
    private var shown: ChordTrack?
    private var cover = Spring(1)

    /// Notes stay the same from one picture to the next, so their chords are only read once.
    private mutating func chords(in notes: [Note]) -> [ChordShape] {
        if let page = pages.first(where: { $0.notes == notes }) { return page.chords }
        let chords = ChordShape.all(in: notes)
        pages = pages.suffix(5) + [(notes, chords)]
        return chords
    }

    private mutating func best(_ moment: LookMoment) -> ChordTrack? {
        for (role, source) in [(Role.chords, ChordTrack.Source.chords), (.stabs, .stabs)] {
            // Of two tracks with chords, the one there is more to see of.
            guard let track = moment.tracks.filter({ $0.role == role && $0.presence > 0.004 }).max(by: { $0.presence < $1.presence }) else { continue }
            let next = track.next.map { (chords: chords(in: $0.notes), beat: $0.beat) }
            if let chords = ChordTrack(source, chords(in: track.notes), older: chords(in: track.older), arrival: track.arrival, coming: next, presence: track.presence) { return chords }
        }
        if harmony?.name != moment.harmony { harmony = (moment.harmony, ChordShape.all(in: moment.harmony)) }
        return ChordTrack(.song, harmony?.chords ?? [], presence: moment.isAnything)
    }

    mutating func read(_ moment: LookMoment) -> ChordTrack? {
        let new = best(moment)
        if let old = shown, old.source != new?.source, cover.value > 0.01, moment.seconds > 0 {
            cover.move(to: 0, speed: 12, over: moment.seconds)
        } else {
            if shown != nil || new == nil { cover.move(to: new == nil ? 0 : 1, speed: 7, over: moment.seconds) }
            shown = new
        }
        var chords = shown
        chords?.presence *= min(max(cover.value, 0), 1)
        return chords
    }
}
