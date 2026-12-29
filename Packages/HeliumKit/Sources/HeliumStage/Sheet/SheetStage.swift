import Foundation
import HeliumSong
import HeliumStageTypes
import simd

/// The sheet at one moment.
struct SheetPicture {
    var uniforms = SheetUniforms()
    var lanes: [Lane] = []

    struct Lane {
        var values = SheetLane()
        var panes: [SheetPane] = []
        /// What is played, and which part of that can be seen.
        var score: LaneScore?
        var seen = 0..<0
        /// Somebody who sings on it right now.
        var live: [SheetNote] = []
    }
}

/// Turns the sheet of a song into pictures, in the place of the flat ring.
///
/// The ring straightens out into sixteen beats of the song. The sheet first shows the same ones, just as they lie there, and then opens
/// up to as much of the song as somebody wants to see. The way back is the same.
struct SheetStage {
    /// How much there is to see of it.
    private(set) var share = Spring(0)
    /// 0 shows what the flat ring does, and 1 what somebody wants to see.
    private var way = Spring(0)
    private(set) var picture = SheetPicture()
    /// The needle in points from the left end of the lanes, and how much it is to be seen.
    private(set) var needle = (x: 0.0, light: 0.0)

    private var last: SongSheet?, wasWanted = false
    private var page = SongSheet.Window(start: 0, span: Song.beats)
    private var book = ScoreBook(), scores: [Lane: (key: LaneScore.Key, score: LaneScore)] = [:]
    private var dim = [Double](repeating: 1, count: Lane.allCases.count)
    /// Where the needle was, and for how many beats it has gone on from there without a jump.
    private var place: (beat: Double, since: Double)?
    /// Blocks that have just changed, and how much of the light of that is left.
    private var flashes: [Sheet.Spot: Double] = [:]
    private var voice = Spring(0)

    var isSeen: Bool { share.value > 0.002 }
    var coversAll: Bool { share.value > 0.998 }

    /// `isFlat` says that the ring lies straight, so that nobody sees one take the place of the other. While it is held, the sheet stays
    /// as it is. `isThere` says that nobody sees it open or close, so that it does so at once.
    mutating func update(_ input: StageInput, at moment: Moment, live: Double, timeline: Timeline, isFlat: Bool, isHeld: Bool, isThere: Bool, time: Double, seconds: Double, size: SIMD2<Double>) {
        let isWanted = isHeld ? wasWanted : input.sheet != nil && input.view == .timeline, isCalm = input.isCalm
        wasWanted = isWanted
        if let sheet = input.sheet { notice(sheet) }
        guard let song = input.sheet ?? last, isWanted || isSeen else {
            (last, place, flashes) = (nil, nil, [:])
            (share, way) = (Spring(0), Spring(0))
            return
        }
        if isHeld {
            (share, way) = (Spring(share.value), Spring(way.value))
        } else if isCalm || isThere {
            (share, way) = (Spring(isWanted && (isFlat || isThere) ? 1 : 0), Spring(isWanted ? 1 : 0))
        } else {
            way.move(to: isWanted && share.value > 0.98 ? 1 : 0, speed: 10, over: seconds)
            share.move(to: isWanted ? isFlat ? 1 : 0 : way.value > 0.004 ? 1 : 0, speed: 24, over: seconds)
        }
        if abs(way.value - 1) < 0.0005, isWanted { way = Spring(1) }

        // Where the needle is on the sheet.
        let sheet = song.sheet, tempo = moment.beatsPerSecond, now = input.arrangement.place(at: moment.beat), part = now.flatMap { $0.turn < sheet.parts.count ? sheet.parts[$0.turn] : nil }
        let start = input.arrangement.start, isLoop = start == nil && part != nil, beat = min(max(start.map { moment.beat - $0 } ?? part.map { $0.start + max(now!.beat, 0) } ?? 0, 0), sheet.length)
        let step = moment.isPlaying ? seconds * tempo : 0
        if let old = place {
            var jump = beat - old.beat - step
            if isLoop { jump -= (jump / max(now!.length, 1)).rounded() * max(now!.length, 1) }
            place = (beat, abs(jump) < 0.5 ? old.since + step : 0)
        } else {
            place = (beat, Song.beats)
        }
        if let part, way.value < 0.5 { page = SongSheet.Window(start: part.start + ((beat - part.start) / Song.beats + 1e-9).rounded(.down) * Song.beats, span: Song.beats) }

        // The names wait where it is going, so it doesn't take its time for the last few points.
        let left = 1 - min(max(way.value, 0), 1), wanted = song.window(), window = page.moved(toward: wanted, by: 1 - left * left * 1.01 / (left + 0.01)), frame = timeline.layout.frame, scale = size.y / Double(timeline.layout.size.height)
        needle.x = window.x(of: beat, in: frame)
        needle.light = moment.beat < 0 && !isLoop ? 0.4 : 1
        let away = max(frame.minX - needle.x, needle.x - frame.maxX)
        if away > 0 { needle.light *= max(0, 1 - away / 3) }

        picture = SheetPicture()
        picture.uniforms = SheetUniforms(
            size: SIMD2<Float>(size), left: Float(frame.minX * scale), right: Float(frame.maxX * scale), start: Float(window.start), beat: Float(frame.width * scale / window.span), scale: Float(scale),
            needle: Float(beat), since: Float(place!.since), round: Float(isLoop ? part!.start : 0), length: Float(isLoop ? now!.length : 0), seconds: Float(1 / tempo),
            live: Float(live), rest: 0.2, time: Float(time.truncatingRemainder(dividingBy: 1000))
        )
        for spot in flashes.keys { flashes[spot]! *= exp(-3.2 * seconds) }
        flashes = flashes.filter { $0.value > 0.01 }

        let heard = input.arrangement.tracks(at: moment.beat), known = Set(input.takes.keys).union(input.audio.keys)
        for lane in input.lanes {
            let blocks = sheet.lanes[lane] ?? [], track = heard[lane] ?? song.tracks[lane], open = timeline.openness(of: lane)
            let goal = input.muted.contains(lane) || track?.mix.isMuted == true ? 0.2 : min(max(pow(10, (track?.mix.level ?? 0) / 40), 0.2), 1.2)
            if isCalm || last == nil { dim[lane.rawValue] = goal } else { dim[lane.rawValue] += (goal - dim[lane.rawValue]) * (1 - exp(-9 * seconds)) }
            var drawn = SheetPicture.Lane()
            var key = LaneScore.Key(lane: lane, blocks: blocks, tempo: sheet.tempo, rows: timeline.rows(of: lane))
            if blocks.contains(where: { $0.vocal != nil || $0.clip != nil }) {
                key.known = Set(blocks.flatMap { [$0.vocal?.take, $0.clip?.audio].compactMap(\.self) }).intersection(known)
                key.harmonies = blocks.map { block in block.vocal == nil ? Harmony() : song.harmonies.indices.contains(sheet.part(at: block.start)) ? song.harmonies[sheet.part(at: block.start)] : Harmony() }
            }
            if scores[lane]?.key != key { scores[lane] = (key, LaneScore(key, takes: input.takes, audio: input.audio, with: &book)) }
            let score = scores[lane]!.score, looks = lane.noteLook, rect = timeline.layout.lane(lane), view = timeline.view(of: lane)
            (drawn.score, drawn.seen) = (score, score.seen(in: window))
            drawn.values = SheetLane(
                color: lane.look.color, middle: Float(rect.midY * scale), height: Float(rect.height * scale), light: Float(dim[lane.rawValue]), squeeze: timeline.squeeze(of: lane),
                open: open, center: Float(view.middle), row: Float(view.row * scale), cool: looks.cool, hot: looks.hot,
                turning: (track?.amount(of: .rotary) ?? 0) > 0.05 ? 1 : 0, glow: 0, count: Int32(score.light.count)
            )
            if case .agent(lane) = input.attention { drawn.values.glow = Float(0.16 + 0.12 * sin(time * 3.4)) }

            let index = Int32(picture.lanes.count)
            if isWanted, let idea = song.idea?.lanes[lane] {
                let light = Float(0.5 * min(max(way.value, 0), 1))
                drawn.panes += idea.filter { $0.end > window.start && $0.start < window.end }.map { SheetPane(from: Float($0.start), to: Float($0.end), light: light, edge: 0, glow: 0, lane: index, isDark: 1) }
            }
            for block in blocks where block.end > window.start && block.start < window.end {
                let spot = Sheet.Spot(lane, at: block.start), glow = (song.touched == spot ? 0.35 : 0) + 0.8 * (flashes[spot] ?? 0)
                drawn.panes.append(SheetPane(from: Float(block.start), to: Float(block.end), light: 1, edge: song.picked.contains(spot) ? 1 : 0, glow: Float(glow), lane: index, isDark: 0))
            }
            if let singer = input.singer, singer.lane == lane { drawn.live = sung(by: singer, at: moment, beat: beat, look: score.look, isHere: input.attention == .hum, seconds: seconds) }
            picture.lanes.append(drawn)
        }
        if input.singer == nil { voice = Spring(0) }
        last = song
    }

