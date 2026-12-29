import Foundation
import HeliumSong
import HeliumStageTypes
import simd

struct AuroraPicture {
    var uniforms = AuroraUniforms()
    var lines = LookLines()
    var notes: [AuroraNote] = []
    var edges: [AuroraEdge] = []
}

/// Aurora: the song as one curtain of light over black water.
///
/// The middle of the curtain is now. Light is born there and travels outward to both sides until it reaches the horizon, so what hangs in
/// front of you is the last few seconds of music. Height is pitch: the drums burn along the hem, the arpeggio glitters near the top, and
/// a melody is one bright line drawn across the cloth. Every kick sends a fold along the curtain and a ring over the water.
struct AuroraLook {
    static let finish = Finish(exposure: 1.12, bloom: 0.055, spread: 0.84, bleach: 0.25)

    private var time = 0.0
    private var listen = Ease(), open = Ease(), think = Ease(), level = Ease(), far = Ease()
    private var presses: [Press] = []

    /// A press on the water makes a ring there, and one on the cloth blows through it.
    private struct Press { var x, z: Double, age = 0.0 }

    // MARK: - Notes

    /// Where one kind of note begins on the cloth, how tall its rays are, and how it swells and fades.
    private struct Hanging {
        /// The height of the pitch in the middle, and of one semitone.
        var height: Double, middle = 0, step = 0.0
        var tail: Double
        /// In seconds, and how much it gives way while it is held.
        var rise, fall, held: Double
        /// How bright it is while it is held, and how much brighter when it is struck.
        var light, flash: Double
        /// What it cools to on its way up, and how far.
        var cooled = SIMD3<Float>.zero, cools = 0.0
    }

    private static let violet = SIMD3<Float>(0.36, 0.10, 1.0), blue = SIMD3<Float>(0.05, 0.26, 1.0)

    private static let kick = Hanging(height: 0, tail: 0.075, rise: 0.030, fall: 0.12, held: 1, light: 0.26, flash: 4.2, cooled: [0.62, 0.05, 0.70], cools: 0.8)
    private static let clap = Hanging(height: 0.020, tail: 0.240, rise: 0.022, fall: 0.11, held: 1, light: 0.06, flash: 1.6, cooled: violet, cools: 0.9)
    private static let hat = Hanging(height: 0.012, tail: 0.040, rise: 0.008, fall: 0.06, held: 1, light: 0.10, flash: 0.9)
    private static let bass = Hanging(height: 0.070, middle: 45, step: 0.0050, tail: 0.055, rise: 0.022, fall: 0.10, held: 0.9, light: 0.13, flash: 1.3, cooled: [0.80, 0.06, 0.30], cools: 0.6)
    private static let chords = Hanging(height: 0.165, middle: 60, step: 0.0062, tail: 0.055, rise: 0.100, fall: 0.30, held: 0.15, light: 0.075, flash: 0.3)
    private static let stabs = Hanging(height: 0.300, middle: 72, step: 0.0105, tail: 0.230, rise: 0.018, fall: 0.18, held: 0.9, light: 0.10, flash: 1.9, cooled: blue, cools: 1)
    private static let arpeggio = Hanging(height: 0.560, middle: 81, step: 0.0150, tail: 0.110, rise: 0.010, fall: 0.14, held: 1, light: 0.20, flash: 2.0, cooled: violet, cools: 0.8)
    private static let shaker = Hanging(height: 0.800, tail: 0.080, rise: 0.008, fall: 0.09, held: 1, light: 0.09, flash: 1.2, cooled: blue, cools: 0.8)
    /// The height of a melody, and of the voices below it.
    private static let melody = 0.62, voice = 0.43

    private static func hanging(_ role: Role, _ drum: Hit.Beat?) -> Hanging? {
        switch role {
        case .drums: drum == .clap ? clap : drum == .hat ? hat : kick
        case .bass: bass
        case .chords: chords
        case .stabs: stabs
        case .shaker: shaker
        case .arpeggio: arpeggio
        case .melody, .voice: nil
        }
    }

