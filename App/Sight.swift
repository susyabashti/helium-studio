import Foundation
import HeliumSong
import HeliumStage
import Observation

/// What there is to see of the song on the sheet: all of it, a part that somebody has come closer to, or in the Studio a page of the section
/// that plays.
@MainActor @Observable
final class Sight {
    private let studio: Studio
    /// Where it is, in beats of the whole song.
    private(set) var glide = SongSheet.Glide(SongSheet.Window(start: 0, span: Song.beats))
    /// It is on its way.
    private(set) var isGliding = false
    private var arrival: Task<Void, Never>?

    /// The parts of the song, and how many beats there are to see.
    private var parts: [Sheet.Part] = []
    private var length = Song.beats
    /// There is a button behind the song that adds a part to it.
    private var hasPlus = false
    /// Points from the left end of the lanes to the right one.
    private var width = 800.0

    /// Points per beat of the whole song, once somebody has come closer.
    private var zoom: Double?
    /// The first beat that can be seen of it.
    private var start = 0.0
    /// The needle has been in sight. When it leaves, the page turns. Somebody who has gone to look at something else stays there.
    private var isWithNeedle = true

    /// The place in the song that the Studio shows, the round of it that plays, and where that begins in the whole song.
    private var round = (turn: -1, number: 0, start: 0.0)
    /// What it shows of that round.
    private var page = SongSheet.Window(start: 0, span: Song.beats)

    /// Nothing moves while a hand holds something.
    var isHeld = false { didSet { if oldValue, !isHeld { settle() } } }

    init(in studio: Studio) { self.studio = studio }

    /// Where the window is, or where it is going.
    var window: SongSheet.Window { glide.to }
    var isZoomed: Bool { zoom != nil }
    /// Points per beat, once it is there.
    var pace: Double { width / window.span }

    /// Room for the button that adds a part.
    static let plus = 42.0
    private static let widest = 90.0

    nonisolated static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    // MARK: - Where to look

    /// The song is another one, or somebody has changed it.
    func catchUp(with sheet: Sheet, idea: Sheet?) {
        (parts, length, hasPlus) = (sheet.parts, max(idea?.length ?? sheet.length, Song.beatsPerBar), idea == nil)
        settle()
    }

    /// The window that the song has room in.
    func fit(_ width: Double) {
        guard width > 1, width != self.width else { return }
        self.width = width
        settle(isNow: true)
    }

    /// Another screen. Where the sheet has been there before, it glides to what is to be seen now.
    func look() {
        isWithNeedle = true
        settle(isNow: studio.cameFrom != .song && studio.cameFrom != .studio)
    }

    private func settle(isNow: Bool = false) {
        guard !isHeld else { return }
        let goal = studio.view == .studio && isPaged ? turned() : seen()
        if isNow { return glide = SongSheet.Glide(goal) }
        guard goal != window else { return }
        glide.move(to: goal, at: Self.now)
        isGliding = true
        arrival?.cancel()
        arrival = Task {
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { isGliding = false }
        }
    }

    /// Turns the page before the needle leaves it.
    func follow() {
        guard !isHeld else { return }
        if studio.view == .studio, isPaged {
            let now = nowPlaying
            guard now.turn == round.turn, now.number == round.number, span == page.span else { return settle() }
            // Nobody wants to lose sight of the notes that they are working on.
            guard studio.isPlaying, !studio.isAtWork else { return }
            let next = now.beat + 0.5 < studio.song.length ? now.beat + 0.5 : now.beat
            if page.start <= now.beat, next <= page.end { return isWithNeedle = true }
            guard isWithNeedle else { return }
            page.start = Self.page(of: next, span: page.span, in: studio.song.length)
            settle()
        } else if studio.view == .song, isZoomed, studio.isPlaying {
            let place = studio.place, window = window
            if place >= window.start, place <= window.start + window.span * 0.86 || place <= window.end && window.end >= length { return isWithNeedle = true }
            guard isWithNeedle, place < length else { return }
            start = place - window.span * 0.12
            settle()
        }
    }

    // MARK: - The whole song

