import Foundation
import HeliumSong
import HeliumStageTypes
import simd

/// Turns the song and the clock into pictures.
///
/// Nearly everything in a picture follows from where the song is. Only what has weight is remembered from one picture
/// to the next: the camera, the dimming of muted lanes, and the sparks.
public struct StageDirector {
    public private(set) var frame = StageFrame()

    private var time = 0.0
    private var idleBeat = 28.86
    private var last: (input: StageInput, moment: Moment)?
    /// The song that was here before, with the needle where it was.
    private var fading: (input: StageInput, lines: Lines, moment: Moment, needle: Double, seconds: Double)?

    /// The first picture looks from higher up and further round, and settles from there.
    private var pose = PoseSprings(.lying, pitch: 38, yaw: -50)
    private var nest = Nest(), timeline = Timeline()
    /// The beat in the middle of the timeline. The ring turns under a needle that stays at the front instead.
    private var page: Double?
    /// Where the needle is, in turns from the middle of the picture.
    private var needle = 0.0, needleLight = Spring(0)
    /// While an old song is being drawn: how far its needle is from that of the new one, and for how many seconds it has been over.
    private var past: (late: Float, seconds: Double) = (0, 0)
    private var live = Spring(0), exposure = Spring(0), headroom = Spring(1)
    /// Where the picture hangs or last hung, how far it is on its way there, and whether there is a room around it.
    private var place = Corners.full, wall = Spring(0), hasRoom = false
    /// What the person set for the wall.
    private var brightness = Spring(1), motion = Spring(1)
    private var voice = VoiceSprings()
    private var workedOn: Lane?
    private var singing: Singing?
    /// The line that has become a track like any other.
    private var settled: LiveHum?
    private var turned = SIMD2<Double>.zero, rest = 0.0
    private var dim = [Double](repeating: 1, count: Lane.allCases.count)
    private var sparks: [Spark] = []
    private var random = SparkRandom()
    private var lines = Lines()
    /// What comes next on each lane. When somebody decides otherwise, it goes away again.
    private var coming: [Lane: (page: TrackState.Page, light: Spring)] = [:]
    private var cover = [Float](repeating: 0, count: Int(StageLightWidth))

    /// The looks beside the ring, and whether the ring is to be seen at all.
    private var looks: LookDirector?, drawsRing = true
    /// On the way between one of them and the timeline.
    private var passage = Passage()
    /// What was to be seen below a sound when that came.
    private var ground: StageInput.View?
    /// The song from start to end, in the place of the flat ring, and the pages that a song of other lengths has for it.
    private var sheet = SheetStage()
    private var sound = SoundStage()
    private var pages: (song: Arrangement, around: Double, shown: Arrangement)?
    /// What is sung or played as one line right now, for them. There is no list while nobody needs it.
    private var heard: [HeardLine]?
    /// How far the person has turned the picture, in degrees.
    private var hand = (across: Spring(0), up: Spring(0))

    public init() {}