    /// Everything that was played while the light on the curtain was on its way, also in the loop before this one.
    private static func notes(in moment: LookMoment) -> [AuroraNote] {
        // While a song is young, its chords have the whole cloth to themselves. They step back as other tracks arrive.
        let others = moment.tracks.reduce(0) { $0 + ($1.role == .chords || $1.role == .drums ? 0 : $1.presence) }, room = pow(1 - min(others / 5, 1), 1.5)
        var all: [AuroraNote] = []
        for track in moment.tracks where track.presence > 0.004 {
            let isAlone = track.role == .chords ? room : 0
            for (notes, isOld) in [(track.older, true), (track.notes, false)] {
                // The old notes are forgotten after one loop. By then they are far away, and dark.
                let share = isOld ? smooth(Song.beats, Song.beats - 2, moment.beat - track.arrival) : 1
                for note in notes {
                    guard let hanging = hanging(track.role, note.drum?.beat), share > 0 else { continue }
                    let length = note.length * moment.secondsPerBeat, reach = Double(AURORA_REACH) + length + hanging.fall * 4
                    var since = (moment.beat - note.beat).wrapped(to: Song.beats)
                    while since * moment.secondsPerBeat < reach {
                        defer { since += Song.beats }
                        guard (moment.beat - since >= track.arrival - 0.001) != isOld else { continue }
                        let light = Float(hanging.light * note.velocity * track.presence * share * (1 + 0.9 * isAlone)), pitch = Double(note.pitch - hanging.middle)
                        all.append(AuroraNote(
                            color: track.color * light, cooled: mix(track.color, hanging.cooled, hanging.cools) * light,
                            age: Float(since * moment.secondsPerBeat), length: Float(length), height: Float(min(max(hanging.height + pitch * hanging.step, 0), 1)),
                            tail: Float(hanging.tail * (1 + 2.4 * isAlone) * (0.8 + 0.4 * note.velocity)), flash: Float(hanging.flash),
                            rise: Float(hanging.rise), fall: Float(hanging.fall), held: Float(hanging.held)
                        ))
                    }
                }
            }
        }
        return all
    }

    // MARK: - The cloth

    /// Something that runs outward through the cloth: where it is now, and how strong.
    private struct Fold { var place, strength, width: Double }

    /// How the cloth hangs. Its way along the water is a direction that wanders, added up step by step, so it bends but never stretches.
    /// The steps are finer than the strips it is made of, so that these can be narrow where the cloth bends and wide where it is flat.
    private func hang(open: Double, loose: Double, back: Double, tilt: Double, _ folds: [Fold]) -> [AuroraEdge] {
        let half = Int(AuroraStripCount) / 2, steps = 640, step = Double(AURORA_LONG) / Double(steps)
        var edges = [AuroraEdge](repeating: AuroraEdge(), count: half * 2 + 1)
        for side in [-1.0, 1.0] {
            let other = side < 0 ? 2.4 : 0
            var foot = SIMD2(open, 0), top = foot
            var cloth: [(foot: SIMD3<Double>, top: SIMD3<Double>)] = [], bent = [0.0]
            cloth.reserveCapacity(steps + 1)
            bent.reserveCapacity(steps + 1)
            for index in 0...steps {
                let s = Double(index) * step, free = smooth(0, 0.75, s) * loose
                var bend = 1.18 * sin(2.5 * s - 0.200 * time + other + 1.3) + 0.72 * sin(4.9 * s - 0.31 * time + other * 1.7 + 0.4)
                bend += 0.26 * sin(10.3 * s - 0.52 * time + other * 2.3)
                for fold in folds {
                    let away = (s - fold.place) / fold.width
                    if abs(away) < 3 { bend += fold.strength * exp(-away * away) * sin(away * 3.1) }
                }
                let below = back * smooth(0, 2.2, s) + bend * free + side * tilt * smooth(1.1, 0, s)
                let above = below + (0.34 * sin(3.4 * s - 0.27 * time + other + 2.1) + 0.18 * sin(7.9 * s - 0.43 * time + other)) * free
                if let last = cloth.last { bent.append(bent[index - 1] + 3 * step + abs(below - last.foot.z) + abs(above - last.top.z)) }
                cloth.append((SIMD3(foot, below), SIMD3(top, above)))
                foot += SIMD2(cos(below), -sin(below)) * step
                top += SIMD2(cos(above), -sin(above)) * step
            }
            var index = 0
            for edge in 0...half {
                let goal = bent[steps] * Double(edge) / Double(half)
                while index < steps - 1, bent[index + 1] < goal { index += 1 }
                let way = min(max((goal - bent[index]) / (bent[index + 1] - bent[index]), 0), 1)
                func place(_ from: SIMD3<Double>, _ to: SIMD3<Double>) -> SIMD3<Float> {
                    let hangs = from + (to - from) * way
                    return SIMD3<Float>(Float(side * hangs.x), Float(hangs.y), Float(side * hangs.z))
                }
                edges[half + Int(side) * edge] = AuroraEdge(
                    foot: place(cloth[index].foot, cloth[index + 1].foot), top: place(cloth[index].top, cloth[index + 1].top),
                    side: Float(side * (Double(index) + way) / Double(steps))
                )
            }
        }
        return edges
    }

