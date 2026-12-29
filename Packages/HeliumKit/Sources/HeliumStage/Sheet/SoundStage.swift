import CoreGraphics
import Foundation
import HeliumSong
import HeliumStageTypes
import simd

/// A sound that somebody works on, for the stage to draw.
public struct SoundSketch: Equatable, Sendable {
    public var id: OwnSound.ID
    public var portrait: Portrait
    /// How big, how rough and how far away it is, from 0 to 1.
    public var size, roughness, distance: Double
    /// Where in the window, in points.
    public var frame: CGRect
    /// When somebody began to play it, in seconds since the Mac was started. Nil if nobody hears it.
    public var struck: TimeInterval?

    public init(id: OwnSound.ID, portrait: Portrait, size: Double = 0.5, roughness: Double = 0.5, distance: Double = 0.5, frame: CGRect, struck: TimeInterval? = nil) {
        (self.id, self.portrait, self.size, self.roughness, self.distance, self.frame, self.struck) = (id, portrait, size, roughness, distance, frame, struck)
    }

    /// Low sounds are red, and a hiss is violet, in the light of helium. That is linear light, in Display P3.
    public static func color(of brightness: Double) -> SIMD3<Float> {
        let last = lines.count - 1, index = min(lines.lastIndex { $0.at <= brightness } ?? 0, last - 1), (low, high) = (lines[index], lines[index + 1])
        let way = Float(min(max((brightness - low.at) / (high.at - low.at), 0), 1))
        return low.color + (high.color - low.color) * way
    }

    private static let lines: [(at: Double, color: SIMD3<Float>)] = zip([0.12, 0.28, 0.42, 0.56, 0.70, 0.86], [Lane.drums, .bass, .chords, .piano, .arpeggiator, .lead]).map { ($0, $1.look.color) }
}

/// Draws one sound as a bundle of light, in the place of the ring. It is as high as the sound is loud, moment by moment, and has the colour of
/// how bright that is. A big sound has more strands. They are made of the same light as the notes on the glass, and glow where the sound is
/// right now.
struct SoundStage {
    /// How much there is to see of it.
    private(set) var share = Spring(0)
    private(set) var picture = SheetPicture()

    var isSeen: Bool { share.value > 0.002 }
    var coversAll: Bool { share.value > 0.998 }

    private var last: SoundSketch?
    /// What is to be seen, on its way from one sound to another.
    private var form = Form(), from = Form(), blend = 1.0
    private var live = Spring(0)
    /// When it was struck, on the clock of the stage.
    private var strike: Double?
    private var phase = 0.0

    private static let moments = Portrait.moments
    /// The strands have as many colours as this.
    /// So many that nobody sees where one ends.
    private static let shades = 144

    private struct Form {
        var shape = [Float](repeating: 0, count: Portrait.moments), brightness = [Float](repeating: 0.4, count: Portrait.moments)
        var size = 0.5, roughness = 0.5, distance = 0.5, seconds = 1.0

        init() {}

        init(_ sketch: SoundSketch) {
            // What is quiet can still be seen, and a hum along the way doesn't make the picture tremble.
            shape = Self.calm(sketch.portrait.shape.map { pow(max($0, 0), 0.62) })
            // One that goes on for as long as somebody holds it dies away once they let go.
            for step in 0..<18 {
                let way = Float(step) / 17
                shape[shape.count - 1 - step] *= 0.08 + 0.92 * way * way * (3 - 2 * way)
            }
            // A sound that shimmers has one colour that slowly changes, and not stripes.
            brightness = Self.calm(Self.calm(sketch.portrait.brightness, over: 9), over: 9)
            (size, roughness, distance, seconds) = (sketch.size, sketch.roughness, sketch.distance, max(sketch.portrait.seconds, 0.05))
        }

        private static func calm(_ values: [Float], over reach: Int = 2) -> [Float] {
            values.indices.map { index in
                let reach = min(reach, index + 1, values.count - index), near = values[max(index - reach, 0)...min(index + reach, values.count - 1)]
                return near.reduce(0, +) / Float(near.count)
            }
        }