    /// `seconds` is the time since the picture before this one, and `size` is in pixels.
    public mutating func update(_ whole: StageInput, clock: Moment, seconds: Double, size: SIMD2<Double>) {
        var input = whole
        input.arrangement = paged(whole.arrangement, around: clock.beat)
        let since = seconds, seconds = min(max(seconds, 0), 0.1)
        time += seconds
        let corners = hang(input, seconds: seconds), motion = input.isCalm ? 0 : motion.value, aspect = Double(corners.size(on: CGSize(width: size.x, height: size.y)).aspect)
        var looks = looks ?? LookDirector(input.view == .timeline ? .ring : input.look)
        let isThere = travel(&input, &looks, over: seconds)
        drawsRing = looks.shows(.ring) || passage.isUnderWay
        heard = looks.showsOnlyRing ? nil : []

        var moment = clock
        let straight = passage.isUnderWay ? passage.way : !isThere ? pose.value.flat : input.view == .timeline ? 1 : 0
        if input.isIdle {
            // Only the ring turns by itself. In the timeline, notes that move are notes that play.
            moment = Moment(beat: idleBeat, isPlaying: input.view == .ring)
            idleBeat += seconds * moment.beatsPerSecond * (1 - straight)
        } else if moment.beat < 0 {
            // While the song counts in, the needle of the timeline waits at the start.
            moment.beat = min(moment.beat * (1 - straight), -1e-4)
        }
        if let last, last.input.take != input.take { (fading, lines, coming) = ((last.input, lines, last.moment, needle, 0), lines.withoutPeople, [:]) }

        if input.isCalm {
            (live.value, exposure.value) = (moment.isPlaying ? 1 : 0, 1)
        } else {
            live.move(to: moment.isPlaying ? 1 : 0, speed: 6, over: seconds)
            exposure.move(to: 1, speed: 2.2, over: seconds)
        }
        headroom.move(to: Double(input.headroom), speed: 3, over: seconds)     // the display changes its mind in jumps

        aim(input, seconds: seconds, motion: motion, size: size, aspect: aspect, isThere: isThere)
        unroll(input, at: moment, in: whole.arrangement, seconds: seconds, size: size)
        var wanted = whole
        wanted.view = input.view
        sheet.update(
            wanted, at: moment, live: live.value, timeline: timeline, isFlat: timeline.flat > 0.985 && !passage.isUnderWay,
            isHeld: ground != nil || passage.isUnderWay && sheet.coversAll, isThere: isThere, time: time, seconds: seconds, size: size
        )
        if sheet.coversAll { drawsRing = false }
        if sheet.share.value > 0.5 { point(at: sheet.needle, size: size) }
        let sliding = input.isCalm || last == nil ? nil : seconds, scenery = scenery(at: moment, needle: needle)
        var tracks = Lane.allCases.compactMap { TrackState($0, in: input.arrangement, at: moment) }
        nest.hold(rings(for: tracks, input), over: sliding)
        for index in tracks.indices {
            foresee(&tracks[index], in: scenery, over: sliding)
            gather(&tracks[index], &lines, input, in: scenery, tempo: moment.beatsPerSecond * 60, over: sliding)
        }
        follow(input, &tracks, at: moment, seconds: seconds)
        let dark = dark
        for track in tracks {
            let lane = track.lane.rawValue, light = input.muted.contains(track.lane) || track.track.mix.isMuted ? dark : Self.light(of: track.track.mix)
            dim[lane] += (light - dim[lane]) * (1 - exp(-9 * seconds))
        }
        let kicks = kicks(in: tracks, at: moment), thump = moment.isPlaying ? exp(-9 * (kicks.first?.age ?? 9)) * motion : 0

        frame.clear()
        frame.exposure = Float(exposure.value * brightness.value)
        frame.headroom = Float(headroom.value)
        frame.uniforms.time = Float(time)
        frame.uniforms.loop = Float(Song.beats / moment.beatsPerSecond)
        frame.uniforms.live = Float(live.value)
        ripple(kicks, strength: 0.26 * (0.4 + 0.6 * min(motion, 1)))

        // Whatever two songs have in common stays as bright as it was while one gives way to the other.
        let old = fading.map { exp(-4 * ($0.seconds + seconds)) } ?? 0
        for track in tracks { add(track, at: moment, in: scenery, thump: thump, fade: 1 - old) }
        addSinging(tracks, at: moment, in: scenery, thump: thump)
        addVoice(input, tracks, seconds: seconds, isThere: isThere)
        let heard = heard
        self.heard = nil                                                          // the looks let go of an old song in their own way
        fadeOut(old, seconds: seconds)

        if drawsRing, let last, last.input.take == input.take, moment.isPlaying, !input.isCalm {
            strike(tracks, from: last.moment.beat, to: moment.beat, muted: input.muted)
            sparkle(input, seconds: seconds)
        }
        fly(seconds: seconds)

        let hasJumped = last.map { $0.input.take != input.take || abs(moment.beat - $0.moment.beat - (moment.isPlaying ? since * moment.beatsPerSecond : 0)) > 0.5 } ?? false
        let seen = heard.map { hear(tracks, $0, input, at: moment, seconds: seconds, motion: motion, size: size, aspect: aspect) }
        frame.layers = looks.layers(at: seen, hasJumped: hasJumped)
        frame.passage = nil
        if passage.isUnderWay, var look = frame.layers.first {
            // The look and the timeline lie on top of each other, and the last step of the renderer takes from each what is to be seen of it.
            let way = passage.way, isPlain = input.isCalm, share = isPlain ? smooth(0, 1, way) : 1
            look.share *= isPlain ? 1 - share : 1
            frame.layers = [look, StageFrame.Layer(look: .ring, share: share, picture: sheet.coversAll ? .sheet(sheet.picture) : .ring)]
            if !isPlain {
                frame.passage = StagePassage(look, way: way, layout: timeline.layout, size: size)
                frame.needle.light *= Float(smooth(0.80, 1, way))
            }
        } else if sheet.isSeen, input.view == .timeline || timeline.flat > 0.9 {
            let share = sheet.coversAll ? 1 : min(max(sheet.share.value, 0), 1), layer = StageFrame.Layer(look: .ring, share: share, picture: .sheet(sheet.picture))
            frame.layers = share == 1 ? [layer] : [StageFrame.Layer(look: .ring, share: 1 - share, picture: .ring), layer]
        }
        sound.update(passage.isUnderWay ? nil : input.sound, isCalm: input.isCalm, now: ProcessInfo.processInfo.systemUptime, time: time, seconds: seconds, size: size, scale: size.y / Double(timeline.layout.size.height))
        if sound.isSeen {
            let share = sound.coversAll ? 1 : min(max(sound.share.value, 0), 1), layer = StageFrame.Layer(look: .ring, share: share, picture: .sheet(sound.picture))
            var old = frame.layers.last ?? layer
            old.share = 1 - share
            frame.layers = share == 1 ? [layer] : [old, layer]
            frame.needle.light *= Float(1 - share)
        }
        self.looks = looks
        last = (input, moment)
    }

    // MARK: - From one view to the other

    /// Finds the way from what there is to what somebody wants to see. Answers whether everything has to be in its place at once, because
    /// nobody sees it move.
    private mutating func travel(_ input: inout StageInput, _ looks: inout LookDirector, over seconds: Double) -> Bool {
        let isStraight = input.view == .timeline
        if sound.coversAll || last == nil && isStraight && input.look != .ring {
            (passage, ground) = (Passage(), nil)
            looks.show(isStraight ? .ring : input.look)
            return true
        }
        if passage.isUnderWay {
            // A sound waits until there is one picture that it can take the place of. That takes no longer than it has to.
            let isWaitedFor = input.sound != nil, goesOn = isWaitedFor ? passage.goesToTimeline : isStraight
            if goesOn != isStraight { input.view = goesOn ? .timeline : .ring }
            guard passage.move(toTimeline: goesOn, over: isWaitedFor ? seconds * 2.5 : seconds, isCalm: input.isCalm) else { return false }
            passage = Passage()
            if goesOn { looks.show(.ring) }
            return !goesOn
        }
        // While a sound comes or goes, what lies below it holds still.
        if let last, input.sound != nil || sound.isSeen {
            let held = ground ?? last.input.view
            (ground, input.view) = (held, held)
            looks.move(to: held == .timeline ? .ring : input.look, over: seconds)
            return false
        }
        ground = nil
        if isStraight, let look = looks.only, look != .ring {
            passage = Passage(look, fromTimeline: false)
            return true
        }
        if !isStraight, input.look != .ring, looks.showsOnlyRing, timeline.flat > 0.985 {
            // If the song is about to open or to close, that comes first.
            guard !sheet.isSeen || sheet.coversAll else { return false }
            passage = Passage(input.look, fromTimeline: true)
            looks.show(input.look)
            return true
        }
        // A look that is still giving way to another one has to be gone before anybody can leave that.
        let isWaiting = isStraight && !looks.shows(.ring)
        looks.move(to: isWaiting ? looks.goal : isStraight ? .ring : input.look, over: seconds, inHaste: isWaiting)
        if isWaiting { input.view = .ring }
        return false
    }

