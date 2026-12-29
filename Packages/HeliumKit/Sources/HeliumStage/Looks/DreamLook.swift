import Foundation
import HeliumSong
import HeliumStageTypes
import simd

struct DreamPicture {
    var uniforms = DreamUniforms()
    var lines = LookLines()
}

/// Dream: cells of glass, a weave of dots and pixels, all at once.
///
/// One drop divides, and its cells divide, and theirs, for as long as the song goes on. Time runs outward. Every ring keeps the chord
/// it was born with, and the melody bends its arms, so the disc remembers the last bars.
struct DreamLook {
    static let finish = Finish(exposure: 1.15, bloom: 0.075, spread: 0.84, bleach: 0.3)

    private var time = 0.0
    private var listen = Ease(), think = Ease(), level = Ease(), chord = Ease(), bass = Ease(), push = Ease(), open = Ease(), turn = Ease()
    private var wire = Eases()
    private var drops: [Int: Drop] = [:], veil = Veil()
    /// How often the piano has been struck, and the last time.
    private var strikes = 0, strike: Int?
    private var presses: [Press] = []

    /// A new drop begins every two beats.
    private static let beats = 2.0
    private static let still = 0.62

    /// What all cells that came from one drop have in common.
    private struct Drop {
        /// Before there are any chords it is a drop of D and A.
        var cells = 6.0, one = hue(of: 2), other = hue(of: 9)
        /// How often the piano had been struck when it began.
        var strikes = 0

        /// It divides into twice as many cells as its third has semitones, and one fewer with a seventh.
        init(_ chord: ChordShape?, strikes: Int) {
            self.strikes = strikes
            guard let chord else { return }
            (cells, one, other) = (Double(chord.third * 2 - (chord.seventh != 0 ? 1 : 0)), hue(of: chord.root), hue(of: chord.root + 7))
        }
    }

    /// A press lights a cell, and the light runs on to the cells that came before it.
    private struct Press { var drop: Int, angle: Double, age = 0.0 }

    /// Where the disc is, in points.
    private static func place(in size: SIMD2<Double>, onWall: Double) -> (middle: SIMD2<Double>, radius: Double) {
        let isTall = size.x < size.y
        return ([size.x / 2, size.y * mix(isTall ? 0.45 : 0.475, 0.5, onWall)], min(size.y * mix(0.465, 0.48, onWall), size.x * (isTall ? 0.50 : 0.47)))
    }

    /// The room for words. The disc opens around them.
    static func words(in size: SIMD2<Double>, onWall: Bool) -> (middle: SIMD2<Double>, radius: Double) {
        let place = place(in: size, onWall: onWall ? 1 : 0)
        return (place.middle, place.radius * 0.56)
    }

    // MARK: - One picture

