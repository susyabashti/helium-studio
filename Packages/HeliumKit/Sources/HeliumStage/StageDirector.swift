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
    private var fading: (arrangement: Arrangement, moment: Moment, seconds: Double)?

    /// The first picture looks from higher up and further round, and settles from there.
    private var pose = PoseSprings(.lying, pitch: 38, yaw: -50)
    private var live = Spring(0), exposure = Spring(0), headroom = Spring(1)
    private var voice = VoiceSprings()
    private var turned = SIMD2<Double>.zero, rest = 0.0
    private var dim = [Double](repeating: 1, count: Lane.allCases.count)
    private var sparks: [Spark] = []
    private var random = SparkRandom()
    private var melodies: [[Note]: Melody] = [:]
    private var cover = [Float](repeating: 0, count: Int(StageLightWidth))

    public init() {}

    /// `seconds` is the time since the picture before this one, and `size` is in pixels.
    public mutating func update(_ input: StageInput, clock: Moment, seconds: Double, size: SIMD2<Double>) {
        let seconds = min(max(seconds, 0), 0.1), motion = input.isCalm ? 0.0 : 1.0
        time += seconds

        var moment = clock
        if input.isIdle {
            moment = Moment(beat: idleBeat, isPlaying: true)
            idleBeat += seconds * moment.beatsPerSecond
        }
        if let last, last.input.take != input.take { fading = (last.input.arrangement, last.moment, 0) }

        if input.isCalm {
            (live.value, exposure.value) = (moment.isPlaying ? 1 : 0, 1)
        } else {
            live.move(to: moment.isPlaying ? 1 : 0, speed: 6, over: seconds)
            exposure.move(to: 1, speed: 2.2, over: seconds)
        }
        headroom.move(to: Double(input.headroom), speed: 3, over: seconds)     // the display changes its mind in jumps

        let tracks = Lane.allCases.compactMap { TrackState($0, in: input.arrangement.parts, at: moment) }
        for track in tracks {
            let lane = track.lane.rawValue, light = input.muted.contains(track.lane) ? 0.07 : Self.light(of: track.track.mix)
            dim[lane] += (light - dim[lane]) * (1 - exp(-9 * seconds))
        }
        let kicks = tracks.first { $0.lane == .drums && dim[$0.lane.rawValue] > 0.1 }.map { hits(of: .kick, in: $0, at: moment) } ?? []
        let thump = moment.isPlaying ? exp(-9 * (kicks.first ?? 9)) * motion : 0

        frame.clear()
        aim(input, seconds: seconds, motion: motion, size: size)
        frame.exposure = Float(exposure.value)
        frame.headroom = Float(headroom.value)
        frame.uniforms.time = Float(time)
        frame.uniforms.loop = Float(Song.beats / moment.beatsPerSecond)
        frame.uniforms.live = Float(live.value)
        frame.uniforms.rest = 0.034
        frame.uniforms.wet = 0.40
        ripple(kicks, strength: 0.26 * (input.isCalm ? 0.4 : 1) * dim[Lane.drums.rawValue])

        for track in tracks { add(track, at: moment, thump: thump, fade: 1) }
        fadeOut(seconds: seconds)
        addVoice(input, isEmpty: tracks.isEmpty, seconds: seconds)

        if let last, last.input.take == input.take, moment.isPlaying, !input.isCalm {
            strike(tracks, from: last.moment.beat, to: moment.beat, muted: input.muted)
        }
        fly(seconds: seconds)
        last = (input, moment)
    }

    /// A quieter track shines less, and a muted one is only glass.
    private static func light(of mix: Mix) -> Double {
        mix.isMuted ? 0.07 : min(max(pow(10, mix.level / 40), 0.2), 1.2)
    }

    // MARK: - Camera and floor

    private mutating func aim(_ input: StageInput, seconds: Double, motion: Double, size: SIMD2<Double>) {
        if let last { turned += input.drag - last.input.drag }
        if input.isDragging { rest = 1.4 } else { rest -= seconds }
        if rest < 0 { turned = .zero }
        var goal = input.attention == .voice ? Pose.standing : .lying
        turned.y = min(max(turned.y, 1 - goal.pitch), 86 - goal.pitch)
        goal.pitch += turned.y
        goal.yaw += turned.x
        pose.move(to: goal, turning: rest > 0 ? 9 : 3.4, over: input.isCalm ? nil : seconds)

        let now = pose.value
        var camera = now.camera
        camera.pitch += sin(time * 0.16 + 1) * 1.1 * motion * .pi / 180
        camera.yaw += sin(time * 0.21) * 3.2 * motion * .pi / 180
        let view = camera.view(aspect: size.x / size.y)
        frame.uniforms.viewProjection = view.viewProjection
        frame.uniforms.eye = view.eye
        frame.uniforms.ring = now.ring
        frame.uniforms.lift = [0, Float(now.lift), 0]
        frame.uniforms.fog = [view.distance - 1, Float(now.fog)]
        frame.uniforms.length = 2 * .pi * STAGE_RADIUS
        frame.uniforms.thickness = 0.0042
        frame.uniforms.sheen = 1
        frame.uniforms.pointScale = Float(size.y / 820)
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

    /// Where a lane's strip is. A new lane's ring grows out of the middle, and every ring dips a little on the kick.
    private func strip(_ track: TrackState, thump: Double) -> (radius: Float, height: Float) {
        let radius = radius(of: track.look)
        return (0.42 + (radius - 0.42) * Float(track.growth), -Float(thump) * 0.030 * (1.15 - radius))
    }

    private mutating func add(_ track: TrackState, at moment: Moment, thump: Double, fade: Double) {
        let look = track.look, presence = Float(track.presence * fade), strength = presence * Float(dim[track.lane.rawValue])
        let (radius, height) = strip(track, thump: thump)
        frame.glass.append(StageGlass(offset: radius - STAGE_RADIUS, height: height, halfHeight: look.halfHeight, alpha: presence, lane: Float(track.lane.rawValue)))
        if track.lane == .lead {
            addLine(track, at: moment, radius: radius, height: height, strength: strength)
            return
        }

        for index in cover.indices { cover[index] = 0 }
        for note in track.previous ?? [] {
            add(note, of: track, isPrevious: true, at: moment, radius: radius, height: height, strength: strength)
        }
        for note in track.track.notes {
            add(note, of: track, isPrevious: false, at: moment, radius: radius, height: height, strength: strength)
        }
        lightLane(track)
    }

    private mutating func add(_ note: Note, of track: TrackState, isPrevious: Bool, at moment: Moment, radius: Float, height: Float, strength: Float) {
        let look = track.look, noteLook = track.lane.noteLook(of: note), velocity = Float(note.velocity)
        let since = (moment.beat - note.beat).wrapped(to: Song.beats), wasPlayed = moment.beat - since >= track.arrival - 0.001
        let age = since / moment.beatsPerSecond, written = Float(min(track.age, 1e4))
        let position = ((note.beat + note.length / 2 - moment.beat) / Song.beats), halfLength = Float(note.length / 2 / Song.beats)

        let instance = StageNote(
            color: look.color,
            position: Float(position - (position + 0.5).rounded(.down)), halfLength: halfLength,
            offset: radius - STAGE_RADIUS, height: height, row: look.height(of: note),
            radius: noteLook.radius,
            flash: wasPlayed && !isPrevious ? noteLook.flash * velocity * Float(exp(-age * 7.5) * live.value) : 0,
            written: isPrevious ? -max(written, 1e-3) : written,
            spin: track.turning.map { Float(min($0, 1e4)) } ?? -1,
            cool: noteLook.cool * (0.5 + 0.5 * velocity), hot: noteLook.hot * velocity,
            strength: strength
        )
        guard frame.shortNotes.count + frame.longNotes.count < StageFrame.maximumNotes else { return }
        if halfLength > 0.04 { frame.longNotes.append(instance) } else { frame.shortNotes.append(instance) }
        if !isPrevious { shine(instance) }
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
        let width = Int(StageLightWidth), row = track.lane.rawValue * width, written = Float(min(track.age, 1e4))
        frame.light.withUnsafeMutableBufferPointer { light in
            for x in 0..<width where cover[x] > 0 {
                let turns = 0.5 - (Float(x) + 0.5) / Float(width), age = (turns - turns.rounded(.down)) * u.loop
                if age > written { continue }
                let cool = noteLook.cool * (exp(-age * 2.6) + 0.34 * exp(-age * 0.62)), hot = noteLook.hot * 0.8 * exp(-age * 5.5)
                light[row + x] += SIMD4(look.color * min(2.4, cover[x]) * ((cool + hot) * u.live + u.rest), 0)
            }
        }
    }

    /// A melody is one line of light rather than separate notes, because that is how a voice moves.
    private mutating func addLine(_ track: TrackState, at moment: Moment, radius: Float, height: Float, strength: Float) {
        let look = track.look, count = Int(StagePathLength), row = frame.path.count
        let melody = melodies[track.track.notes] ?? Melody(track.track.notes, count: count)
        melodies[track.track.notes] = melody

        let u = frame.uniforms, rest = 0.8 * u.rest + 0.025, written = Float(min(track.age, 1e4))
        for index in 0..<count {
            let beat = Double(index) / Double(count) * Song.beats
            let age = Float((moment.beat - beat).wrapped(to: Song.beats) / moment.beatsPerSecond), on = age > written ? 0 : melody.sung[index]
            frame.path.append(StagePathPoint(
                height: look.height(of: Double(melody.pitch[index])),
                light: on * (rest + 3.2 * (exp(-age * 2.6) + 0.4 * exp(-age * 0.6)) * u.live),
                width: on, heat: on * 2.6 * exp(-age * 4.5) * u.live
            ))
        }

        let phase = (moment.beat / Song.beats).wrapped(to: 1)
        frame.lines.append(StageLine(
            color: look.color, offset: radius - STAGE_RADIUS, height: height, radius: track.lane.noteLook.radius,
            gain: strength, phase: Float(phase), row: Float(row / count), sideways: 0
        ))
        let width = Int(StageLightWidth), first = track.lane.rawValue * width
        for x in 0..<width {
            let at = ((Double(x) + 0.5) / Double(width) - 0.5 + phase).wrapped(to: 1), point = frame.path[row + min(Int(at * Double(count)), count - 1)]
            frame.light[first + x] += SIMD4(look.color * (point.light + point.heat) * strength, 0)
        }
    }

    /// The voice: a circle of white light that moves as you speak, or a comet on its way round while an agent works. An
    /// empty song has nothing else to show, so there it waits for you.
    private mutating func addVoice(_ input: StageInput, isEmpty: Bool, seconds: Double) {
        var goal = VoiceSprings.Goal(level: min(max(input.voice(), 0), 1))
        switch input.attention {
        case .music: (goal.radius, goal.glow) = (isEmpty ? 0.705 : 0.43, isEmpty ? 1 : 0)
        case .voice: (goal.radius, goal.glow) = (0.705, 1)
        case .agent(let lane): (goal.radius, goal.glow, goal.comet) = (lane.map { Double(radius(of: $0.look)) } ?? (isEmpty ? 0.705 : 0.43), 1, 1)
        }
        voice.move(to: goal, over: seconds, isCalm: input.isCalm)
        guard voice.glow.value > 0.002 else { return }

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
            color: [0.80, 0.84, 0.95], offset: Float(voice.radius.value) - STAGE_RADIUS, height: 0, radius: 0.0036,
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
            guard let track = TrackState(lane, in: old.arrangement.parts, at: old.moment) else { continue }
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
            let look = track.look, (radius, height) = strip(track, thump: 0)
            for note in track.track.notes {
                let since = (to - note.beat).wrapped(to: Song.beats)
                guard since < to - from, to - since >= track.arrival - 0.001 else { continue }
                let origin = frame.uniforms.ring * SIMD3(0, -radius, height + look.height(of: note)) + frame.uniforms.lift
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

/// A melody as one smooth curve: the pitch at each point of the loop, and whether anything is sung there.
private struct Melody {
    var pitch: [Float]
    var sung: [Float]

    init(_ notes: [Note], count: Int) {
        let notes = notes.sorted { $0.beat < $1.beat }
        var pitch: [Float] = [], sung: [Float] = []
        for index in 0..<count {
            let beat = Double(index) / Double(count) * Song.beats
            let note = notes.first { beat >= $0.beat - 0.02 && beat < $0.beat + $0.length }
            pitch.append(Float((note ?? notes.last { $0.beat <= beat } ?? notes.last)?.pitch ?? 70))
            sung.append(note == nil ? 0 : 1)
        }
        self.pitch = Self.smooth(pitch, reach: 7)
        self.sung = Self.smooth(sung, reach: 2)
    }

    /// Three running averages, which come close to a bell curve.
    private static func smooth(_ values: [Float], reach: Int) -> [Float] {
        let count = values.count
        return (0..<3).reduce(values) { values, _ in
            values.indices.map { index in
                (-reach...reach).reduce(0) { $0 + values[(index + $1 + count) % count] } / Float(2 * reach + 1)
            }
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