        func moved(toward other: Form, by way: Double) -> Form {
            guard way < 1 else { return other }
            var form = other
            func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * way }
            form.shape = zip(shape, other.shape).map { $0 + ($1 - $0) * Float(way) }
            form.brightness = zip(brightness, other.brightness).map { $0 + ($1 - $0) * Float(way) }
            (form.size, form.roughness, form.distance) = (mix(size, other.size), mix(roughness, other.roughness), mix(distance, other.distance))
            return form
        }
    }

    /// `now` is the time on the clock that says when it was struck.
    mutating func update(_ sketch: SoundSketch?, isCalm: Bool, now: Double, time: Double, seconds: Double, size: SIMD2<Double>, scale: Double) {
        if isCalm { share = Spring(sketch == nil ? 0 : 1) } else { share.move(to: sketch == nil ? 0 : 1, speed: 9, over: seconds) }
        guard let sketch = sketch ?? last, isSeen else { return last = nil }
        if last == nil {
            (form, from, blend, strike, live) = (Form(sketch), Form(sketch), 1, nil, Spring(0))
        } else if last?.portrait != sketch.portrait || last?.size != sketch.size || last?.roughness != sketch.roughness || last?.distance != sketch.distance {
            (from, form, blend) = (seen, Form(sketch), isCalm ? 1 : 0)
        }
        last = sketch
        blend = min(blend + seconds * 4.5, 1)
        if let struck = sketch.struck { strike = struck }

        let form = seen, passed = strike.map { max(now - $0, 0) } ?? .infinity, isLive = sketch.struck != nil && passed < form.seconds
        live.move(to: isLive ? 1 : 0, speed: isLive ? 20 : 5, over: seconds)
        if !isCalm { phase += seconds * (0.7 + 2.2 * live.value) }

        let frame = sketch.frame, width = max(frame.width, 1), pace = width / form.seconds
        picture = SheetPicture()
        picture.uniforms = SheetUniforms(
            size: SIMD2<Float>(size), left: Float((frame.minX - 40) * scale), right: Float((frame.maxX + 40) * scale), start: Float(-40 / pace), beat: Float(pace * scale), scale: Float(scale),
            needle: Float(min(passed, 1e4)), since: Float(min(passed, 1e4)), round: 0, length: 0, seconds: 1, live: Float(max(live.value, 0)), rest: 0.62, time: Float(time.truncatingRemainder(dividingBy: 1000))
        )
        picture.lanes = lanes(of: form, middle: frame.midY * scale, height: frame.height * scale, points: size.y / scale)
    }

    private var seen: Form { from.moved(toward: form, by: blend * blend * (3 - 2 * blend)) }

    // MARK: - Strands

    /// One lane for each shade, because a lane has a single colour.
    private func lanes(of form: Form, middle: Double, height: Double, points: Double) -> [SheetPicture.Lane] {
        var bundles = [[SheetNote]](repeating: [], count: Self.shades)
        let last = Self.moments - 1, step = Float(form.seconds) / Float(last), far = Float(1 - 0.4 * form.distance), count = 4 + Int((form.size * 12).rounded()), jag = Float(form.roughness * form.roughness * 0.5)
        func shade(_ moment: Int) -> Int { min(max(Int(form.brightness[moment] * Float(Self.shades)), 0), Self.shades - 1) }

        // The body of it, which is hardly there.
        for (part, light) in [(Float(1.36), Float(0.010)), (0.8, 0.018)] {
            for moment in 0..<last {
                bundles[shade(moment)].append(SheetNote(
                    from: Float(moment) * step, to: Float(moment + 1) * step, height: 0, end: 0, row: 0, last: 0, radius: form.shape[moment] * part, tail: form.shape[moment + 1] * part,
                    cool: 0.8, hot: 0, flash: 0, light: light * far, strike: 0, limit: 1e6, gap: 16, kind: Int32(SheetNoteBand)
                ))
            }
        }
        var dice = Dice()
        for strand in 0..<count {
            let start = dice.roll() * 2 * .pi, turns = 5 + dice.roll() * 16, pace = 0.5 + dice.roll() * 1.1, reach = Float(0.35 + 0.65 * dice.roll()), seed = strand * 911
            let radius = Float((1.0 + Double(strand % 3) * 0.45) / (0.625 * points))
            var before: Float?
            for moment in 0...last {
                let wave = Float(sin(start + Double(moment) / Double(last) * turns + phase * pace)), buzz = jag > 0.001 ? jag * Dice.shake(moment, seed) : 0
                let here = form.shape[moment] * 0.44 * reach * min(max(wave + buzz, -1), 1)
                if let before {
                    let light = far * (0.35 + 0.65 * form.shape[moment])
                    bundles[shade(moment)].append(SheetNote(
                        from: Float(moment - 1) * step, to: Float(moment) * step, height: before, end: here, row: 0, last: 0, radius: radius, tail: radius,
                        cool: 2.6, hot: 1.5, flash: 0, light: light, strike: Float(moment) * step, limit: 1e6, gap: 16, kind: Int32(SheetNoteLine)
                    ))
                }
                before = here
            }
        }
        return bundles.enumerated().compactMap { shade, notes in
            guard !notes.isEmpty else { return nil }
            var lane = SheetPicture.Lane()
            lane.values = SheetLane(
                color: SoundSketch.color(of: (Double(shade) + 0.5) / Double(Self.shades)), middle: Float(middle), height: Float(height), light: 1, squeeze: 1, open: 0, center: 0, row: 0, cool: 0, hot: 0,
                turning: 0, glow: 0, count: 0
            )
            lane.live = notes
            return lane
        }
    }

    /// The same strands each time.
    private struct Dice {
        private var state: UInt64 = 99

        mutating func roll() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double((state >> 33) & 0xFFFFFF) / Double(0xFFFFFF)
        }

        /// How a rough strand shakes along the way: in bends, because a point at every moment looks like a saw.
        static func shake(_ moment: Int, _ seed: Int) -> Float {
            let bend = 4, place = moment / bend, way = Float(moment % bend) / Float(bend), soft = way * way * (3 - 2 * way)
            let (from, to) = (noise(place * 37 + seed), noise((place + 1) * 37 + seed))
            return 1.3 * (from + (to - from) * soft)
        }

        /// From -1 to 1, the same for the same place.
        static func noise(_ place: Int) -> Float {
            var dice = Dice()
            dice.state = UInt64(truncatingIfNeeded: place) &* 0x9E37_79B9_7F4A_7C15
            _ = dice.roll()
            return Float(dice.roll() * 2 - 1)
        }
    }
}