    mutating func picture(of moment: LookMoment) -> DreamPicture {
        let motion = moment.isCalm ? 0 : moment.motion, move = min(motion, 1), live = moment.live
        time += moment.seconds * motion
        let listen = listen.move(to: moment.isTalking ? 1 : 0, speed: 4.2, in: moment), think = think.glow(to: moment.isThinking ? 1 : 0, speed: 5, in: moment)
        let level = level.glow(to: min(moment.level, 1.2), speed: 18, in: moment), some = moment.isAnything, force = live * (1 - 0.6 * listen)
        let drums = moment[.drums], shaker = moment[.shaker], stabs = moment[.stabs], low = moment[.bass]
        let sung = chord.glow(to: moment[.chords].level(full: 2.2), speed: 8, in: moment), bass = bass.glow(to: low.level(), speed: 12, in: moment)
        let kick = drums.beats(.kick).reduce(0) { $0 + $1.strength * blow($1.age, fall: 7) } * force
        let clap = drums.beats(.clap).reduce(0) { $0 + $1.strength * blow($1.age, fall: 6) } * force

        var picture = DreamPicture(), uniforms = DreamUniforms()

        // Time, counted in divisions. Every beat pushes it on, and it glides in between. With less motion asked for it stands still.
        let push = push.glow(to: drums.presence, speed: 3, in: moment) * move
        func steps(_ beat: Double) -> Double {
            let whole = beat.rounded(.down), part = beat - whole
            return moment.isCalm ? Self.still : (whole + mix(part, (1 - (1 + 5 * part) * exp(-5 * part)) / 0.9596, push * 0.85)) / Self.beats
        }
        let now = steps(moment.beat), newest = Int(now.rounded(.down)), age = now - Double(newest)

        // The piano turns the channels in the glass, a quarter for every chord.
        let struck = stabs.strikes.map(moment.number)
        if let strike, !moment.isCalm { strikes += struck.filter { $0 > strike }.count }
        strike = max(struck.first ?? .min, strike ?? .min)
        let turned = turn.move(to: Double(strikes), speed: 13, damping: 0.55, in: moment)

        // The rings, from the middle outward.
        let melody = moment.lines.first { !$0.isVoice }, count = Int(DreamRingCount), roll = time * 0.05
        let calm = moment.isCalm ? veil.follow(moment.chord, in: moment) : nil, share = smooth(0, 0.5, moment.chords?.presence ?? 0)
        drops = drops.filter { $0.key <= newest && $0.key > newest - count }
        let rings = (0..<count).map { index in
            let number = newest - index, born = Double(number) * Self.beats, life = age + Double(index)
            if drops[number] == nil {
                let chords = moment.chords.flatMap { $0.isHere(at: born) ? $0.at(born + 0.01).now : nil }
                drops[number] = Drop(chords, strikes: strikes)
            }
            let drop = calm.map { Drop($0.chord, strikes: strikes) } ?? drops[number]!
            let sung_ = melody.map { line in line.strength * Double(line.point(at: born).height * min(1, line.point(at: born).width * 1.5)) } ?? 0
            return DreamRing(
                one: drop.one, other: drop.other, cells: Float(drop.cells),
                angle: Float((0.52 * Double(number) + roll + sung_ * 0.085 * (1 - listen) * move).remainder(dividingBy: 2 * .pi)),
                turn: Float((turned - Double(drop.strikes) + Double(number & 1)) * .pi / 2),
                light: Float((0.35 * some + 0.45 * share) * live + 0.35 * sung + kick * 0.38 * exp(-life * 0.5) + 0.18 * (1 - some))
            )
        }
        fill(&uniforms.rings, with: rings)

        // The disc opens around somebody's words, and it wanders a little at all other times.
        let place = Self.place(in: moment.size, onWall: moment.onWall), free = 1 - listen, wander = 0.13 * free * (0.4 + 0.6 * some) * motion
        // On the way to the timeline it opens until it is out of sight, and whoever looks flies through.
        let open = 1.55 * open.move(to: moment.isTalking ? 1 : moment.isThinking ? 0.55 : 0, speed: 3.8, damping: 0.88, in: moment) + 3.4 * smooth(0, 0.95, moment.passage)
        var drift = SIMD2(wander * sin(time * 0.21) + moment.turn.x * 0.55 * free, wander * cos(time * 0.17 + 1) - moment.turn.y * 0.55 * free)
        drift *= min(1, 0.55 / max(length(drift), 0.001))
        let radius = place.radius * (1 + 0.012 * kick * motion) * (1 + 1.7 * pow(moment.passage, 2.2))
        (uniforms.middle, uniforms.radius) = (SIMD2<Float>(place.middle * moment.scale), SIMD2<Float>(moment.scale * radius))
        uniforms.square = SIMD2<Float>(pointwiseMax((moment.scale * max(3, moment.size.y / 178)).rounded(.toNearestOrAwayFromZero), [3, 3]))
        (uniforms.drift, uniforms.age, uniforms.open) = (SIMD2<Float>(drift), Float(age), Float(open))
        (uniforms.voice, uniforms.time) = (Float(0.020 * level * listen + 0.003 * listen), Float(time))
        (uniforms.lamp, uniforms.think) = (Float(.pi / 2 - moment.head * 2 * .pi), Float(think * 1.5))
        uniforms.rim = Float(mix(2.9, 2.6, listen) - 0.80 * kick * move)

        // Light in the channels, in the colour of the bass, and white from every clap.
        let color = wire.glow(to: low.hits.first.map { hue(of: $0.pitch) } ?? [0.045, 0.15, 1], speed: 14, in: moment)
        uniforms.wire = mix(color, [1, 1, 1], 0.14 + 0.5 * clap) * Float(0.18 + 1.15 * bass + 1.3 * clap)

        // The arpeggio lights cells, once round every bar. A press lights one too.
        var sparks = moment[.arpeggio].hits.filter { $0.age < 2.6 }.map { hit in
            let drop = Int((steps(moment.beat - hit.age / moment.secondsPerBeat) - 0.55).rounded(.down)), part = (hit.beat * 4).rounded().truncatingRemainder(dividingBy: 16) / 16
            return SIMD4<Float>(Float(newest - drop), Float((part * 2 * .pi + 0.52 * Double(drop)).remainder(dividingBy: 2 * .pi)), Float(live * hit.strength * blow(hit.age, fall: 1.55)), 0)
        }
        for index in presses.indices { presses[index].age += moment.seconds }
        presses = presses.filter { $0.age < 3 }
        if let press = moment.press {
            let seen = Self.drifted((press - place.middle) / place.radius * [1, -1], by: drift), depth = -log2(1 - min(length(seen), 0.97)) - open
            presses = (presses + [Press(drop: newest - max(0, Int((depth - age).rounded())), angle: atan2(seen.y, seen.x))]).suffix(3)
        }
        for press in presses {
            for step in 0..<4 {
                let light = 1.5 * pow(0.75, Double(step)) * blow(press.age - Double(step) * 0.13, fall: 1.8)
                sparks.append(SIMD4(Float(newest - press.drop + step), Float(press.angle), Float(light), 0))
            }
        }
        uniforms.sparkCount = fill(&uniforms.sparks, with: sparks.filter { $0.x >= 0 && $0.x < Float(count) && $0.z > 0.01 }.sorted { $0.z > $1.z })

        // Hats and the tambourine throw pixels off the rim.
        let ticks: [(hit: Hit, share: Double)] = drums.beats(.hat).map { ($0, 0.8) } + shaker.hits.map { ($0, 1) }
        uniforms.sprayCount = fill(&uniforms.sprays, with: ticks.filter { $0.hit.age < 0.9 }.sorted { $0.hit.age < $1.hit.age }.map { hit, share in
            SIMD4<Float>(Float(share * live * hit.strength * blow(hit.age, fall: 5) * move), Float(moment.number(of: hit) % 97), 0, 0)
        })

        // Melodies run outward between the cells, and voices between those.
        uniforms.arms = Float((0.52 * now + roll).remainder(dividingBy: 2 * .pi))
        if !moment.isCalm { for line in moment.lines { picture.lines.add(line, strength: 1 - listen, place: line.isVoice ? .pi / 3 : 0) } }
        uniforms.lineCount = Int32(picture.lines.all.count)

        // The lens shakes with a clap and with a new chord.
        let fresh = moment.chord.map { blow($0.age * moment.secondsPerBeat, fall: 3.2, rise: 0.09) * (moment.chords?.presence ?? 0) } ?? 0
        uniforms.pull = Float(0.008 + (0.030 * clap + 0.036 * fresh + 0.02 * level * listen) * mix(0.2, 1, move))
        uniforms.light = Float(calm?.light ?? 1)

        picture.uniforms = uniforms
        return picture
    }

    /// The same as in the shader: a point of the picture as a point of the disc.
    private static func drifted(_ point: SIMD2<Double>, by drift: SIMD2<Double>) -> SIMD2<Double> {
        let n = point - drift, d = SIMD2(1 - dot(drift, point), drift.y * point.x - drift.x * point.y)
        return SIMD2(dot(n, d), n.y * d.x - n.x * d.y) / length_squared(d)
    }
}
