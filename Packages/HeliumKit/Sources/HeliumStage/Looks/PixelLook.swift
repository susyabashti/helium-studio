import Foundation
import HeliumSong
import HeliumStageTypes
import simd

struct PixelPicture {
    var uniforms = PixelUniforms()
    var lines = LookLines()
    /// How many pixels there are, across and up.
    var count = SIMD2(1, 1)
}

/// Pixel: the song as a sky in pixel art, where one loop of the music is one day.
///
/// A minor chord is night, a major seventh is dawn, and a plain major chord is the last golden hour. On every new chord the moon or
/// the sun changes its shape, and the new light runs outward from it, pixel by pixel.
struct PixelLook {
    static let finish = Finish(exposure: 1.05, bloom: 0.085, spread: 0.86, bleach: 0.25)

    private var time = 2.0
    private var listen = Ease(), think = Ease(), level = Ease(), chord = Ease(), bass = Ease()
    private var height = Ease(), radius = Ease(), shadow = Ease(), flight = Ease()
    private var days = Turn<Day>()
    /// Seconds since each press. A ring of larger pixels runs outward from the disc.
    private var presses: [Double] = []
    /// How loud somebody was, the last moment first, and seconds until the next one.
    private var bars = [Double](repeating: 0, count: Int(PixelBarCount)), wait = 0.0
    /// Seconds since the sun came up, and how often the birds have beaten their wings.
    private var daylight = 0.0, isDay = false, flaps = 0, stroke = 0

    // MARK: - Times of day

    private struct Day {
        /// Seven colours from black to almost white, as light.
        var shades: [SIMD3<Float>]
        /// Where the moon or the sun stands, how far it moves while the chord lasts, how large it is, and how far away its shadow.
        var height, drift, radius, shadow: Double
        /// The light around it, along the horizon, of the stars, and on the clouds.
        var disc, horizon, stars, clouds: Double
        var sun: Double

        static let night = Day([0x000000, 0x0b1030, 0x172a66, 0x2c4fb4, 0x5f8be4, 0xadc6f7, 0xf6f9ff], height: 0.365, drift: 0.022, radius: 0.118, shadow: 1, disc: 0.50, horizon: 0.20, stars: 1, clouds: 0.42, sun: 0)
        static let dawn = Day([0x000000, 0x1d0b33, 0x541a63, 0xb03374, 0xf5656f, 0xffb48c, 0xfff4e2], height: 0.050, drift: 0.075, radius: 0.190, shadow: 3.6, disc: 0.66, horizon: 0.74, stars: 0.22, clouds: 0.95, sun: 1)
        static let gold = Day([0x000000, 0x21101c, 0x64222c, 0xc24c2c, 0xf79d3a, 0xffdb8a, 0xfffbe9], height: 0.215, drift: -0.075, radius: 0.185, shadow: 3.6, disc: 0.74, horizon: 0.56, stars: 0.08, clouds: 1, sun: 1)

        init(_ shades: [Int], height: Double, drift: Double, radius: Double, shadow: Double, disc: Double, horizon: Double, stars: Double, clouds: Double, sun: Double) {
            self.shades = shades.map(Self.light)
            (self.height, self.drift, self.radius, self.shadow) = (height, drift, radius, shadow)
            (self.disc, self.horizon, self.stars, self.clouds, self.sun) = (disc, horizon, stars, clouds, sun)
        }

        init(_ chord: ChordShape) { self = chord.third == 3 ? .night : chord.seventh == 11 ? .dawn : .gold }

        /// Every day grows out of the night, along with the first chords.
        func grown(_ way: Double) -> Day {
            let night = Day.night, parts: [WritableKeyPath<Day, Double>] = [\.height, \.drift, \.radius, \.shadow, \.disc, \.horizon, \.stars, \.clouds, \.sun]
            var day = self
            for part in parts { day[keyPath: part] = mix(night[keyPath: part], self[keyPath: part], way) }
            day.shades = zip(night.shades, shades).map { mix($0, $1, way) }
            return day
        }