    /// Everything that a look beside the ring needs to know.
    private func hear(
        _ tracks: [TrackState], _ lines: [HeardLine], _ input: StageInput, at moment: Moment,
        seconds: Double, motion: Double, size: SIMD2<Double>, aspect: Double
    ) -> LookMoment {
        var look = LookMoment()
        (look.seconds, look.time) = (seconds, time)
        look.size = SIMD2(aspect, 1) * size.y / input.scale
        look.scale = size / look.size
        (look.beat, look.secondsPerBeat, look.live) = (moment.beat, 1 / moment.beatsPerSecond, live.value)
        look.tracks = tracks.map { HeardTrack($0, presence: $0.presence * share(of: $0.lane), at: moment, live: live.value) }
        (look.lines, look.harmony) = (lines, input.arrangement.harmony(at: moment.beat))
        (look.isTalking, look.isHumming) = (input.attention == .voice, input.attention == .hum)
        if case .agent = input.attention { look.isThinking = true }
        (look.level, look.head) = (voice.level.value, voice.head)
        look.turn = SIMD2(hand.across.value, hand.up.value) * .pi / 180
        // On a wall somebody can also press next to the picture, where there is nothing to touch.
        let place = input.press.place, isOnPicture = (0...1).contains(place.x) && (0...1).contains(place.y)
        if isOnPicture, let last, input.press.count != last.input.press.count { look.press = place * look.size }
        (look.motion, look.isCalm, look.onWall) = (motion, input.isCalm, wall.value)
        if passage.isUnderWay, !input.isCalm { (look.passage, look.layout) = (passage.way, timeline.layout) }
        return look
    }

    /// A quieter track shines less.
    private static func light(of mix: Mix) -> Double { min(max(pow(10, mix.level / 40), 0.2), 1.2) }

    /// What is left of a muted track. In the timeline its notes can still be read.
    private var dark: Double { 0.07 + 0.13 * (passage.isUnderWay ? passage.way : pose.value.flat) }

    /// How much of a track the looks beside the ring show. What is muted leaves them, instead of staying there dimly.
    private func share(of lane: Lane) -> Double { max(dim[lane.rawValue] - dark, 0) / (1 - dark) }

    // MARK: - The wall

    /// The picture moves to its place on the wall, or back to fill the view. Answers where its corners are now.
    private mutating func hang(_ input: StageInput, seconds: Double) -> Corners {
        if let corners = input.wall { (place, hasRoom) = (corners, input.hasRoom) }
        let goal = input.wall == nil ? 0.0 : 1, isThere = last == nil || input.isCalm
        if isThere { (wall, brightness, motion) = (Spring(goal), Spring(input.brightness), Spring(input.motion)) }
        wall.move(to: goal, speed: 5, over: seconds)
        brightness.move(to: input.brightness, speed: 9, over: seconds)
        motion.move(to: input.motion, speed: 9, over: seconds)
        if abs(wall.value - goal) < 0.0005 { wall = Spring(goal) }

        let way = wall.value, corners = Corners.full.moved(toward: place, by: way), soft = min(max(way * 8, 0), 1), back = corners.toView.inverse
        frame.toPicture = simd_float3x3(SIMD3<Float>(back.columns.0), SIMD3<Float>(back.columns.1), SIMD3<Float>(back.columns.2))
        frame.feather = Float(0.16 * soft * soft * (3 - 2 * soft))
        frame.room = hasRoom ? Float(way) : 0
        frame.middle = SIMD2<Float>((corners.topLeft + corners.topRight + corners.bottomRight + corners.bottomLeft) / 4)
        frame.height = Float(corners.size(on: CGSize(width: 1, height: 1)).height)
        return corners
    }

    // MARK: - Camera and floor

    /// `aspect` is how wide the picture is for its height. On a wall that is not the shape of the view.
    private mutating func aim(_ input: StageInput, seconds: Double, motion: Double, size: SIMD2<Double>, aspect: Double, isThere: Bool) {
        if let last { turned += input.drag - last.input.drag }
        if input.isDragging { rest = 1.4 } else { rest -= seconds }
        let isStraight = input.view == .timeline || passage.isUnderWay || sheet.isSeen && !isThere
        if rest < 0 || isStraight { turned = .zero }
        var goal = switch input.attention { case .voice: Pose.standing; case .hum: Pose.humming; case .music, .agent: Pose.lying }
        // Before the ring rolls up again, the sheet makes way for it.
        if isStraight { goal = .timeline }
        turned.y = min(max(turned.y, min(1 - goal.pitch, 0)), 86 - goal.pitch)
        goal.pitch += turned.y
        goal.yaw += turned.x
        let turning = rest > 0 ? 9 : 3.4
        pose.move(to: goal, turning: turning, over: input.isCalm || isThere ? nil : seconds)
        hand.across.move(to: turned.x, speed: turning, over: seconds)
        hand.up.move(to: turned.y, speed: turning, over: seconds)

        let now = pose.value, sway = motion * (1 - now.flat) * .pi / 180, points = CGSize(width: size.x / input.scale, height: size.y / input.scale)
        timeline.move(to: input.open, lanes: input.lanes, flat: now.flat, in: points, over: input.isCalm || now.flat == 0 || isThere && timeline.flat == 0 ? nil : seconds)
        var camera = now.camera
        camera.hang(by: wall.value)
        camera.pitch += sin(time * 0.16 + 1) * 1.1 * sway
        camera.yaw += sin(time * 0.21) * 3.2 * sway
        camera.slide = (timeline.layout.frame.midX / points.width - 0.5) * now.flat
        // Half unrolled, the strips need more room than the ring or the timeline does. The camera steps back for them on the way.
        let near = max(camera.height, camera.width / aspect)
        let widest = timeline.widest * 1.04 / (1 - 2 * abs(camera.slide))
        camera.height = near + max(widest / aspect - Pose.timeline.height, 0) * 4 * now.flat * (1 - now.flat)
        let view = camera.view(aspect: aspect)
        frame.uniforms.viewProjection = view.viewProjection
        frame.uniforms.eye = view.eye
        frame.uniforms.ring = now.ring
        frame.uniforms.lift = [0, Float(now.lift), 0]
        frame.uniforms.fog = [view.distance - 1, Float(now.fog)]
        frame.uniforms.sheen = 1
        frame.uniforms.pointScale = Float(size.y / 820)
    }