    /// Blocks light up when somebody else has changed them.
    private mutating func notice(_ new: SongSheet) {
        guard let last, !new.isHeld, !last.isHeld, new.sheet.lanes != last.sheet.lanes, share.value > 0.5 else { return }
        for (lane, blocks) in new.sheet.lanes {
            let old = last.sheet.lanes[lane] ?? []
            guard blocks != old else { continue }
            let before = Set(old)
            for block in blocks where !before.contains(block) { flashes[Sheet.Spot(lane, at: block.start)] = 1 }
        }
    }

    /// The line of somebody who hums, in white, up to the needle.
    private mutating func sung(by singer: StageInput.Singer, at moment: Moment, beat: Double, look: LaneLook, isHere: Bool, seconds: Double) -> [SheetNote] {
        voice.move(to: isHere ? 1 : 0, speed: 6, over: seconds)
        guard voice.value > 0.004 else { return [] }
        let readings = singer.hum.hum.sung, octaves = Double(Hum.octaves(readings.compactMap(\.pitch), to: singer.middle)), shift = beat - moment.beat + singer.from
        let looks = Lane.lead.noteLook, light = Float(voice.value)
        return zip(readings, readings.dropFirst()).compactMap { here, next in
            guard let from = here.pitch, let to = next.pitch, next.beat - here.beat < 0.5, here.beat + shift >= 0 else { return nil }
            let heights = [from, to].map { min(max(look.height(of: $0 + octaves) / look.rowHeight * look.flatRow, -0.36), 0.36) }
            return SheetNote(
                from: Float(here.beat + shift), to: Float(next.beat + shift), height: heights[0], end: heights[1], row: Float(from + octaves), last: Float(to + octaves),
                radius: looks.radius, tail: looks.radius, cool: looks.cool, hot: looks.hot * 2, flash: 0, light: light, strike: Float(here.beat + shift), limit: 1e6, gap: 16, kind: Int32(SheetNoteLine)
            )
        }
    }
}
