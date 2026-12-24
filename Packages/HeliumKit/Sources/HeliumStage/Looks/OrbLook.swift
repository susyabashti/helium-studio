import Foundation
import HeliumSong
import HeliumStageTypes
import simd

struct OrbPicture {
    var uniforms = OrbUniforms()
    var lines = LookLines()
}

/// Orb: the song as one drop of liquid glass in a dark room.
///
/// Every part of the song has a lamp somewhere around the drop, and it burns when the part plays. The drop has no light of its own. What
/// there is to see is the lamps, bent and split into colours by a surface that moves: every kick sends a wave up, the bass leans the
/// drop over, and a voice makes it shiver. Each chord turns the lamps a little.
struct OrbLook {
    static let finish = Finish(exposure: 1, bloom: 0.055, spread: 0.80, bleach: 0.6)

    private var time = 0.0, flow = 0.0, drift = 0.0
    private var pace = Ease(), listen = Ease(), think = Ease(), level = Ease(), hum = Ease(), wide = Ease(), chord = Ease(), climb = Ease()
    private var lean = Ease(), push = Ease(), dust = Ease()
    private var lamps = [Ease](repeating: Ease(), count: parts.count), heads: [Ease] = []
    /// How often a kick has sent up a wave, and the last one that did.
    private var waves = 0, kick: Int?
    private var presses: [Press] = []

    /// A press sends a ring over the surface.
    private struct Press { var place: SIMD3<Double>, age = 0.0 }

    // MARK: - The room

    /// The lamp of one part of the song. It stands behind the drop and is seen through it, so it lights the rim on the other side. All
    /// angles are in degrees: `rim` is where its light is to be seen, from the right and against the clock, and `away` counts from
    /// whoever looks.
    private struct Lamp {
        var role: Role
        var rim, away: Double
        var size, soft: SIMD2<Double>
        var color: SIMD3<Double>
    }

    private static let parts = [
        Lamp(role: .drums, rim: 176, away: 143, size: [0.56, 0.055], soft: [0.36, 0.080], color: [1.80, 0.90, 0.46]),
        Lamp(role: .bass, rim: 214, away: 141, size: [0.30, 0.045], soft: [0.28, 0.075], color: [1.70, 0.66, 0.36]),
        Lamp(role: .chords, rim: 330, away: 144, size: [0.30, 0.045], soft: [0.28, 0.075], color: [1.60, 1.12, 0.42]),
        Lamp(role: .stabs, rim: 92, away: 137, size: [0.55, 0.055], soft: [0.35, 0.090], color: [0.05, 0.40, 1.60]),
        Lamp(role: .shaker, rim: 46, away: 139, size: [0.35, 0.050], soft: [0.30, 0.080], color: [0.10, 0.62, 1.70]),
        Lamp(role: .arpeggio, rim: 6, away: 143, size: [0.50, 0.055], soft: [0.35, 0.080], color: [0.06, 0.40, 2.00]),
        Lamp(role: .melody, rim: 270, away: 145, size: [0.70, 0.075], soft: [0.40, 0.090], color: [0.50, 0.50, 1.80]),
        Lamp(role: .voice, rim: 134, away: 141, size: [0.35, 0.050], soft: [0.30, 0.080], color: [1.20, 1.24, 1.36]),
    ]

    /// How far a chord turns all of them, by its root from C on.
    private static let turns: [Double] = [-5, 9, 0, -11, 5, 15, -8, -13, 12, 8, -16, -3]

    /// The light of the house shows that there is glass, and a voice is white.
    private static let house = SIMD3(0.42, 0.58, 1.0), white = SIMD3(1.05, 1.08, 1.2)

    private static func lamp(at around: Double, _ away: Double, size: SIMD2<Double>, soft: SIMD2<Double>, _ color: SIMD3<Double>) -> OrbLamp {
        let a = around * .pi / 180, b = min(max(away, 20), 172) * .pi / 180
        return OrbLamp(
            way: [Float(cos(a) * sin(b)), Float(sin(a) * sin(b)), Float(cos(b))], side: [Float(-sin(a)), Float(cos(a)), 0],
            up: [Float(cos(a) * cos(b)), Float(sin(a) * cos(b)), Float(-sin(b))], color: SIMD3<Float>(color), size: SIMD2<Float>(size), soft: SIMD2<Float>(soft)
        )
    }

    // MARK: - The surface