    /// The ring straightens out into the timeline. Meanwhile the needle leaves the front, and the notes come to rest.
    private mutating func unroll(_ input: StageInput, at moment: Moment, in song: Arrangement, seconds: Double, size: SIMD2<Double>) {
        let flat = timeline.flat, half = Song.beats / 2, round = 2 * .pi * STAGE_RADIUS, now = max(moment.beat, 0)
        // A page begins where its section does, or a whole number of pages later.
        let first = song.place(at: now).map { now - $0.beat } ?? 0
        if input.view == .ring, flat < 0.0005 {
            page = nil
        } else if flat > 0.998 {
            // Also when the timeline is about to leave. A whole song makes way first, and until then the needle goes on.
            page = first + ((now - first) / Song.beats + 1e-9).rounded(.down) * Song.beats + half
        } else if page == nil || last?.input.take != input.take {
            page = first + ((now - first - half) / Song.beats).rounded() * Song.beats + half
        }
        needle = page.map { (moment.beat - $0) / Song.beats * Double(flat) } ?? 0

        frame.uniforms.unroll = flat
        frame.uniforms.needle = Float(needle)
        frame.uniforms.length = round + (timeline.length - round) * flat
        frame.uniforms.thickness = 0.0042 - 0.0012 * flat
        frame.uniforms.stout = 1
        // On the way, the gaps between the strips open from nothing. While a gap is thinner than a pixel, strips that end sharply would
        // make a row of dots of it, so the light of the glass takes a pixel and a half to end. The ring and the timeline are sharp.
        frame.uniforms.soft = Float(1.5 * Camera.opening / size.y * smooth(0.02, 0.4, Double(4 * flat * (1 - flat))))
        frame.uniforms.rest = 0.034 + 0.166 * flat
        frame.uniforms.wet = 0.40 * (1 - flat) * (1 - flat)

        needleLight.move(to: input.isIdle ? 0 : 1, speed: 8, over: seconds)
        let lanes = timeline.layout.frame, scale = size.y / Double(timeline.layout.size.height), way = max(0, 1 - (1 - Double(flat)) * 12)
        frame.needle = StageNeedle(
            x: Float((lanes.midX + needle * lanes.width) * scale), top: Float((lanes.minY - 12) * scale), bottom: Float((lanes.maxY + 6) * scale),
            width: Float(1.5 * scale), light: Float(min(max(needleLight.value, 0), 1) * way * way)
        )
    }

    /// The needle on the sheet, which can show any part of the song.
    private mutating func point(at needle: (x: Double, light: Double), size: SIMD2<Double>) {
        let scale = size.y / Double(timeline.layout.size.height)
        frame.needle.x = Float(needle.x * scale)
        frame.needle.light = Float(min(max(needleLight.value, 0), 1) * needle.light)
    }

    /// One turn of the ring is sixteen beats. It shows a song of other lengths page by page.
    private mutating func paged(_ song: Arrangement, around beat: Double) -> Arrangement {
        if let pages, pages.song == song, abs(pages.around - beat) < Song.beats / 2 { return pages.shown }
        pages = (song, beat, song.paged(around: beat))
        return pages!.shown
    }

    /// Seconds since each of the last kicks, newest first, and how bright their track is.
    private func kicks(in tracks: [TrackState], at moment: Moment) -> [(age: Double, light: Double)] {
        var all: [(age: Double, light: Double)] = []
        for track in tracks where dim[track.lane.rawValue] > 0.1 {
            for leaf in TrackState.Leaf.allCases {
                for note in track[leaf]?.track.notes ?? [] where note.drum == .kick {
                    let since = (moment.beat - note.beat).wrapped(to: Song.beats)
                    if track.wasHeard(leaf, at: moment.beat - since) { all.append((since / moment.beatsPerSecond, dim[track.lane.rawValue])) }
                }
            }
        }
        // Those that are struck together are one.
        return all.sorted { $0.age < $1.age }.reduce(into: []) { kicks, kick in
            if let last = kicks.last, kick.age - last.age < 0.02 { kicks[kicks.count - 1].light = max(last.light, kick.light) } else { kicks.append(kick) }
        }
    }

    /// Each kick sends a ring across the water.
    private mutating func ripple(_ kicks: [(age: Double, light: Double)], strength: Double) {
        frame.uniforms.rippleColor = [0.86, 0.40, 0.50]
        withUnsafeMutableBytes(of: &frame.uniforms.ripples) { bytes in
            let ripples = bytes.bindMemory(to: SIMD4<Float>.self)
            for index in ripples.indices { ripples[index] = [0, 0, 1, 0] }
            for (index, (age, bright)) in kicks.prefix(ripples.count).enumerated() where age < 3.2 {
                let rise = min(age / 0.06, 1), light = strength * bright * exp(-age * 1.35) * rise * rise * (3 - 2 * rise)
                ripples[index] = [Float(0.74 + age * 1.02), Float(light), Float(0.006 + age * 0.008), 0]
            }
        }
    }

    // MARK: - Tracks

    /// What there is to see of a song around a moment.
    private func scenery(at moment: Moment, needle: Double) -> Scenery { Scenery(now: moment.beat, middle: moment.beat - needle * Song.beats, flat: Double(timeline.flat)) }

    /// Everything that needs a ring of its own, now or as the song goes on.
    private func rings(for tracks: [TrackState], _ input: StageInput) -> Set<Lane> {
        var lanes = Set(tracks.map(\.lane))
        if let fading { lanes.formUnion(Lane.allCases.filter { TrackState($0, in: fading.input.arrangement, at: fading.moment) != nil }) }
        if let singing { lanes.insert(singing.singer.lane) }
        if case .agent(let lane?) = input.attention { lanes.insert(lane) }
        return lanes
    }

    /// What comes next is there before it gets to the far side of the ring. If somebody only now decides that it comes, or that it
    /// doesn't, it fades.
    private mutating func foresee(_ track: inout TrackState, in scenery: Scenery, over seconds: Double?) {
        let lane = track.lane
        if let next = track.next {
            if coming[lane]?.page.from != next.from { coming[lane] = (next, Spring(seconds == nil || next.from >= scenery.start + Song.beats - 0.5 ? 1 : 0)) }
            coming[lane]!.page = next
            coming[lane]!.light.move(to: 1, speed: 12, over: seconds ?? 0)
        } else if var old = coming[lane] {
            old.light.move(to: 0, speed: 12, over: seconds ?? 0)
            coming[lane] = old.page.from > scenery.now && old.light.value > 0.004 && seconds != nil ? old : nil
        }
        (track.next, track.foresight) = (coming[lane]?.page, min(max(coming[lane]?.light.value ?? 1, 0), 1))
    }

    /// Finds the lines on a track, and its place among the rings.
    private func gather(_ track: inout TrackState, _ lines: inout Lines, _ input: StageInput, in scenery: Scenery, tempo: Double, over seconds: Double?) {
        lines.gather(&track, input, in: scenery, tempo: tempo, over: seconds)
        track.page.look = nest.look(track.page.look, on: track.lane)
        if let look = track.before?.look { track.before?.look = nest.look(look, on: track.lane) }
        if let look = track.next?.look { track.next?.look = nest.look(look, on: track.lane) }
    }

