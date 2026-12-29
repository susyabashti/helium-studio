import Foundation
import HeliumStageTypes
import simd

struct BloomPicture {
    var uniforms = BloomUniforms()
    var threads = LookLines()
}

/// Bloom: the song as a flower woven from points of light.
///
/// Sound opens at the heart and travels out through the petals, so the flower is always the last few seconds of the song.
/// Every chord has its own shape, and a new one grows through the flower from the inside.
struct BloomLook {
    static let finish = Finish(exposure: 1.15, bloom: 0.060, spread: 0.82, bleach: 0.5)

    private var time = 0.0, roll = 0.0
    private var listen = Ease(), think = Ease(), level = Ease(), open = Ease(), lean = Ease(), radius = Ease()
    private var swell = Ease(), push = Ease(), chord = Ease(), glitter = Ease()
    /// Seconds since each press. A ring of light runs outward from it.
    private var presses: [Double] = []
    private var forms = Turn<Form>()

    // MARK: - Shapes

    /// How a chord looks.
    private struct Form {
        var petals, weave, twist, width: Double
        /// The two colours of the weave.
        var tint: [SIMD3<Float>]

        /// Before there are any chords.
        static let bud = Form(petals: 6, weave: 9, twist: 3.4, width: 0.17, tint: Form.tint(of: 2))

        private init(petals: Double, weave: Double, twist: Double, width: Double, tint: [SIMD3<Float>]) {
            (self.petals, self.weave, self.twist, self.width, self.tint) = (petals, weave, twist, width, tint)
        }

        /// It has twice as many petals as its third has semitones, and one fewer with a seventh. Minor winds one way and major the other.
        init(_ chord: ChordShape) {
            let hasSeventh = chord.seventh != 0
            petals = Double(chord.third * 2 - (hasSeventh ? 1 : 0))
            weave = hasSeventh ? Double(chord.seventh) : 12
            twist = (chord.third == 3 ? 1 : -1) * (hasSeventh ? 5.4 : 4.2)
            width = hasSeventh ? 0.205 : 0.165
            tint = Self.tint(of: chord.root)
        }

        /// The colours turn with the note the chord stands on.
        private static func tint(of root: Int) -> [SIMD3<Float>] {
            switch (root + 10) % 12 {
            case 0: [[0.13, 0.09, 1.0], [0.01, 0.34, 1.0]]
            case 3: [[0.36, 0.06, 1.0], [0.95, 0.10, 0.50]]
            case 5: [[0.02, 0.22, 1.0], [0.02, 0.72, 0.74]]
            case let step:
                [0.0, 0.5].map { layer in
                    let turn = Double(step) / 12 * 2.2 + layer, red = 0.25 + 0.25 * sin(turn * 3), green = 0.22 + 0.2 * sin(turn * 2 + 1)
                    return SIMD3(Float(red), Float(green), 1)
                }
            }
        }

        func shape(width share: Double, spin: Double) -> BloomShape {
            BloomShape(petals: Float(petals), twist: Float(twist), width: Float(width * share), turn: Float(-spin * petals), weave: Float(weave))
        }
    }

    /// Where the flower is, in points.
    private static func place(in size: SIMD2<Double>, onWall: Double) -> (middle: SIMD2<Double>, radius: Double, small: Double) {
        let aspect = size.x / size.y, middle = mix(aspect < 1 ? 0.45 : 0.47, 0.5, onWall)
        return ([size.x / 2, size.y * middle], size.y * min(mix(0.52, 0.56, onWall), 0.47 * aspect), size.y * min(0.40, 0.47 * aspect))
    }

    /// The room for words: the flower opens around them.
    static func words(in size: SIMD2<Double>, onWall: Bool) -> (middle: SIMD2<Double>, radius: Double) {
        let place = place(in: size, onWall: onWall ? 1 : 0)
        return (place.middle, place.small * 0.84)
    }

    // MARK: - One picture