    /// Which ways the waves in the silk run. Each is finer than the one before it.
    private static let folds: [simd_float3x3] = (0..<Int(OrbFoldCount)).map { index in
        let step = Double(index), way = normalize(SIMD3(0.3 + step, 1, 0.7 - step * 0.6)), angle = 1.1 + step * 1.7, fine = 2 * pow(1.45, step)
        let c = cos(angle), s = sin(angle), rest = way * (1 - c)
        return simd_float3x3(
            SIMD3<Float>((rest.x * way + SIMD3(c, way.z * s, -way.y * s)) * fine),
            SIMD3<Float>((rest.y * way + SIMD3(-way.z * s, c, way.x * s)) * fine),
            SIMD3<Float>((rest.z * way + SIMD3(way.y * s, -way.x * s, c)) * fine)
        )
    }

    /// Waves come again after a whole turn, and small numbers stay exact however long the song has been playing.
    private static func turn(_ angle: Double) -> Float { Float(angle.remainder(dividingBy: 2 * .pi)) }

    // MARK: - One picture

    /// Where the drop is, and how large while the music plays and while somebody talks, in points.
    private static func place(in size: SIMD2<Double>, onWall: Double) -> (middle: SIMD2<Double>, playing: Double, listening: Double) {
        let shape = size.x / size.y
        return ([size.x / 2, size.y * mix(shape < 1 ? 0.46 : 0.475, 0.5, onWall)], size.y / max(mix(3.0, 2.6, onWall), 2.52 / shape), size.y / max(2.62, 2.24 / shape))
    }

    /// The room for words. The front of the drop smooths out behind them.
    static func words(in size: SIMD2<Double>, onWall: Bool) -> (middle: SIMD2<Double>, radius: Double) {
        let place = place(in: size, onWall: onWall ? 1 : 0)
        return (place.middle, place.listening * 0.74)
    }