    /// The rings draw aside to make room for words.
    private func radius(of look: LaneLook) -> Float {
        look.radius + (0.80 + (look.radius - 0.49) * 0.392 - look.radius) * Float(pose.value.open)
    }

    /// Where a lane's strip is. A new lane's ring grows out of the middle.
    private func place(_ look: LaneLook, on lane: Lane, growth: Double = 1) -> LanePlace {
        let radius = radius(of: look), start = min(radius - 0.07, 0.42)
        return timeline.place(look, on: lane, radius: start + (radius - start) * Float(growth), thickness: nest.thickness)
    }

    /// Every ring dips a little on the kick.
    private func dip(_ look: LaneLook, thump: Double) -> Float { -Float(thump) * 0.030 * (1.15 - radius(of: look)) * (1 - timeline.flat) }

    /// The point under the needle, as high up a strip. The shaders bend all of the strips like this.
    private func underNeedle(_ place: LanePlace, height: Float, up: Float) -> SIMD3<Float> {
        let u = frame.uniforms, bend = max(1 - u.unroll, 1e-4) / STAGE_RADIUS, angle = bend * u.needle * u.length, h = sin(angle / 2)
        let normal = SIMD2(sin(angle), -cos(angle)), tilt = u.unroll * .pi / 2
        let point = SIMD2(sin(angle) / bend, 2 * h * h / bend - STAGE_RADIUS * (1 - u.unroll)) + normal * (place.offset - up * sin(tilt))
        return u.ring * SIMD3(point, height + up * cos(tilt)) + u.lift
    }

    private mutating func add(_ track: TrackState, at moment: Moment, in scenery: Scenery, thump: Double, fade: Double) {
        let lane = track.lane, open = timeline.openness(of: lane), presence = Float(track.presence * fade)
        var place = place(track.look, on: lane, growth: track.growth)
        if !track.track.instrument.playsNotes { place.foot = timeline.foot(of: lane) }
        let height = dip(track.look, thump: thump), strength = presence * Float(dim[lane.rawValue])
        if drawsRing {
            frame.glass.append(StageGlass(offset: place.offset, height: height, halfHeight: place.halfHeight, alpha: presence * max(Float(track.shine), open), lane: Float(nest.index(of: lane))))
            for index in cover.indices { cover[index] = 0 }
        }
        for leaf in TrackState.Leaf.allCases {
            guard let page = track[leaf] else { continue }
            place.look = page.look
            if leaf != .now || singing?.isOn(track) != true {
                // The notes of a melody come out of its line when the track is open.
                add(page.lines, leaf, of: track, at: moment, in: scenery, place, height: height, strength: strength * (lane.isLine && page.track.vocal == nil && page.track.clip == nil ? 1 - 0.65 * open : 1))
            }
            guard drawsRing, !lane.isLine || open > 0.01 else { continue }
            for note in page.track.notes { add(note, leaf, of: track, at: moment, in: scenery, place, height: height, strength: strength * (lane.isLine ? open : 1)) }
        }
        if drawsRing { lightLane(track) }
    }

    private mutating func add(_ note: Note, _ leaf: TrackState.Leaf, of track: TrackState, at moment: Moment, in scenery: Scenery, _ place: LanePlace, height: Float, strength: Float) {
        let noteLook = track.lane.noteLook(of: note), velocity = Float(note.velocity), open = timeline.openness(of: track.lane)
        let since = (moment.beat - note.beat).wrapped(to: Song.beats), wasHeard = track.wasHeard(leaf, at: moment.beat - since)
        let age = since / moment.beatsPerSecond, middle = scenery.place(of: note.beat + note.length / 2), halfLength = Float(note.length / 2 / Song.beats)
        // An open track shows the notes that the needle has yet to write, because they can be edited already.
        let written = track.entrance != .written || leaf == .next || leaf == .now && open > 0 ? 1e4 : Float(min(track.age, 1e4))
        let share = track.entrance != .written ? 1 : leaf == .before ? 1 - open : leaf == .now && open > 0 && !wasHeard ? open : 1

        var instance = StageNote(
            color: place.look.color,
            position: Float(middle / Song.beats - 0.5), halfLength: halfLength,
            offset: place.offset, height: height, row: place.height(of: note),
            radius: place.radius(noteLook.radius),
            flash: wasHeard && age >= past.seconds ? noteLook.flash * velocity * Float(exp(-age * 7.5) * live.value) : 0,
            written: leaf == .before && track.entrance == .written ? -max(written, 1e-3) : written,
            spin: track.turning.map { Float(min($0, 1e4)) } ?? -1,
            cool: noteLook.cool * (0.5 + 0.5 * velocity), hot: noteLook.hot * velocity,
            strength: 0, late: past.late
        )
        // It is played once in every round of the song. The one before and the one after can reach into the picture too.
        let beat = note.beat + ((scenery.start + middle - note.length / 2 - note.beat) / Song.beats).rounded() * Song.beats
        func show(round: Double) {
            let light = track.light(of: leaf, at: beat + round * Song.beats, place: middle + round * Song.beats, in: scenery)
            guard light > 0 else { return }
            instance.strength = strength * share * Float(light)
            if round == 0, leaf != .before || track.entrance != .written { shine(instance) }
            self.show(instance)
        }
        show(round: 0)
        // The timeline has two ends. What crosses one of them goes on at the other, and what only touches it doesn't.
        guard timeline.flat > 0.001, abs(instance.position) + halfLength > 0.5001 else { return }
        let round = instance.position < 0 ? 1.0 : -1
        instance.position += Float(round)
        show(round: round)
    }

    private mutating func show(_ note: StageNote) {
        guard frame.shortNotes.count + frame.longNotes.count < StageFrame.maximumNotes else { return }
        if note.halfLength > 0.04 { frame.longNotes.append(note) } else { frame.shortNotes.append(note) }
    }

    /// Adds one note to how much light there is along its lane.
    private mutating func shine(_ note: StageNote) {
        let width = Float(StageLightWidth), count = Int(StageLightWidth), weight = note.strength * (0.6 + note.flash)
        let first = Int(((note.position - note.halfLength + 0.5) * width - 2).rounded(.down))
        let end = Int(((note.position + note.halfLength + 0.5) * width + 2).rounded(.up))
        cover.withUnsafeMutableBufferPointer { cover in
            for x in first...end {
                let away = max(0, abs((Float(x) + 0.5) / width - 0.5 - note.position) - note.halfLength) * width
                cover[((x % count) + count) % count] += exp(-away * away * 0.4) * weight
            }
        }
    }