    private func seen() -> SongSheet.Window {
        let whole = SongSheet.Window(start: 0, span: hasPlus ? length * width / max(width - Self.plus, 1) : length)
        if let zoom, zoom <= width / whole.span * 1.001 { self.zoom = nil }
        guard let zoom else {
            start = 0
            return whole
        }
        start = min(max(start, 0), max(whole.span - width / zoom, 0))
        return SongSheet.Window(start: start, span: width / zoom)
    }

    func showAll() {
        (zoom, isWithNeedle) = (nil, true)
        settle()
    }

    /// Comes closer, or goes further away. What is at `x` stays where it is.
    func zoom(by factor: Double, at x: Double? = nil, isNow: Bool = false) {
        let x = x ?? width / 2, beat = window.start + x / pace, wanted = min(max(pace * factor, 1), Self.widest)
        zoom = wanted
        start = beat - x / wanted
        go(isNow: isNow)
    }

    func scroll(by points: Double) {
        if studio.view == .studio {
            guard isPaged else { return }
            page.start = min(max(page.start + points / pace, 0), studio.song.length - page.span)
        } else {
            guard isZoomed else { return }
            start = window.start + points / pace
        }
        go(isNow: true)
    }

    /// Somebody goes there by hand, with the needle in sight or without it.
    private func go(isNow: Bool) {
        settle(isNow: isNow)
        isWithNeedle = window.start <= studio.place && studio.place <= window.end
    }

    // MARK: - A page of a section

    /// The ring straightens out into sixteen beats. What the Studio shows of a longer section, or of a shorter one, is a part of the sheet.
    var isPaged: Bool { studio.song.length != Song.beats }

    /// What the Studio shows, in beats of the section that plays.
    func page(at time: TimeInterval) -> SongSheet.Window {
        guard isPaged else { return SongSheet.Window(start: 0, span: Song.beats) }
        var window = glide.window(at: time)
        window.start -= round.start
        return window
    }

    /// There is more of the section before the page, and after it.
    var hasMore: (before: Bool, after: Bool) { isPaged ? (page.start > 0.01, page.end < studio.song.length - 0.01) : (false, false) }

    /// One page on, or back.
    func turnPage(by pages: Int) {
        guard isPaged else { return }
        page.start = min(max(((page.start + Double(pages) * page.span) / Song.beatsPerBar).rounded() * Song.beatsPerBar, 0), studio.song.length - page.span)
        go(isNow: false)
    }

    /// Has the Studio show a beat of the section.
    func reveal(_ beat: Double) {
        guard isPaged else { return }
        settle()                                                              // it may be another section by now
        page.start = Self.page(of: beat, span: page.span, in: studio.song.length)
        go(isNow: false)
    }

    /// Which place in the song plays, which round of it, and which beat of that.
    private var nowPlaying: (turn: Int, number: Int, start: Double, beat: Double) {
        guard parts.indices.contains(studio.turn) else { return (studio.turn, 0, 0, 0) }
        let part = parts[studio.turn], length = studio.song.length, passed = min(max(studio.place - part.start, 0), part.length - 0.001), number = Int(passed / length)
        return (studio.turn, number, part.start + Double(number) * length, passed - Double(number) * length)
    }

    /// An open track is seen from as close as in a section of sixteen beats. Otherwise there is room for twice as much.
    private var span: Double { min(studio.song.length, studio.isAtWork ? Song.beats : 2 * Song.beats) }

    private func turned() -> SongSheet.Window {
        let now = nowPlaying, length = studio.song.length, span = span, isNew = now.turn != round.turn || now.number != round.number
        if isNew { isWithNeedle = true }
        if isNew || span != page.span { page.start = Self.page(of: isWithNeedle ? now.beat : page.start, span: span, in: length) }
        page = SongSheet.Window(start: min(max(page.start, 0), length - span), span: span)
        round = (now.turn, now.number, now.start)
        return SongSheet.Window(start: round.start + page.start, span: span)
    }

    private static func page(of beat: Double, span: Double, in length: Double) -> Double { min(max((beat / span).rounded(.down) * span, 0), length - span) }
}