    // MARK: - One picture

    /// The room for words: the gap between the two halves of the curtain, while it is drawn aside.
    static func words(in size: SIMD2<Double>, onWall: Bool) -> (middle: SIMD2<Double>, radius: Double) {
        let shape = size.x / size.y
        return ([size.x / 2, size.y * (shape < 1 ? 0.40 : 0.42)], size.y * 0.32 * min(1, shape / 1.5))
    }

    mutating func picture(of moment: LookMoment) -> AuroraPicture {
        let motion = moment.isCalm ? 0 : moment.motion, live = moment.live, shape = moment.size.x / moment.size.y
        time += moment.seconds * motion
        let listen = listen.move(to: moment.isTalking ? 1 : 0, speed: 3.4, in: moment), think = think.glow(to: moment.isThinking ? 1 : 0, speed: 5, in: moment)
        let level = level.glow(to: min(moment.level, 1.2), speed: 14, in: moment), kicks = moment[.drums].beats(.kick).filter { $0.age < Self.lasts }
        var picture = AuroraPicture(), uniforms = AuroraUniforms()

        // Whoever looks stands low over the water, and walks a little way round the curtain when it is turned by hand.
        let turned = 0.9 * tanh((moment.turn.x + 0.056 * sin(time * 0.21)) * 0.6 / 0.9), far = far.move(to: mix(2.05, 2.2, listen), speed: 3, in: moment)
        let high = min(max(0.21 + moment.turn.y * 180 / .pi * 0.006 * (1 - listen), 0.05), 0.6), sight = 0.50, raised = 0.25
        let facing = SIMD2(sin(turned), cos(turned)), eye = SIMD3(facing.x * far, high, facing.y * far)
        (uniforms.eye, uniforms.facing) = (SIMD3<Float>(eye), SIMD2<Float>(facing))
        (uniforms.lens, uniforms.raised) = ([Float(sight * shape), Float(sight)], Float(raised))

        for index in presses.indices { presses[index].age += moment.seconds }
        presses = presses.filter { $0.age < Self.lasts }
        if let press = moment.press, motion > 0 {
            let at = SIMD2((press.x / moment.size.x * 2 - 1) * sight * shape, (1 - press.y / moment.size.y * 2 + raised) * sight)
            let way = SIMD3(facing.y * at.x - facing.x, at.y, -facing.x * at.x - facing.y), isWater = at.y < -0.06, reach = isWater ? -high / way.y : (eye.z + 0.1) / -way.z
            presses = (presses + [Press(x: eye.x + way.x * reach, z: isWater ? eye.z + way.z * reach : -0.1)]).suffix(4)
        }

        // Every kick sends a fold along the cloth and a ring over the water, and so does a press.
        var folds: [Fold] = [], rings: [SIMD4<Double>] = []
        for press in presses.reversed() {
            let age = press.age
            folds.append(Fold(place: abs(press.x) * 1.1 + age * 1.5, strength: 0.75 * motion * Self.fading(age, rise: 0.16, fall: 1.3), width: 0.34))
            rings.append(SIMD4(age * 0.62, 0.10 * Self.fading(age, rise: 0.08, fall: 1.3), press.x, press.z))
        }
        for kick in kicks {
            let age = kick.age, strength = kick.strength * live * motion
            folds.append(Fold(place: 0.12 + age * 2.1, strength: 0.34 * strength * Self.fading(age, rise: 0.12, fall: 0.9), width: 0.30))
            rings.append(SIMD4(0.05 + age * 0.66, 0.055 * strength * Self.fading(age, rise: 0.08, fall: 1.15), 0, 0.02))
        }
        uniforms.ringCount = fill(&uniforms.rings, with: rings.map { SIMD4<Float>($0) })
        // On the way to the timeline it is drawn aside until there is nothing left of it.
        let parted = smooth(0, 1, moment.passage), open = 0.92 * listen * min(1, shape / 1.5) + 1.75 * parted * max(1, shape / 1.6), sway = 0.40 * sin(time * 0.23 + 0.6) + 0.16 * sin(time * 0.41)
        picture.edges = hang(open: open, loose: mix(1, 1.15, listen) + 0.35 * parted, back: mix(0.62, 0.80, listen), tilt: (1 - listen) * (1 - parted) * sway, folds)
        (uniforms.open, uniforms.edge) = (Float(open - 0.001), Float(0.001 + 0.20 * min(1, (listen + parted) * 5)))

        // Three layers hang close together, so light has a little depth in the folds. Where the cloth faces whoever looks, nobody can tell
        // them apart, so there the middle one shines for all three. A line is only on that one, or its bends would be seen three times.
        // Another layer far behind shows what was played before.
        let dim = Float(mix(1, 0.55, listen)), middle = 0.286 * dim, outer = 0.208 * dim, shine = Float(0.4 * think)
        let sheets = [
            AuroraSheet(forward: 0.05, back: 1.15, up: 0.02, late: 0.22, light: [0.17, 0.17] * dim, soft: [2.6, 2.6], own: [1, 1], lines: 0, agent: 0),
            AuroraSheet(forward: -0.0034, back: 0.10, up: 0.012, late: 0, light: [outer, 0], soft: [0.8, 0.8], own: [1, 0], lines: 0, agent: shine),
            AuroraSheet(forward: 0, back: 0.10, up: 0.012, late: 0, light: [middle, middle + 2 * outer], soft: [0, 0.47], own: [1, 3], lines: 3, agent: shine),
            AuroraSheet(forward: 0.0034, back: 0.10, up: 0.012, late: 0, light: [outer, 0], soft: [0.8, 0.8], own: [1, 0], lines: 0, agent: shine),
        ]
        fill(&uniforms.sheets, with: sheets)
        uniforms.cool = SIMD3<Float>(0.05, 0.10, 0.24) * Float(mix(0.62, 0.30, moment.isAnything))
        uniforms.wander = [Float((time * 0.012).wrapped(to: 1)), Float((time * 0.009).wrapped(to: 1))]
        uniforms.head = Float(moment.head.wrapped(to: 1) * 2.6 - 1.3)

        // The light on it.
        picture.notes = Self.notes(in: moment)
        for line in moment.lines { picture.lines.add(line, strength: 1, place: line.isVoice ? Self.voice : Self.melody) }
        (uniforms.loop, uniforms.lineCount) = (Float(Song.beats * moment.secondsPerBeat), Int32(picture.lines.all.count))

        // Somebody's voice is a ribbon between its two halves.
        let hum = SIMD3(2.3, -3.7, 5.9) * time * 1.2
        uniforms.hums = SIMD3<Float>(SIMD3(Self.turn(hum.x), Self.turn(hum.y), Self.turn(hum.z)))
        (uniforms.loud, uniforms.wide, uniforms.voice) = (Float(0.012 + 0.085 * level), Float(min(1.05, 0.62 * shape)), Float(listen * (0.55 + 0.7 * level) * (1 - smooth(0, 0.4, moment.passage))))

        uniforms.ripples = SIMD3<Float>(SIMD3(Self.turn(time * 0.9), Self.turn(-time * 1.2), Self.turn(time * 1.7)))
        picture.uniforms = uniforms
        return picture
    }

    /// How much there is left of a blow. It is gone before anything forgets it.
    private static func fading(_ age: Double, rise: Double, fall: Double) -> Double { smooth(0, rise, age) * exp(-age * fall) * smooth(lasts, lasts - 0.8, age) }
    private static let lasts = 3.4

    /// Waves come again after a whole turn, and small numbers stay exact however long the song has been playing.
    private static func turn(_ angle: Double) -> Double { angle.remainder(dividingBy: 2 * .pi) }
}