    /// Glass is lit by the notes in and next to it, at each angle.
    private mutating func lightLane(_ track: TrackState) {
        let look = track.look, noteLook = track.lane.noteLook, u = frame.uniforms, width = Int(StageLightWidth), row = nest.index(of: track.lane) * width
        let written = track.entrance != .written || timeline.openness(of: track.lane) > 0 ? .infinity : Float(min(track.age, 1e4))
        frame.light.withUnsafeMutableBufferPointer { light in
            for x in 0..<width where cover[x] > 0 {
                let turns = u.needle + past.late + 0.5 - (Float(x) + 0.5) / Float(width), age = (turns - turns.rounded(.down)) * u.loop
                if age > written { continue }
                let cool = noteLook.cool * (exp(-age * 2.6) + 0.34 * exp(-age * 0.62)), hot = noteLook.hot * 0.8 * exp(-age * 5.5)
                light[row + x] += SIMD4(look.color * min(2.4, cover[x]) * ((cool + hot) * u.live + u.rest), 0)
            }
        }
    }

    // MARK: - Lines

    /// The lines on one page of a track, for as far as that is to be seen. Where a page ends, its lines taper off.
    private mutating func add(_ lines: [VoiceLook], _ leaf: TrackState.Leaf, of track: TrackState, at moment: Moment, in scenery: Scenery, _ place: LanePlace, height: Float, strength: Float) {
        guard !lines.isEmpty else { return }
        let isWritten = track.entrance == .written, count = Int(StagePathLength), taper = 0.12
        var seen: [Float]?
        if track.before != nil || track.next != nil || !isWritten {
            seen = (0..<count).map { index in
                let place = scenery.place(of: Double(index) / Double(count) * Song.beats), beat = scenery.start + place
                // What the needle has written over is gone.
                if isWritten, leaf == .before, (moment.beat - beat).wrapped(to: Song.beats) < track.age * moment.beatsPerSecond { return 0 }
                let end = min(isWritten ? taper : abs(beat - track.arrival), track.next.map { abs(beat - $0.from) } ?? taper)
                return Float(track.light(of: leaf, at: beat, place: place, in: scenery) * smooth(0, taper, end))
            }
        }
        draw(lines, color: place.look.color, on: track.lane, written: isWritten && leaf == .now ? Float(min(track.age, 1e4)) : .infinity, seen: seen, at: moment, in: scenery, place, height: height, strength: strength)
    }

    /// `written` is how many seconds ago the needle began to write them. `shine` is how much of their light falls on the glass.
    private mutating func draw(_ lines: [VoiceLook], color: SIMD3<Float>, on lane: Lane, written: Float, seen: [Float]? = nil, at moment: Moment, in scenery: Scenery, _ place: LanePlace, height: Float, strength: Float, shine: Float = 1) {
        // Many people are not brighter than one, only wider. At the needle they would melt into one otherwise.
        let share = 1 / max(lines.reduce(0) { $0 + $1.light }, 1).squareRoot()
        for line in lines where line.light > 0.002 {
            var line = line
            if let seen {
                for index in seen.indices { line.melody.sung[index] *= seen[index] }
                guard line.melody.sung.contains(where: { $0 > 0 }) else { continue }
            }
            draw(line, color: color, on: lane, written: written, at: moment, in: scenery, place, height: height, strength: strength * line.light, shine: shine * share, share: share)
        }
    }

    private mutating func draw(_ line: VoiceLook, color: SIMD3<Float>, on lane: Lane, written: Float, at moment: Moment, in scenery: Scenery, _ place: LanePlace, height: Float, strength: Float, shine: Float, share: Float) {
        let melody = line.melody
        if heard != nil {
            let part = Double(strength) / max(dim[lane.rawValue], 0.01) * self.share(of: lane)
            heard?.append(HeardLine(
                melody, middle: place.look.middle, span: place.look.span, color: color, strength: part, width: Double(line.width), share: Double(share),
                isVoice: lane.family == .vocals, written: Double(written), live: live.value, at: moment
            ))
        }
        guard drawsRing, frame.lines.count < StageFrame.maximumLines else { return }
        let u = frame.uniforms, rest = 0.8 * u.rest + 0.025, count = Int(StagePathLength), row = frame.path.count
        let usual = place.radius(Lane.lead.noteLook.radius * line.width), radius = line.isFile ? place.swell : usual
        // A thick line spreads its light, or a loud file would be a white wall.
        let glow = share * min(usual / radius, 1).squareRoot()
        for index in 0..<count {
            let beat = Double(index) / Double(count) * Song.beats
            let age = Float((moment.beat - beat).wrapped(to: Song.beats) / moment.beatsPerSecond), on = age > written ? 0 : melody.sung[index]
            frame.path.append(StagePathPoint(
                height: place.height(of: Double(melody.pitch[index])),
                light: on * (rest + 3.2 * (exp(-age * 2.6) + 0.4 * exp(-age * 0.6)) * u.live * glow),
                width: on, heat: on * 2.6 * exp(-age * 4.5) * u.live * glow
            ))
        }

        let phase = (scenery.middle / Song.beats).wrapped(to: 1)
        frame.lines.append(StageLine(
            color: color, offset: place.offset, height: height, radius: radius,
            gain: strength, phase: Float(phase), row: Float(row / count), sideways: 0
        ))
        let width = Int(StageLightWidth), first = nest.index(of: lane) * width
        for x in 0..<width {
            let at = ((Double(x) + 0.5) / Double(width) - 0.5 + phase).wrapped(to: 1), point = frame.path[row + min(Int(at * Double(count)), count - 1)]
            frame.light[first + x] += SIMD4(color * (point.light + point.heat) * strength * shine, 0)
        }
    }

    // MARK: - Somebody who hums or sings

    /// A line on its way from a voice to a track.
    private struct Singing {
        var singer: StageInput.Singer
        var readings: [Hum.Reading] = []
        /// How much of it is here, how tall its glass is, and how far it has settled onto the notes.
        var glow = Spring(0), tall = Spring(0), snap = Spring(0)
        /// Where in the glass it is, in semitones. The view follows a voice that goes higher or lower than expected.
        var middle: Spring, span: Spring
        var octaves = 0
        /// The notes have arrived.
        var arrival: Double?

