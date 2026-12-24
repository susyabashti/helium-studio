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
    private var fading: (arrangement: Arrangement, takes: [Take.ID: Hum], moment: Moment, seconds: Double)?

    /// The first picture looks from higher up and further round, and settles from there.
    private var pose = PoseSprings(.lying, pitch: 38, yaw: -50)
    private var timeline = Timeline()
    /// The beat in the middle of the timeline. The ring turns under a needle that stays at the front instead.
    private var page: Double?
    /// Where the needle is, in turns from the middle of the picture.
    private var needle = 0.0, needleLight = Spring(0)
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
    private var melodies: [[Note]: Melody] = [:]
    private var choirs: [Lane: Choir] = [:], fadingChoirs: [Lane: Choir] = [:]
    private var cover = [Float](repeating: 0, count: Int(StageLightWidth))

    /// The looks beside the ring, and whether the ring is to be seen at all.
    private var looks: LookDirector?, drawsRing = true
    /// What is sung or played as one line right now, for them. There is no list while nobody needs it.
    private var heard: [HeardLine]?
    /// How far the person has turned the picture, in degrees.
    private var hand = (across: Spring(0), up: Spring(0))

    public init() {}

    /// `seconds` is the time since the picture before this one, and `size` is in pixels.
    public mutating func update(_ input: StageInput, clock: Moment, seconds: Double, size: SIMD2<Double>) {
        let since = seconds, seconds = min(max(seconds, 0), 0.1)
        time += seconds
        let corners = hang(input, seconds: seconds), motion = input.isCalm ? 0 : motion.value, aspect = Double(corners.size(on: CGSize(width: size.x, height: size.y)).aspect)
        let look = input.view == .timeline ? .ring : input.look
        var looks = looks ?? LookDirector(look)
        looks.move(to: look, over: seconds)
        (drawsRing, heard) = (looks.shows(.ring), looks.showsOnlyRing ? nil : [])

        var moment = clock
        if input.isIdle {
            // Only the ring turns by itself. In the timeline, notes that move are notes that play.
            moment = Moment(beat: idleBeat, isPlaying: input.view == .ring)
            idleBeat += seconds * moment.beatsPerSecond * (1 - pose.value.flat)
        }
        if let last, last.input.take != input.take { (fading, fadingChoirs, choirs) = ((last.input.arrangement, last.input.takes, last.moment, 0), choirs, [:]) }

        if input.isCalm {
            (live.value, exposure.value) = (moment.isPlaying ? 1 : 0, 1)
        } else {
            live.move(to: moment.isPlaying ? 1 : 0, speed: 6, over: seconds)
            exposure.move(to: 1, speed: 2.2, over: seconds)
        }
        headroom.move(to: Double(input.headroom), speed: 3, over: seconds)     // the display changes its mind in jumps

        var tracks = Lane.allCases.compactMap { TrackState($0, in: input.arrangement.parts, at: moment) }
        for index in tracks.indices { Self.gather(&tracks[index], input.arrangement, input.takes, in: &choirs, at: moment, over: input.isCalm ? nil : seconds) }
        follow(input, &tracks, at: moment, seconds: seconds)
        let dark = dark
        for track in tracks {
            let lane = track.lane.rawValue, light = input.muted.contains(track.lane) || track.track.mix.isMuted ? dark : Self.light(of: track.track.mix)
            dim[lane] += (light - dim[lane]) * (1 - exp(-9 * seconds))
        }
        let kicks = tracks.first { $0.lane == .drums && dim[$0.lane.rawValue] > 0.1 }.map { hits(of: .kick, in: $0, at: moment) } ?? []
        let thump = moment.isPlaying ? exp(-9 * (kicks.first ?? 9)) * motion : 0

        frame.clear()
        aim(input, seconds: seconds, motion: motion, size: size, aspect: aspect)
        unroll(input, at: moment, seconds: seconds, size: size)
        frame.exposure = Float(exposure.value * brightness.value)
        frame.headroom = Float(headroom.value)
        frame.uniforms.time = Float(time)
        frame.uniforms.loop = Float(Song.beats / moment.beatsPerSecond)
        frame.uniforms.live = Float(live.value)
        ripple(kicks, strength: 0.26 * (0.4 + 0.6 * min(motion, 1)) * dim[Lane.drums.rawValue])

        for track in tracks { add(track, at: moment, thump: thump, fade: 1) }
        addSinging(tracks, at: moment, thump: thump)
        addVoice(input, isEmpty: tracks.isEmpty && singing == nil, hasVocals: tracks.contains { $0.lane == .vocals }, seconds: seconds)
        let lines = heard
        heard = nil                                                               // the looks let go of an old song in their own way
        fadeOut(seconds: seconds)

        if drawsRing, let last, last.input.take == input.take, moment.isPlaying, !input.isCalm {
            strike(tracks, from: last.moment.beat, to: moment.beat, muted: input.muted)
            sparkle(input, seconds: seconds)
        }
        fly(seconds: seconds)

        let hasJumped = last.map { $0.input.take != input.take || abs(moment.beat - $0.moment.beat - (moment.isPlaying ? since * moment.beatsPerSecond : 0)) > 0.5 } ?? false
        let seen = lines.map { hear(tracks, $0, input, at: moment, seconds: seconds, motion: motion, size: size, aspect: aspect) }
        frame.layers = looks.layers(at: seen, hasJumped: hasJumped)
        self.looks = looks
        last = (input, moment)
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
        (look.lines, look.harmony) = (lines, input.arrangement.moods.last { $0.from <= moment.beat }?.harmony ?? Harmony())
        (look.isTalking, look.isHumming) = (input.attention == .voice, input.attention == .hum)
        if case .agent = input.attention { look.isThinking = true }
        (look.level, look.head) = (voice.level.value, voice.head)
        look.turn = SIMD2(hand.across.value, hand.up.value) * .pi / 180
        if let last, input.press.count != last.input.press.count { look.press = input.press.place * look.size }
        (look.motion, look.isCalm, look.onWall) = (motion, input.isCalm, wall.value)
        return look
    }

    /// A quieter track shines less.
    private static func light(of mix: Mix) -> Double { min(max(pow(10, mix.level / 40), 0.2), 1.2) }

    /// What is left of a muted track. In the timeline its notes can still be read.
    private var dark: Double { 0.07 + 0.13 * pose.value.flat }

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
    private mutating func aim(_ input: StageInput, seconds: Double, motion: Double, size: SIMD2<Double>, aspect: Double) {
        if let last { turned += input.drag - last.input.drag }
        if input.isDragging { rest = 1.4 } else { rest -= seconds }
        if rest < 0 || input.view == .timeline { turned = .zero }
        var goal = switch input.attention { case .voice: Pose.standing; case .hum: Pose.humming; case .music, .agent: Pose.lying }
        if input.view == .timeline { goal = .timeline }
        turned.y = min(max(turned.y, min(1 - goal.pitch, 0)), 86 - goal.pitch)
        goal.pitch += turned.y
        goal.yaw += turned.x
        let turning = rest > 0 ? 9 : 3.4
        pose.move(to: goal, turning: turning, over: input.isCalm ? nil : seconds)
        hand.across.move(to: turned.x, speed: turning, over: seconds)
        hand.up.move(to: turned.y, speed: turning, over: seconds)

        let now = pose.value, sway = motion * (1 - now.flat) * .pi / 180, points = CGSize(width: size.x / input.scale, height: size.y / input.scale)
        timeline.move(to: input.open, hasVocals: input.hasVocals, flat: now.flat, in: points, over: input.isCalm || now.flat == 0 ? nil : seconds)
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
    private mutating func unroll(_ input: StageInput, at moment: Moment, seconds: Double, size: SIMD2<Double>) {
        let flat = timeline.flat, half = Song.beats / 2, round = 2 * .pi * STAGE_RADIUS
        if input.view == .ring, flat < 0.0005 {
            page = nil
        } else if input.view == .timeline, flat > 0.998 {
            page = (moment.beat / Song.beats).rounded(.down) * Song.beats + half
        } else if page == nil || last?.input.take != input.take {
            page = ((moment.beat - half) / Song.beats).rounded() * Song.beats + half
        }
        needle = page.map { (moment.beat - $0) / Song.beats * Double(flat) } ?? 0

        frame.uniforms.unroll = flat
        frame.uniforms.needle = Float(needle)
        frame.uniforms.length = round + (timeline.length - round) * flat
        frame.uniforms.thickness = 0.0042 - 0.0012 * flat
        frame.uniforms.rest = 0.034 + 0.166 * flat
        frame.uniforms.wet = 0.40 * (1 - flat) * (1 - flat)

        needleLight.move(to: input.isIdle ? 0 : 1, speed: 8, over: seconds)
        let lanes = timeline.layout.frame, scale = size.y / Double(timeline.layout.size.height), way = max(0, 1 - (1 - Double(flat)) * 12)
        frame.needle = StageNeedle(
            x: Float((lanes.midX + needle * lanes.width) * scale), top: Float((lanes.minY - 12) * scale), bottom: Float((lanes.maxY + 6) * scale),
            width: Float(1.5 * scale), light: Float(min(max(needleLight.value, 0), 1) * way * way)
        )
    }

    /// Seconds since each of the last hits of a drum, newest first.
    private func hits(of drum: Drum, in track: TrackState, at moment: Moment) -> [Double] {
        track.track.notes.compactMap { note in
            guard note.drum == drum else { return nil }
            let since = (moment.beat - note.beat).wrapped(to: Song.beats)
            return moment.beat - since >= track.arrival - 0.001 ? since / moment.beatsPerSecond : nil
        }.sorted()
    }

    /// Each kick sends a ring across the water.
    private mutating func ripple(_ kicks: [Double], strength: Double) {
        frame.uniforms.rippleColor = [0.86, 0.40, 0.50]
        withUnsafeMutableBytes(of: &frame.uniforms.ripples) { bytes in
            let ripples = bytes.bindMemory(to: SIMD4<Float>.self)
            for index in ripples.indices { ripples[index] = [0, 0, 1, 0] }
            for (index, age) in kicks.prefix(ripples.count).enumerated() where age < 3.2 {
                let rise = min(age / 0.06, 1), light = strength * exp(-age * 1.35) * rise * rise * (3 - 2 * rise)
                ripples[index] = [Float(0.74 + age * 1.02), Float(light), Float(0.006 + age * 0.008), 0]
            }
        }
    }

    // MARK: - Tracks

    /// The rings draw aside to make room for words.
    private func radius(of look: LaneLook) -> Float {
        look.radius + (0.80 + (look.radius - 0.49) * 0.392 - look.radius) * Float(pose.value.open)
    }

    /// Where a lane's strip is. A new lane's ring grows out of the middle.
    private func place(_ track: TrackState) -> LanePlace {
        let radius = radius(of: track.look), start = min(radius - 0.07, 0.42)
        return timeline.place(track.look, on: track.lane, radius: start + (radius - start) * Float(track.growth))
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

    private mutating func add(_ track: TrackState, at moment: Moment, thump: Double, fade: Double) {
        let presence = Float(track.presence * fade)
        var place = place(track)
        if track.voices != nil { place.foot = timeline.foot(of: track.lane) }
        let height = dip(track.look, thump: thump)
        var strength = presence * Float(dim[track.lane.rawValue])
        if drawsRing { frame.glass.append(StageGlass(offset: place.offset, height: height, halfHeight: place.halfHeight, alpha: presence, lane: Float(track.lane.rawValue))) }
        if let voices = track.voices {
            if singing?.isOn(track) != true { draw(voices, color: track.look.color, on: track.lane, written: Float(min(track.age, 1e4)), at: moment, place, height: height, strength: strength) }
            return
        }
        if track.lane == .lead {
            // A melody is a line. Its notes come out of it when the track is open.
            let open = timeline.openness(of: .lead)
            if singing?.isOn(track) != true { addLine(track, at: moment, place, height: height, strength: strength * (1 - 0.65 * open)) }
            guard open > 0.01 else { return }
            strength *= open
        }
        guard drawsRing else { return }

        for index in cover.indices { cover[index] = 0 }
        for note in track.previous ?? [] {
            add(note, of: track, isPrevious: true, at: moment, place, height: height, strength: strength)
        }
        for note in track.track.notes {
            add(note, of: track, isPrevious: false, at: moment, place, height: height, strength: strength)
        }
        lightLane(track)
    }

    private mutating func add(_ note: Note, of track: TrackState, isPrevious: Bool, at moment: Moment, _ place: LanePlace, height: Float, strength: Float) {
        let noteLook = track.lane.noteLook(of: note), velocity = Float(note.velocity), open = timeline.openness(of: track.lane)
        let since = (moment.beat - note.beat).wrapped(to: Song.beats), wasPlayed = moment.beat - since >= track.arrival - 0.001
        let age = since / moment.beatsPerSecond, written = Float(min(track.age, 1e4))
        let position = (note.beat + note.length / 2 - moment.beat) / Song.beats + needle, halfLength = Float(note.length / 2 / Song.beats)

        var instance = StageNote(
            color: track.look.color,
            position: Float(position - (position + 0.5).rounded(.down)), halfLength: halfLength,
            offset: place.offset, height: height, row: place.height(of: note),
            radius: place.radius(noteLook.radius),
            flash: wasPlayed && !isPrevious ? noteLook.flash * velocity * Float(exp(-age * 7.5) * live.value) : 0,
            // An open track shows the notes that the needle has yet to write, because they can be edited already.
            written: isPrevious ? -max(written, 1e-3) : open > 0 ? 1e4 : written,
            spin: track.turning.map { Float(min($0, 1e4)) } ?? -1,
            cool: noteLook.cool * (0.5 + 0.5 * velocity), hot: noteLook.hot * velocity,
            strength: strength * (isPrevious ? 1 - open : open > 0 && !wasPlayed ? open : 1)
        )
        if !isPrevious { shine(instance) }
        show(instance)
        // The timeline has two ends. What crosses one of them goes on at the other, and what only touches it doesn't.
        guard timeline.flat > 0.001, abs(instance.position) + halfLength > 0.5001 else { return }
        instance.position -= instance.position < 0 ? -1 : 1
        show(instance)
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
        let look = track.look, noteLook = track.lane.noteLook, u = frame.uniforms
        let width = Int(StageLightWidth), row = track.lane.rawValue * width, written = timeline.openness(of: track.lane) > 0 ? .infinity : Float(min(track.age, 1e4))
        frame.light.withUnsafeMutableBufferPointer { light in
            for x in 0..<width where cover[x] > 0 {
                let turns = u.needle + 0.5 - (Float(x) + 0.5) / Float(width), age = (turns - turns.rounded(.down)) * u.loop
                if age > written { continue }
                let cool = noteLook.cool * (exp(-age * 2.6) + 0.34 * exp(-age * 0.62)), hot = noteLook.hot * 0.8 * exp(-age * 5.5)
                light[row + x] += SIMD4(look.color * min(2.4, cover[x]) * ((cool + hot) * u.live + u.rest), 0)
            }
        }
    }

    /// A melody is one line of light rather than separate notes, because that is how a voice moves.
    private mutating func addLine(_ track: TrackState, at moment: Moment, _ place: LanePlace, height: Float, strength: Float) {
        draw(melody(of: track), color: track.look.color, on: track.lane, written: Float(min(track.age, 1e4)), at: moment, place, height: height, strength: strength)
    }

    private mutating func melody(of track: TrackState) -> Melody {
        let melody = melodies[track.track.notes] ?? Melody(track.track.notes, count: Int(StagePathLength))
        melodies[track.track.notes] = melody
        return melody
    }

    /// `shine` is how much of its light falls on the glass, and `share` is less than 1 for one of many who sing at once.
    private mutating func draw(_ melody: Melody, color: SIMD3<Float>, on lane: Lane, written: Float, at moment: Moment, _ place: LanePlace, height: Float, strength: Float, width: Float = 1, shine: Float = 1, share: Float = 1) {
        if heard != nil {
            let part = Double(strength) / max(dim[lane.rawValue], 0.01) * self.share(of: lane)
            heard?.append(HeardLine(
                melody, middle: place.look.middle, span: place.look.span, color: color, strength: part, width: Double(width), share: Double(share),
                isVoice: lane == .vocals, written: Double(written), live: live.value, at: moment
            ))
        }
        guard drawsRing else { return }
        let u = frame.uniforms, rest = 0.8 * u.rest + 0.025, count = Int(StagePathLength), row = frame.path.count
        for index in 0..<count {
            let beat = Double(index) / Double(count) * Song.beats
            let age = Float((moment.beat - beat).wrapped(to: Song.beats) / moment.beatsPerSecond), on = age > written ? 0 : melody.sung[index]
            frame.path.append(StagePathPoint(
                height: place.height(of: Double(melody.pitch[index])),
                light: on * (rest + 3.2 * (exp(-age * 2.6) + 0.4 * exp(-age * 0.6)) * u.live * share),
                width: on, heat: on * 2.6 * exp(-age * 4.5) * u.live * share
            ))
        }

        let phase = (moment.beat / Song.beats - needle).wrapped(to: 1)
        frame.lines.append(StageLine(
            color: color, offset: place.offset, height: height, radius: place.radius(Lane.lead.noteLook.radius * width),
            gain: strength, phase: Float(phase), row: Float(row / count), sideways: 0
        ))
        let width = Int(StageLightWidth), first = lane.rawValue * width
        for x in 0..<width {
            let at = ((Double(x) + 0.5) / Double(width) - 0.5 + phase).wrapped(to: 1), point = frame.path[row + min(Int(at * Double(count)), count - 1)]
            frame.light[first + x] += SIMD4(color * (point.light + point.heat) * strength * shine, 0)
        }
    }

    // MARK: - Recorded voices

    /// A recorded voice has no notes. It is drawn as it was sung, with a line for everybody it was turned into.
    private static func gather(_ track: inout TrackState, _ arrangement: Arrangement, _ takes: [Take.ID: Hum], in choirs: inout [Lane: Choir], at moment: Moment, over seconds: Double?) {
        guard let vocal = track.track.vocal, let hum = takes[vocal.take] else { return }
        choirs[track.lane, default: Choir()].sing(vocal, hum, in: arrangement.moods.last { $0.from <= moment.beat }?.harmony ?? Harmony(), on: track.lane, over: seconds)
        track.look = choirs[track.lane]!.look(of: track.lane)
        track.voices = choirs[track.lane]!.voices
    }

    private mutating func draw(_ voices: [VoiceLook], color: SIMD3<Float>, on lane: Lane, written: Float, at moment: Moment, _ place: LanePlace, height: Float, strength: Float, shine: Float = 1) {
        // Many people are not brighter than one, only wider. At the needle they would melt into one otherwise.
        let share = 1 / max(voices.reduce(0) { $0 + $1.light }, 1).squareRoot()
        for voice in voices where voice.light > 0.002 {
            draw(voice.melody, color: color, on: lane, written: written, at: moment, place, height: height, strength: strength * voice.light, width: voice.width, shine: shine * share, share: share)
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

        /// How the lane looks meanwhile.
        var look: LaneLook {
            var look = singer.lane.look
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
            tracks[own].look = now.look
            (tracks[own].presence, tracks[own].growth, tracks[own].previous) = (1, 1, nil)
        }
        singing = now
        // Once the needle has been over all of the notes, nothing is left to tell them from any others.
        if let arrival = now.arrival, moment.beat - arrival >= Song.beats { (singing, settled) = (nil, now.singer.hum) }
        if !isHere, now.glow.value < 0.004 { singing = nil }
    }

    private mutating func addSinging(_ tracks: [TrackState], at moment: Moment, thump: Double) {
        guard let now = singing else { return }
        let lane = now.singer.lane, look = now.look, height = dip(look, thump: thump), glow = Float(now.glow.value), snap = Float(now.snap.value)
        let own = tracks.first(where: now.isOn)
        var place = timeline.place(look, on: lane, radius: radius(of: look))
        if lane == .vocals || tracks.contains(where: { $0.lane == lane && $0.voices != nil }) { place.foot = timeline.foot(of: lane) * (own?.voices == nil || lane == .vocals ? 1 : snap) }
        if drawsRing, own == nil {
            let leaving = Float(tracks.first { $0.lane == lane }?.presence ?? 0)
            frame.glass.append(StageGlass(offset: place.offset, height: height, halfHeight: place.halfHeight, alpha: glow * (1 - leaving), lane: Float(lane.rawValue)))
        }
        // It becomes the melody where a melody is a line too, or the voice that was recorded. Elsewhere it makes way for the notes.
        let line = VoiceLook(melody: Melody(now.readings, octaves: now.octaves, start: now.singer.from, until: moment.beat, count: Int(StagePathLength)))
        var voices = [line], strength = glow * Float(dim[lane.rawValue])
        if let goal = own?.voices ?? own.flatMap({ $0.lane == .lead ? [VoiceLook(melody: melody(of: $0))] : nil }) { voices = VoiceLook.blend(voices, goal, by: snap) } else { strength *= 1 - snap }
        if lane == .lead { strength *= 1 - 0.65 * timeline.openness(of: .lead) }
        let white = Lane.vocals.look.color, color = own?.voices != nil || lane == .lead ? white + (look.color - white) * snap : white
        draw(voices, color: color, on: lane, written: .infinity, at: moment, place, height: height, strength: strength, shine: 0.35 + 0.65 * snap)
    }

    /// A voice throws sparks for as long as it lasts, more of them the louder it is.
    private mutating func sparkle(_ input: StageInput, seconds: Double) {
        guard input.attention == .hum, let now = singing, let pitch = now.readings.last?.pitch else { return }
        let level = Float(min(max(input.voice(), 0), 1)), look = now.look, place = timeline.place(look, on: now.singer.lane, radius: radius(of: look))
        guard sparks.count < StageFrame.maximumSparks, random.next(in: 0...1) < Float(seconds) * (8 + 50 * level) else { return }
        let origin = underNeedle(place, height: 0, up: place.height(of: pitch + Double(now.octaves))), angle = random.next(in: 0...(2 * .pi)), speed = random.next(in: 0.02...0.12)
        sparks.append(Spark(
            position: origin, velocity: [cos(angle) * speed, random.next(in: 0.10...(0.22 + 0.25 * level)), sin(angle) * speed],
            color: Lane.vocals.look.color, size: random.next(in: 0.8...1.8), age: 0, life: random.next(in: 0.5...1.2)
        ))
    }

    /// Where the light runs that shows which track an agent works on: along the ring, or along the lower edge of a lane.
    private func edge(of lane: Lane) -> Double {
        let place = timeline.place(lane.look, on: lane, radius: radius(of: lane.look))
        return Double(place.offset + place.halfHeight * place.flat + STAGE_RADIUS)
    }

    /// The voice: a circle of white light that moves as you speak, or a comet on its way round while an agent works. An
    /// empty song has nothing else to show, so there it waits for you.
    private mutating func addVoice(_ input: StageInput, isEmpty: Bool, hasVocals: Bool, seconds: Double) {
        var goal = VoiceSprings.Goal(level: min(max(input.voice(), 0), 1))
        let middle = isEmpty ? 0.705 : hasVocals ? 0.34 : 0.43
        switch input.attention {
        case .music, .hum: (goal.radius, goal.glow) = (middle, isEmpty ? 1 : 0)
        case .voice: (goal.radius, goal.glow) = (0.705, 1)
        case .agent(let lane): (goal.radius, goal.glow, goal.comet) = (lane.map(edge) ?? middle, 1, 1)
        }
        // The timeline has no middle for a circle to be in. Only the light on a track goes along with it.
        if input.view == .timeline, goal.comet == 0 || input.attention == .agent(nil) { goal.glow = 0 }
        if case .agent(let lane?) = input.attention { workedOn = lane } else if goal.glow == 0, timeline.flat > 0.001, timeline.flat < 0.999, let workedOn {
            voice.stay(at: edge(of: workedOn))                                // it goes out on its track, wherever that moves meanwhile
        }
        voice.move(to: goal, over: seconds, isCalm: input.isCalm)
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
    private mutating func fadeOut(seconds: Double) {
        guard var old = fading else { return }
        old.seconds += seconds
        if old.moment.isPlaying { old.moment.beat += seconds * old.moment.beatsPerSecond }
        let fade = exp(-4 * old.seconds)
        fading = fade > 0.004 ? old : nil
        for lane in Lane.allCases {
            guard var track = TrackState(lane, in: old.arrangement.parts, at: old.moment) else { continue }
            Self.gather(&track, old.arrangement, old.takes, in: &fadingChoirs, at: old.moment, over: seconds)
            add(track, at: old.moment, thump: 0, fade: fade)
        }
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
            let isNew = to - track.arrival < Song.beats
            guard isNew || track.lane == .arpeggiator || track.lane == .tambourine else { continue }
            let look = track.look, place = place(track)
            for note in track.track.notes {
                let since = (to - note.beat).wrapped(to: Song.beats)
                guard since < to - from, to - since >= track.arrival - 0.001 else { continue }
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