        /// The light that turns into this very colour on the display.
        private static func light(of color: Int) -> SIMD3<Float> {
            func part(_ shift: Int) -> Float {
                let value = Double(color >> shift & 255) / 255
                return Float(-log(1 - min(value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4), 0.965)))
            }
            return [part(16), part(8), part(0)]
        }
    }

    /// The room for words. The moon sets while somebody talks.
    static func words(in size: SIMD2<Double>, onWall: Bool) -> (middle: SIMD2<Double>, radius: Double) {
        ([size.x / 2, size.y * (size.x < size.y ? 0.40 : 0.42)], min(size.x * 0.44, size.y * 0.42))
    }

    // MARK: - One picture

    mutating func picture(of moment: LookMoment) -> PixelPicture {
        let motion = moment.isCalm ? 0 : moment.motion, move = min(motion, 1), live = moment.live
        time += moment.seconds * motion
        let listen = listen.move(to: moment.isTalking ? 1 : 0, speed: 4.6, in: moment), think = think.glow(to: moment.isThinking ? 1 : 0, speed: 5, in: moment)
        let level = level.glow(to: min(moment.level, 1.2), speed: 26, in: moment), some = moment.isAnything
        let drums = moment[.drums], shaker = moment[.shaker], sung = self.chord.glow(to: moment[.chords].level(full: 2.2), speed: 8, in: moment)
        let bass = bass.glow(to: moment[.bass].level(), speed: 12, in: moment), force = live * (1 - 0.6 * listen)

        var picture = PixelPicture(), uniforms = PixelUniforms()

        // The grid. Pixels are whole pixels of the display, so every edge is sharp.
        let size = moment.size, display = size * moment.scale, wide = size.x / size.y
        let cell = pointwiseMax((moment.scale * max(3, size.y / 178)).rounded(.toNearestOrAwayFromZero), [2, 2]), pixel = cell / moment.scale / size.y
        let middle = SIMD2((display.x / 2 / cell.x).rounded(.up), ((wide < 1 ? 0.33 : 0.295) / pixel.y).rounded()), corner = (display.x / 2 - middle.x * cell.x).rounded(.down)
        picture.count = [Int(((display.x - corner) / cell.x).rounded(.up)), Int((display.y / cell.y).rounded(.up))]
        (uniforms.pixel, uniforms.middle, uniforms.cell) = (SIMD2<Float>(pixel), SIMD2<Float>(middle), SIMD2<Float>(cell))
        (uniforms.corner, uniforms.height) = (Float(corner), Float(display.y))
        func place(_ x: Double, _ y: Double) -> SIMD2<Float> { SIMD2<Float>((SIMD2(x, y) / pixel).rounded(.down)) }

        // What time it is. The disc springs from one shape to the next, and the new light runs out from there. With less motion, one
        // time of day dissolves into the other.
        let chord = moment.chord, on = moment.chords?.presence ?? 0, grown = smooth(0, 0.5, on), day = days.follow(chord, in: moment, for: 1, rest: .night, Day.init)
        let now = day.now.grown(grown), before = day.before.grown(grown), gone = chord.map { $0.age / $0.now.length } ?? 0.5
        let sway = moment.turn.x + 0.056 * sin(time * 0.21), fit = mix(0.72, 1, min(1, wide / 0.95)), kicked = drums.beats(.kick)
        let kick = kicked.reduce(0) { $0 + $1.strength * blow($1.age, fall: 8) } * force
        let height = height.move(to: now.height + now.drift * gone * on * move, speed: 9, damping: 0.56, in: moment)
        let radius = radius.move(to: now.radius, speed: 9, damping: 0.56, in: moment) * fit, shadow = shadow.move(to: now.shadow, speed: 9, damping: 0.56, in: moment)
        func disc(_ height: Double, _ radius: Double, _ shadow: Double) -> SIMD4<Float> {
            [Float(-sway * 0.10), Float(height - 0.52 * listen * (1 - think)), Float(radius * (1 + 0.045 * kick * motion)), Float(shadow)]
        }
        func air(_ day: Day) -> PixelAir {
            PixelAir(
                disc: Float(day.disc * (0.62 + 0.22 * some * live + 0.26 * sung + 0.22 * kick * move) * (1 - 0.55 * listen)),
                horizon: Float(day.horizon * (0.55 + 0.20 * some + 0.30 * sung + 0.14 * bass) * (1 - 0.55 * listen)),
                stars: Float(day.stars * (1 - 0.325 * listen)), clouds: Float(day.clouds * (0.62 + 0.5 * sung) * (1 - listen)), sun: Float(day.sun)
            )
        }
        let shown = disc(height, radius, shadow)
        uniforms.disc = (moment.isCalm ? disc(before.height, before.radius * fit, before.shadow) : shown, shown)
        uniforms.air = (air(before), air(now))
        fill(&uniforms.shades, with: before.shades + now.shades)
        (uniforms.front, uniforms.runs, uniforms.scatter) = moment.isCalm ? (Float(smooth(0, 0.8, day.age) - 0.5), 0, 1) : (Float(day.age * 1.85 - 0.10), 1, 0.16)
        (uniforms.time, uniforms.shift, uniforms.cover, uniforms.bass) = (Float(time), Float(sway * 0.35), Float(1 + 0.25 * sung), Float(bass))

        // Drums. Pixels grow where a kick passes, and a clap is lightning in the clouds.
        presses = presses.map { $0 + moment.seconds }.filter { $0 < 2.6 }
        if moment.press != nil { presses = (presses + [0]).suffix(3) }
        var kicks = presses.map { SIMD4<Float>(Float(radius + $0 * 0.62), Float(1.2 * blow($0, fall: 2.1)), 0, 0) }
        kicks += kicked.filter { $0.age < 2.6 }.map { [Float(radius + $0.age * 0.62), Float($0.strength * force * blow($0.age, fall: 2.1) * mix(0.3, 1, move)), 0, 0] }
        uniforms.kickCount = fill(&uniforms.kicks, with: kicks.sorted { $0.y > $1.y })
        uniforms.clapCount = fill(&uniforms.claps, with: drums.beats(.clap).filter { $0.age < 1.2 }.map { hit in
            let side = Int(hit.beat.rounded()) % 4 == 1 ? -wide : wide, bright = 0.95 * hit.strength * force * blow(hit.age, fall: 6)
            return SIMD4<Float>(Float(side * (0.30 + 0.10 * dice(hit.beat, 1))), Float(0.075 + 0.05 * dice(hit.beat, 2)), Float(bright), 0)
        })

        // The arpeggio walks across the sky once a bar, and pitch lifts its stars. Each one is tied to the one before it.
        let arc = min(wide * 0.43, 0.70)
        var stars: [SIMD4<Float>] = [], links: [SIMD4<Float>] = [], traces: [Float] = []
        func light(_ place: SIMD2<Float>, _ light: Double) { stars.append([place.x, place.y, Float(light), 0]) }
        func star(_ hit: Hit) -> SIMD2<Float> {
            let along = (hit.beat.wrapped(to: 4) + 0.5) / 2 - 1
            return place(along * arc, 0.425 + 0.115 * (1 - along * along) * (wide < 1 ? 0.6 : 1) + hit.row * 0.042)
        }
        for track in moment.tracks where track.role == .arpeggio {
            let hits = track.hits.filter { $0.age < 2.1 }
            for (index, hit) in hits.enumerated() {
                let from = star(hit)
                light(from, live * hit.strength * blow(hit.age, fall: 2.5))
                guard index + 1 < hits.count, hits[index + 1].beat.wrapped(to: 4) < hit.beat.wrapped(to: 4) else { continue }
                links.append(SIMD4(lowHalf: from, highHalf: star(hits[index + 1])))
                traces.append(Float(live * track.presence * blow(hit.age, fall: 1.1) * smooth(2.1, 1.7, hit.age)))
            }
        }
        // Hats and the tambourine set off a few stars at a time, never the same ones twice in a row.
        for hit in drums.beats(.hat) + shaker.hits where hit.age < 0.9 {
            let bright = (hit.drum == nil ? 1 : 0.8) * live * hit.strength * blow(hit.age, fall: 5) * (1 - 0.8 * listen), number = Double(moment.number(of: hit))
            for one in [0.0, 1, 2, 3] {
                light(place((dice(number, one) * 2 - 1) * wide * 0.49, 0.16 + 0.50 * dice(number, one + 4)), bright * (0.5 + 0.5 * dice(number, one + 9)))
            }
        }
        uniforms.starCount = fill(&uniforms.stars, with: stars.filter { $0.z > 0.02 })
        uniforms.linkCount = fill(&uniforms.links, with: links)
        fill(&uniforms.traces, with: traces)

        // Every bass note sends one wave in from the horizon, and the piano lights the trail of the moon on the water.
        uniforms.swellCount = fill(&uniforms.swells, with: moment[.bass].hits.filter { $0.age < 3.6 }.map { hit in
            let way = 1 - exp(-hit.age * 1.1), strength = 0.62 * live * hit.strength * blow(hit.age, fall: 1.25) * mix(0.4, 1, move)
            return SIMD4<Float>(Float(0.004 + 0.30 * way * way), Float(strength), 0, 0)
        })
        var keys = [Double](repeating: 0, count: Int(PixelKeyCount))
        for hit in moment[.stabs].hits { keys[min(max(Int((hit.row + 1.5).rounded()), 0), keys.count - 1)] += live * hit.strength * blow(hit.age, fall: 4.2) }
        fill(&uniforms.keys, with: keys.map { Float(min($0, 1.2)) })

        // Melodies are written across the sky, and voices are northern lights above them.
        (uniforms.head, uniforms.loop) = (Float(min(0.30, wide * 0.30)), 1.36)
        for line in moment.lines { picture.lines.add(line, at: moment, strength: 1 - listen, place: line.isVoice ? 0.47 : 0.30) }
        uniforms.lineCount = Int32(picture.lines.all.count)

        // A flock flies past while the sun is up. The birds beat their wings with the tambourine, or once a beat.
        daylight = now.sun > 0.5 && !isDay ? 0 : daylight + moment.seconds
        isDay = now.sun > 0.5
        let last = shaker.hits.first.map(moment.number) ?? Int(moment.beat)
        if last != stroke { (stroke, flaps) = (last, flaps + 1) }
        uniforms.birds = [Float(move == 0 ? -9 : daylight.wrapped(to: 9) * 0.45 - wide / 2 - 0.02), Float(flight.move(to: now.height + 0.055, speed: 2.4, in: moment))]
        uniforms.flap = Float(flaps % 2)

        // Somebody's voice stands on the horizon as columns of light.
        wait -= moment.seconds
        while wait < 0 {
            wait += 0.034
            bars = [level] + bars.dropLast()
        }
        if moment.isCalm { bars = bars.map { _ in level * 0.6 } }
        fill(&uniforms.bars, with: bars.enumerated().map { index, level in
            let far = Double(index) / Double(PixelBarCount)
            return Float(0.004 + 0.20 * level * (0.45 + 0.55 * dice(Double(index), 3)) * (1 - 0.6 * far))
        })
        (uniforms.listen, uniforms.think, uniforms.spot) = (Float(listen), Float(think), Float((moment.head * 1.3 - 0.65) * wide))

        picture.uniforms = uniforms
        return picture
    }
}