        init(_ singer: StageInput.Singer) {
            self.singer = singer
            (middle, span) = (Spring(singer.lane.look.middle), Spring(singer.lane.look.span))
        }

        func isOn(_ track: TrackState) -> Bool { track.lane == singer.lane && track.arrival > singer.from }

        /// How the lane looks meanwhile, in its place among the others.
        func look(in nest: Nest) -> LaneLook {
            var look = nest.look(singer.lane.look, on: singer.lane)
            let scale = Float(1 + 1.5 * tall.value)
            look.halfHeight *= scale
            look.rowHeight *= scale
            (look.middle, look.span) = (middle.value, span.value)
            return look
        }
    }

    private mutating func follow(_ input: StageInput, _ tracks: inout [TrackState], at moment: Moment, seconds: Double) {
        if let singer = input.singer, singer.hum !== settled, singer.hum !== singing?.singer.hum { singing = Singing(singer) }
        guard var now = singing else { return }
        let lane = now.singer.lane, isHere = input.singer?.hum === now.singer.hum, own = tracks.firstIndex(where: now.isOn)
        now.arrival = own.map { now.arrival ?? tracks[$0].arrival }

        // The camera follows octaves at once, because nobody should see that the line was moved.
        let readings = now.singer.hum.hum.sung, sung = readings.compactMap(\.pitch), octaves = Hum.octaves(sung, to: now.singer.middle)
        if now.readings.contains(where: { $0.pitch != nil }) { now.middle.value += Double(octaves - now.octaves) }
        (now.octaves, now.readings) = (octaves, readings)
        var goal = lane.look
        if let own { goal = tracks[own].look } else if let low = sung.min(), let high = sung.max() { goal = goal.fitting(low: low + Double(octaves), high: high + Double(octaves)) }
        now.middle.move(to: goal.middle, speed: 5, over: seconds)
        now.span.move(to: goal.span, speed: 5, over: seconds)
        now.glow.move(to: isHere ? 1 : 0, speed: 6, over: seconds)
        now.tall.move(to: input.attention == .hum ? 1 : 0, speed: 4, over: seconds)
        now.snap.move(to: own == nil ? 0 : 1, speed: 3.4, over: seconds)
        if own == nil, moment.beat >= now.singer.from { dim[lane.rawValue] = 1 }

        if let own {
            tracks[own].look = now.look(in: nest)
            (tracks[own].presence, tracks[own].growth, tracks[own].before) = (1, 1, nil)
        }
        singing = now
        // Once the needle has been over all of the notes, nothing is left to tell them from any others.
        if let arrival = now.arrival, moment.beat - arrival >= Song.beats { (singing, settled) = (nil, now.singer.hum) }
        if !isHere, now.glow.value < 0.004 { singing = nil }
    }

    private mutating func addSinging(_ tracks: [TrackState], at moment: Moment, in scenery: Scenery, thump: Double) {
        guard let now = singing else { return }
        let lane = now.singer.lane, look = now.look(in: nest), height = dip(look, thump: thump), glow = Float(now.glow.value), snap = Float(now.snap.value)
        let own = tracks.first(where: now.isOn), isVoice = own?.track.vocal != nil, isMelody = lane.isLine && !isVoice
        var place = place(look, on: lane)
        if lane.family == .vocals || isVoice { place.foot = timeline.foot(of: lane) * (own == nil || lane.family == .vocals ? 1 : snap) }
        if drawsRing, own == nil {
            let leaving = Float(tracks.first { $0.lane == lane }?.presence ?? 0)
            frame.glass.append(StageGlass(offset: place.offset, height: height, halfHeight: place.halfHeight, alpha: glow * (1 - leaving), lane: Float(nest.index(of: lane))))
        }
        // It becomes the melody where a melody is a line too, or the voice that was recorded. Elsewhere it makes way for the notes.
        let line = VoiceLook(melody: Melody(now.readings, octaves: now.octaves, start: now.singer.from, until: moment.beat, count: Int(StagePathLength)))
        var voices = [line], strength = glow * Float(dim[lane.rawValue])
        if let goal = own?.page.lines, !goal.isEmpty { voices = VoiceLook.blend(voices, goal, by: snap) } else { strength *= 1 - snap }
        if isMelody { strength *= 1 - 0.65 * timeline.openness(of: lane) }
        let white = Lane.vocals.look.color, color = isVoice || isMelody ? white + (look.color - white) * snap : white
        draw(voices, color: color, on: lane, written: .infinity, at: moment, in: scenery, place, height: height, strength: strength, shine: 0.35 + 0.65 * snap)
    }

    /// A voice throws sparks for as long as it lasts, more of them the louder it is.
    private mutating func sparkle(_ input: StageInput, seconds: Double) {
        guard input.attention == .hum, let now = singing, let pitch = now.readings.last?.pitch else { return }
        let level = Float(min(max(input.voice(), 0), 1)), place = place(now.look(in: nest), on: now.singer.lane)
        guard sparks.count < StageFrame.maximumSparks, random.next(in: 0...1) < Float(seconds) * (8 + 50 * level) else { return }
        let origin = underNeedle(place, height: 0, up: place.height(of: pitch + Double(now.octaves))), angle = random.next(in: 0...(2 * .pi)), speed = random.next(in: 0.02...0.12)
        sparks.append(Spark(
            position: origin, velocity: [cos(angle) * speed, random.next(in: 0.10...(0.22 + 0.25 * level)), sin(angle) * speed],
            color: Lane.vocals.look.color, size: random.next(in: 0.8...1.8), age: 0, life: random.next(in: 0.5...1.2)
        ))
    }

    /// Where the light runs that shows which track an agent works on: along the ring, or along the lower edge of a lane.
    private func edge(of lane: Lane) -> Double {
        let place = place(nest.look(lane.look, on: lane), on: lane)
        return Double(place.offset + place.halfHeight * place.flat + STAGE_RADIUS)
    }