    mutating func picture(of moment: LookMoment) -> BloomPicture {
        let motion = moment.isCalm ? 0 : moment.motion, move = min(motion, 1), live = moment.live
        time += moment.seconds * motion
        roll += moment.seconds * motion * 2.2
        let listen = listen.move(to: moment.isTalking ? 1 : 0, speed: 4.4, in: moment), think = think.glow(to: moment.isThinking ? 1 : 0, speed: 5, in: moment)
        let level = level.glow(to: moment.level, speed: 16, in: moment), open = open.move(to: moment.isTalking ? 1 : 0, speed: 4.2, damping: 0.9, in: moment)
        let drums = moment[.drums], bass = moment[.bass].level(), stabs = moment[.stabs], arpeggio = moment[.arpeggio], shaker = moment[.shaker]

        var picture = BloomPicture(), uniforms = BloomUniforms()

        // Shape. The front of a new chord crosses the flower in a little over a second.
        let chord = moment.chord, presence = moment.chords?.presence ?? 0
        let (new, old, age) = forms.follow(chord, in: moment, for: 1.3, rest: .bud, Form.init)
        let share = mix(0.62, 1, presence) * (1 + 0.10 * move * swell.glow(to: bass, speed: 10, in: moment)), spin = time * 0.22
        (uniforms.shape, uniforms.old) = (new.shape(width: share, spin: spin), old.shape(width: share, spin: spin))
        uniforms.color = (new.tint[0], new.tint[1], old.tint[0], old.tint[1])
        uniforms.front = Float(age / 0.95)
        // The petals fold up just before the chord and fall open on it.
        let fold = chord.map { mix(1 - land($0.age, speed: 3.6, damping: 0.46), 1, smooth(0.7, 0, $0.left)) } ?? 0
        uniforms.fold = Float(fold * presence * motion * (1 - listen) * live)
        (uniforms.open, uniforms.thin) = (Float(open), Float(listen))
        (uniforms.voice, uniforms.time) = (Float(0.018 * level * listen + 0.003 * listen), Float(time))
        uniforms.heart = Float(mix(0.235, 0.84, open) * (1 + 0.03 * move * push.glow(to: bass, speed: 9, in: moment)))
        uniforms.tips = Float(mix(1, 1.06, open))

        // What runs through it.
        presses = presses.map { $0 + moment.seconds }.filter { $0 < 3 }
        if moment.press != nil { presses = (presses + [0]).suffix(3) }
        var kicks = presses.map { SIMD4<Float>(Float($0 / 1.25), Float(0.9 * smooth(0, 0.05, $0) * exp(-$0 * 1.1)), Float(exp(-$0 * 0.7)), 0) }
        kicks += drums.beats(.kick).filter { $0.age < 3.6 }.map { hit in
            let force = hit.strength * live
            return [Float(hit.age / 1.25), Float(force * 0.95 * smooth(0, 0.05, hit.age) * exp(-hit.age * 1.1) * mix(0.35, 1, motion)), Float(force * exp(-hit.age * 0.7) * motion), 0]
        }
        let stabbed = stabs.strikes.filter { $0.age < 2.4 }.map { hit in
            SIMD4<Float>(Float(hit.age / 1.5), Float(0.8 * hit.strength * live * smooth(0, 0.03, hit.age) * exp(-hit.age * 1.5)), 0, 0)
        }
        // The arpeggio goes round once a bar while it drifts outward, so its notes lie on a spiral.
        let sparks = arpeggio.hits.filter { $0.age < 1.9 }.map { hit in
            SIMD4<Float>(Float(0.10 + hit.age / 2.2 + hit.row * 0.018), Float(-(hit.beat / 4 + 0.25) * 2 * .pi), Float(live * hit.strength * smooth(0, 0.02, hit.age) * exp(-hit.age * 1.7)), 0)
        }
        uniforms.kickCount = fill(&uniforms.kicks, with: kicks)
        uniforms.stabCount = fill(&uniforms.stabs, with: stabbed)
        uniforms.sparkCount = fill(&uniforms.sparks, with: sparks)

        // Light.
        let some = moment.isAnything, sung = self.chord.glow(to: moment[.chords].level(full: 2.2), speed: 7, in: moment)
        uniforms.light = Float((mix(0.10, 0.34, some) + 0.24 * sung) * (1 + 0.5 * listen))
        uniforms.core = Float(mix(0.8, 1, some) * (1 + 0.4 * sung) * (1 + 1.2 * listen))
        uniforms.glint = Float(0.0025 + 0.012 * glitter.glow(to: shaker.level(), speed: 18, in: moment) + 0.003 * drums.presence)
        (uniforms.glintLight, uniforms.glintTime) = (Float(3.2 * live), Float(time * 0.55))

        // It leans back, and turns to face whoever talks.
        let free = 1 - listen, place = Self.place(in: moment.size, onWall: moment.onWall)
        let lean = lean.move(to: moment.isTalking ? 0 : 49, speed: 3.6, damping: 0.86, in: moment) * .pi / 180 - moment.turn.y * 0.8 * free
        let turn = moment.turn.x * 0.9 + 0.16 * sin(time * 0.13) * free, side = 0.10 * sin(time * 0.19 + 1) * free
        let radius = radius.move(to: moment.isTalking ? place.small : place.radius, speed: 4, damping: 0.84, in: moment) * (1 + 0.02 * level * listen)
        let distance = 4.6, near = 0.1, far = 40.0, zoom = radius * 2 / moment.size.y * distance, across = moment.size.y / moment.size.x
        let x = place.middle.x / moment.size.x * 2 - 1, y = 1 - place.middle.y / moment.size.y * 2
        let lens = simd_double4x4(rows: [[zoom * across, 0, -x, 0], [0, zoom, -y, 0], [0, 0, far / (near - far), near * far / (near - far)], [0, 0, -1, 0]])
        let leaning = simd_double4x4(rows: [[1, 0, 0, 0], [0, cos(lean), sin(lean), 0], [0, -sin(lean), cos(lean), -distance], [0, 0, 0, 1]])
        let rolling = simd_double4x4(rows: [[cos(side), 0, sin(side), 0], [0, 1, 0, 0], [-sin(side), 0, cos(side), 0], [0, 0, 0, 1]])
        let turning = simd_double4x4(rows: [[cos(turn), -sin(turn), 0, 0], [sin(turn), cos(turn), 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]])
        uniforms.viewProjection = single(lens * leaning * rolling * turning)
        (uniforms.lens, uniforms.focus, uniforms.blur) = (Float(radius * moment.scale.y * distance), Float(distance), Float(0.010 * free))
        (uniforms.roll, uniforms.fieldRoll, uniforms.fieldLight) = (Float(roll), Float(roll * 0.35), Float(0.55 * (1 - 0.8 * listen)))
        (uniforms.head, uniforms.think) = (Float(.pi / 2 - moment.head * 2 * .pi - turn), Float(think * 2.6))

        // On the way to the timeline every point has a place in one of the lanes, the heart of the flower at the top and its tips at the bottom.
        if moment.passage > 0, let layout = moment.layout {
            let size = moment.size, frame = layout.frame
            uniforms.laneCount = fill(&uniforms.lanes, with: layout.rows.map { row -> BloomLane in
                let middle = 1 - 2 * Double(row.frame.midY) / size.y, reach = Double(row.frame.height) * TimelineLayout.glass / size.y
                return BloomLane(color: row.lane.look.color, middle: Float(middle), reach: Float(reach))
            })
            (uniforms.way, uniforms.turn) = (Float(moment.passage), Float(turn))
            (uniforms.along, uniforms.grain) = ([Float(frame.midX / size.x * 2 - 1), Float(frame.width / size.x)], Float(1.5 * moment.scale.y))
        }

        // Voices lie further out than the melody.
        for line in moment.lines { picture.threads.add(line, strength: free * smooth(0.35, 0, moment.passage), place: line.isVoice ? 0.80 : 0.56) }
        picture.uniforms = uniforms
        return picture
    }
}