    mutating func picture(of moment: LookMoment) -> OrbPicture {
        let motion = moment.isCalm ? 0 : moment.motion, live = moment.live, some = moment.isAnything
        let loud = min(moment.tracks.reduce(0) { $0 + min($1.presence, $1.loudness) } / 4, 1)
        time += moment.seconds * motion
        flow += moment.seconds * motion * pace.glow(to: moment.isTalking ? 0.35 : 0.55 + 0.55 * loud * live, speed: 2, in: moment)
        let listen = listen.move(to: moment.isTalking ? 1 : 0, speed: 4.2, in: moment), think = think.glow(to: moment.isThinking ? 1 : 0, speed: 5, in: moment)
        let level = level.glow(to: min(moment.level, 1.2), speed: 16, in: moment) * listen, hum = hum.glow(to: moment.isHumming ? 1 : 0, speed: 4, in: moment)
        let quiet = max(listen, 0.6 * think), drums = moment[.drums], low = moment[.bass], arpeggio = moment[.arpeggio], shaker = moment[.shaker]
        var picture = OrbPicture(), uniforms = OrbUniforms()

        // How bright each lamp is. A part that is new switches its lamp on: that flares, and a ring runs over the glass from that side.
        var touches = presses.map { (place: $0.place, age: $0.age) }
        let lights = zip(Self.parts.indices, Self.parts).map { index, lamp in
            let part = moment[lamp.role], light = lamps[index].glow(to: 0.42 * part.presence + 0.75 * min(1.3 * part.presence, part.loudness), speed: lamp.role == .drums ? 26 : 13, in: moment)
            guard part.age < 4, motion > 0 else { return light }
            let rim = lamp.rim * .pi / 180
            touches.append(([cos(rim) * 0.92, sin(rim) * 0.92, 0.39], part.age))
            return light + 1.9 * blow(part.age, fall: 1.5, rise: 0.25) * smooth(0, 0.3, part.presence) * motion * live
        }
        func light(_ role: Role) -> Double { lights[Self.parts.firstIndex { $0.role == role }!] }

        // Every chord turns the room a little, and so does the hand.
        let there = moment.isCalm ? nil : moment.chord, presence = moment.chords?.presence ?? 0
        let turned = chord.move(to: there.map { Self.turns[$0.now.root] * smooth(0, 0.3, presence) } ?? 0, speed: 3.2, damping: 0.8, in: moment)
        let turn = turned + (moment.turn.x + 0.056 * sin(time * 0.21)) * 180 / .pi * 0.9, tip = moment.turn.y * 180 / .pi * 0.5, dim = 1 - 0.62 * quiet
        var room: [OrbLamp] = []
        func hang(_ around: Double, _ away: Double, _ size: SIMD2<Double>, _ soft: SIMD2<Double>, _ color: SIMD3<Double>, _ light: Double) {
            if light > 0.002 { room.append(Self.lamp(at: around, away, size: size, soft: soft, color * light)) }
        }
        for (lamp, light) in zip(Self.parts, lights) { hang(lamp.rim + 180 + turn, lamp.away, lamp.size, lamp.soft, lamp.color, light * 0.92 * dim) }

        // In front there is a low, wide light that glitters with the arpeggio, and one overhead that the piano plays.
        let key = (0.42 + 0.26 * some + 0.62 * light(.arpeggio) + 0.30 * light(.shaker)) * (1 - 0.86 * quiet), over = (0.34 + 0.20 * some) * (1 - 0.7 * quiet)
        hang(270 + turn * 0.12, 64 + tip, [0.50, 0.060], [0.11, 0.045], [0.03, 0.84, 1.75], 2.5 * key * dim)
        hang(270 + turn * 0.12, 66 + tip, [1.25, 0.040], [0.55, 0.060], [0.05, 0.10, 0.95], 0.9 * key * dim)
        hang(84 + turn * 0.6, 70 - tip, [0.85, 0.16], [0.40, 0.16], [0.01, 0.10, 1.25], 1.35 * (over + 0.5 * light(.stabs)) * dim)
        hang(80 + turn * 0.6, 66 - tip, [0.20, 0.07], [0.10, 0.09], [0.02, 0.85, 1.5], (0.25 * some + 2.1 * light(.stabs)) * dim)
        hang(180 + turn, 96, [0.60, 0.020], [0.40, 0.050], [0.55, 0.60, 1.0], (0.12 + 0.25 * light(.melody)) * dim)
        // The agent is one lamp that goes round while it works.
        hang(90 - moment.head * 360, 124, [0.30, 0.10], [0.22, 0.09], Self.white, 4.4 * think)
        uniforms.lampCount = fill(&uniforms.lamps, with: room)

        // Two hoops behind the drop light its whole rim: the light of the house, and somebody's voice, which makes its hoop tremble.
        let wave = SIMD3(1, -1.6, 2.6) * time * 2.4
        uniforms.hoops.0 = OrbHoop(color: SIMD3<Float>(Self.house * 0.15 * (1 - 0.35 * some) * (1 - 0.6 * listen)), waves: .zero, reach: 0.60, width: 0.05, soft: 0.11, tremble: 0)
        uniforms.hoops.1 = OrbHoop(
            color: SIMD3<Float>(Self.white * (0.62 * listen + 0.80 * level)), waves: [Self.turn(wave.x), Self.turn(wave.y), Self.turn(wave.z)],
            reach: 0.66, width: Float(0.062 + 0.030 * level), soft: 0.050, tremble: Float(0.10 * level * motion)
        )

        // The silk. Its folds get deeper with the bass, and the front clears behind words.
        let push = push.glow(to: low.level(), speed: 9, in: moment) * motion, melody = moment[.melody].presence
        for (index, turn) in Self.folds.enumerated() {
            let step = Double(index), sway = SIMD3(1.4 + 0.30 * sin(time * 0.13), 1.03 + 0.30 * sin(time * 0.17 + 1), -1.2 + 0.30 * sin(time * 0.11 + 2))
            let shift = sway * (1 + step * 0.35) + SIMD3(1.7, 4.1, 2.3) * (step + 1)
            withUnsafeMutableBytes(of: &uniforms.folds) { $0.bindMemory(to: OrbFold.self)[index] = OrbFold(turn: turn, shift: SIMD3<Float>(shift), strength: Float(0.46 * pow(0.62, step))) }
        }
        uniforms.flow = [Self.turn(flow), Self.turn(1.3 + flow * 2.36), Self.turn(2.1 + flow * 2.45)]
        uniforms.folded = Float(0.0215 * (1 + 0.30 * push) * mix(1, 0.55, quiet) * mix(1, 0.6, hum) * mix(0.6, 1, live))
        uniforms.clear = Float(max(quiet, 0.55 * hum, 0.35 * melody))
        (uniforms.voice, uniforms.tremor) = (Float(0.0045 * level * min(motion, 1)), Self.turn(time * 9))

        // One wave for every kick. All of them climb by one on the beat, and glide in between.
        let kicks = drums.beats(.kick), struck = Set(kicks.map(moment.number)), newest = struck.max()
        if let kick, motion > 0, live > 0.5 { waves += struck.filter { $0 > kick }.count }
        kick = max(newest ?? .min, kick ?? .min)
        drift += moment.seconds * motion * 0.10 * (1 - 0.7 * drums.presence * live)
        let thump = kicks.reduce(0) { max($0, $1.strength * blow($1.age, fall: 7)) } * live * motion
        uniforms.beat = Float((0.0044 + 0.0036 * drums.presence + 0.0024 * thump) * (1 - 0.8 * quiet))
        uniforms.climb = Self.turn((climb.move(to: Double(waves), speed: 8.5, in: moment) + drift) * 2 * .pi)
        uniforms.wobble = [Self.turn(flow * 0.21), Self.turn(1 - flow * 0.17)]

        // The bass leans it toward the side of its note.
        let side = lean.move(to: moment.isCalm ? 0 : low.hits.first.map { min(max(Double($0.pitch - 44) / 9, -2), 2) } ?? 0, speed: 7, in: moment) * 0.9
        let way = normalize(SIMD3(sin(side), 0.25, cos(side)))
        uniforms.lean = [Float(way.x), Float(way.y), Float(way.z), Float(0.016 * push)]

        // Where the drop is. It gets larger around somebody's words.
        let place = Self.place(in: moment.size, onWall: moment.onWall), scale = moment.scale
        let radius = mix(place.playing, place.listening, wide.move(to: moment.isTalking ? 1 : 0, speed: 4.2, damping: 0.82, in: moment)) * (1 + 0.012 * thump + 0.02 * level)
        let extent = (scale * max(place.playing, place.listening) * 1.18).rounded(.up) * 2
        (uniforms.size, uniforms.middle, uniforms.radius) = (SIMD2<Float>(moment.size * scale), SIMD2<Float>(place.middle * scale), SIMD2<Float>(scale * radius))
        (uniforms.corner, uniforms.extent) = (SIMD2<Float>((place.middle * scale - extent / 2).rounded(.down)), SIMD2<Float>(extent))

        for index in presses.indices { presses[index].age += moment.seconds }
        presses = presses.filter { $0.age < 2.4 }
        if let press = moment.press, motion > 0 {
            let at = (press - place.middle) / radius * [1, -1], away = length(at)
            if away < 1 { presses = (presses + [Press(place: [at.x, at.y, (1 - away * away).squareRoot()])]).suffix(4) }
        }
        uniforms.touchCount = fill(&uniforms.touches, with: touches.filter { $0.age < 2.4 }.sorted { $0.age < $1.age }.map { place, age in
            OrbTouch(from: SIMD3<Float>(normalize(place)), reach: Float(0.03 + age * 1.25), height: Float(0.022 * smooth(0, 0.10, age) * exp(-age * 1.5) * smooth(2.4, 1.6, age)), width: Float(0.11 + age * 0.06))
        })

        // Melodies hang inside the drop, and voices below them.
        var sung: [Float] = []
        for (index, line) in moment.lines.enumerated() {
            if index == heads.count { heads.append(Ease()) }
            let sound = heads[index].glow(to: Double(line.point(at: moment.beat).width) * live, speed: 14, in: moment), count = picture.lines.all.count
            picture.lines.add(line, at: moment, strength: 1 - quiet, place: line.isVoice ? -0.42 : 0)
            if picture.lines.all.count > count { sung.append(Float(sound * (0.6 + 0.5 * light(line.isVoice ? .voice : .melody)))) }
        }
        uniforms.lineCount = fill(&uniforms.sung, with: sung)

        // Every step of the arpeggio lets go of its own part of the dust.
        var puffs = [SIMD2<Double>](repeating: .zero, count: Int(OrbPuffCount))
        for hit in arpeggio.hits + shaker.hits where hit.age < 2.6 {
            let ease = smooth(2.6, 1.8, hit.age), blown = hit.age * 2.6 * exp(1 - hit.age * 2.6)
            puffs[Int((hit.beat * 4).rounded()) % puffs.count] += SIMD2(blown * motion, 2.2 * blow(hit.age, fall: 2.8) * live) * ease * hit.strength
        }
        fill(&uniforms.puffs, with: puffs.map { SIMD2<Float>($0) })
        uniforms.dust = Float(dust.glow(to: 0.10 + 0.42 * arpeggio.presence + 0.30 * shaker.presence, speed: 2.5, in: moment) * (1 - 0.7 * quiet))
        (uniforms.shine, uniforms.time) = (Float(0.35 + 0.5 * light(.shaker) + 0.4 * light(.arpeggio)), Float(time))

        picture.uniforms = uniforms
        return picture
    }
}