    /// The voice: a circle of white light that moves as you speak, or a comet on its way round while an agent works. An
    /// empty song has nothing else to show, so there it waits for you.
    private mutating func addVoice(_ input: StageInput, _ tracks: [TrackState], seconds: Double, isThere: Bool) {
        var goal = VoiceSprings.Goal(level: min(max(input.voice(), 0), 1))
        let isEmpty = tracks.isEmpty && singing == nil, middle = isEmpty ? 0.705 : min(nest.innermost(of: tracks.map(\.lane)) - 0.065, 0.43)
        switch input.attention {
        case .music, .hum: (goal.radius, goal.glow) = (middle, isEmpty ? 1 : 0)
        case .voice: (goal.radius, goal.glow) = (0.705, 1)
        case .agent(let lane): (goal.radius, goal.glow, goal.comet) = (lane.map(edge) ?? middle, 1, 1)
        }
        // The timeline has no middle for a circle to be in. Only the light on a track goes along with it.
        if input.view == .timeline || passage.isUnderWay, goal.comet == 0 || input.attention == .agent(nil) { goal.glow = 0 }
        if case .agent(let lane?) = input.attention { workedOn = lane } else if goal.glow == 0, timeline.flat > 0.001, timeline.flat < 0.999, let workedOn {
            voice.stay(at: edge(of: workedOn))                                // it goes out on its track, wherever that moves meanwhile
        }
        voice.move(to: goal, over: seconds, isCalm: input.isCalm, isThere: isThere)
        guard drawsRing, voice.glow.value > 0.002 else { return }

        let count = Int(StagePathLength), row = frame.path.count / count, comet = voice.comet.value, level = voice.level.value
        let swing = (0.003 + level * 0.030) * (1 - comet)
        func blend(_ a: Double, _ b: Double) -> Float { Float(a + (b - a) * comet) }
        for index in 0..<count {
            let s = Double(index) / Double(count), angle = 2 * .pi * s
            let wave = 0.5 * sin(3 * angle + time * 2.3) + 0.3 * sin(5 * angle - time * 3.7) + 0.2 * sin(9 * angle + time * 5.9)
            let behind = (voice.head - s).wrapped(to: 1), edge = min(behind / 0.012, 1), rise = edge * edge * (3 - 2 * edge)
            frame.path.append(StagePathPoint(
                height: Float(swing * wave),
                light: blend(0.50 + level * 0.9, 0.07 + 2.4 * exp(-behind * 7) * rise),
                width: blend(0.8 + level * 0.5, 0.15 + exp(-behind * 7) * rise),
                heat: blend(0.08 + level * 0.6, 1.9 * exp(-behind * 26) * rise)
            ))
        }
        frame.lines.append(StageLine(
            color: Lane.vocals.look.color, offset: Float(voice.radius.value) - STAGE_RADIUS, height: 0, radius: 0.0036,
            gain: Float(voice.glow.value), phase: 0.5, row: Float(row), sideways: 1
        ))
    }

    /// The song that was here before keeps turning while it goes dark.
    private mutating func fadeOut(_ fade: Double, seconds: Double) {
        guard var old = fading else { return }
        old.seconds += seconds
        if old.moment.isPlaying {
            old.moment.beat += seconds * old.moment.beatsPerSecond
            old.needle += seconds * old.moment.beatsPerSecond / Song.beats * Double(timeline.flat)
        }
        let scenery = scenery(at: old.moment, needle: old.needle)
        past = (Float(old.needle - needle), old.seconds)
        defer { past = (0, 0) }
        for lane in Lane.allCases {
            guard var track = TrackState(lane, in: old.input.arrangement, at: old.moment) else { continue }
            gather(&track, &old.lines, old.input, in: scenery, tempo: old.moment.beatsPerSecond * 60, over: seconds)
            add(track, at: old.moment, in: scenery, thump: 0, fade: fade)
        }
        fading = fade > 0.004 ? old : nil
    }

    // MARK: - Sparks

    private struct Spark {
        var position, velocity, color: SIMD3<Float>
        var size, age, life: Float
    }

    /// Thrown when a bright note is struck, or while the needle is writing.
    private mutating func strike(_ tracks: [TrackState], from: Double, to: Double, muted: Set<Lane>) {
        guard to > from, to - from < 1 else { return }
        for track in tracks where !muted.contains(track.lane) && !track.track.mix.isMuted {
            let isNew = track.entrance == .written && to - track.arrival < Song.beats
            guard isNew || track.lane.family == .arpeggiator || track.lane.family == .tambourine else { continue }
            let look = track.look, place = place(look, on: track.lane, growth: track.growth)
            for note in track.track.notes {
                let since = (to - note.beat).wrapped(to: Song.beats)
                guard since < to - from, track.wasHeard(.now, at: to - since) else { continue }
                let origin = underNeedle(place, height: 0, up: place.height(of: note))
                for _ in 0..<(isNew ? 4 : note.velocity > 0.9 ? 2 : 1) where sparks.count < StageFrame.maximumSparks {
                    let angle = random.next(in: 0...(2 * .pi)), speed = random.next(in: 0.04...(isNew ? 0.24 : 0.14))
                    sparks.append(Spark(
                        position: origin, velocity: [cos(angle) * speed, random.next(in: 0.16...(isNew ? 0.58 : 0.46)), sin(angle) * speed],
                        color: look.color, size: random.next(in: 1...2.4), age: 0, life: random.next(in: 0.7...1.6)
                    ))
                }
            }
        }
    }

    private mutating func fly(seconds: Double) {
        let dt = Float(seconds)
        sparks.removeAll { $0.age + dt > $0.life }
        for index in sparks.indices {
            sparks[index].age += dt
            sparks[index].velocity.y -= 0.34 * dt
            sparks[index].position += sparks[index].velocity * dt
            if sparks[index].position.y < 0 {
                sparks[index].position.y = 0
                sparks[index].velocity.y *= -0.3
            }
            let spark = sparks[index], light = pow(1 - spark.age / spark.life, 1.6) * 3.2, heat = exp(-spark.age * 7) * 0.7
            frame.sparks.append(StageSpark(position: spark.position, color: simd_mix(spark.color, [1, 0.95, 0.9], SIMD3(repeating: heat)) * light, size: spark.size))
        }
    }
}

/// Small and seeded, so the same song always throws the same sparks.
private struct SparkRandom {
    private var state: UInt64 = 0x2545_F491_4F6C_DD1D

    mutating func next(in range: ClosedRange<Float>) -> Float {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return range.lowerBound + (range.upperBound - range.lowerBound) * Float(state >> 40) / Float(1 << 24)
    }
}

extension Double {
    /// The same position on a circle that is `length` around, from 0 up to `length`.
    func wrapped(to length: Double) -> Double {
        let rest = truncatingRemainder(dividingBy: length)
        return rest < 0 ? rest + length : rest
    }
}
