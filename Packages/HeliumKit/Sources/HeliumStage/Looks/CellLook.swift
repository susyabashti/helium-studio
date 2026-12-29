import Foundation
import HeliumSong
import HeliumStageTypes
import simd

struct CellPicture {
    var uniforms = CellUniforms()
    var lines = LookLines()
}

/// Cell: the song as a body of glass that divides.
///
/// Every chord arrives as one drop and splits into its notes, a cell for each. Channels run in from the edges, the piano turns the cells
/// and so joins the channels in new ways, and just before the next chord everything heals and flows back together. Where the cells
/// settle says which chord it is, and a note that stays keeps its cell and its colour.
struct CellLook {
    static let finish = Finish(exposure: 1.15, bloom: 0.055, spread: 0.80, bleach: 0.3)

    private var time = 0.0
    private var listen = Ease(), think = Ease(), level = Ease(), open = Ease(), chord = Ease(), bass = Ease(), share = Ease(), wire = Eases()
    /// Of each note: where its lamp is and how far that has settled there, its colour, and how much of the glass takes that colour.
    private var lamps = [Eases](repeating: Eases(), count: 4), tints = [Eases](repeating: Eases(), count: 4), shares = [Ease](repeating: Ease(), count: 4)
    /// How each line sounds at its head.
    private var heads: [Eases] = []
    private var cast: Cast?, veil = Veil()
    private var presses: [Press] = []

    /// A press turns the cell that it hits, for as long as that cell is there, and sends an outline outward.
    private struct Press { var cell: Int?, age = 0.0 }

    // MARK: - Shapes

    /// Where the cells of a chord settle, in cell radii. First the drop divides into halves, and then the halves divide.
    private struct Form {
        /// Two from the first half, and two from the other. A chord with fewer notes leaves some of them out.
        var cells: [SIMD2<Double>?]
        var halves: [SIMD2<Double>]
        var size: Double
        /// The places in between that touch more than one cell.
        var gaps: [SIMD2<Double>] = []

        /// A half that will divide again is this much larger than a cell.
        static let half = 1.32
        /// Without chords there is only one cell, and all the places around it.
        static let drop = Form([[0, 0], nil, nil, nil], from: [[0, 0], [0, 0]], size: 1.45, touching: 1)

        private init(_ cells: [SIMD2<Double>?], from halves: [SIMD2<Double>], size: Double, touching: Int = 2) {
            (self.cells, self.halves, self.size) = (cells, halves, size)
            var corners: [(place: SIMD2<Double>, count: Int)] = []
            for cell in cells.compactMap({ $0 }) {
                for side in [[-1, -1], [1, -1], [1, 1], [-1, 1]] as [SIMD2<Double>] {
                    if let known = corners.firstIndex(where: { $0.place == cell + side }) { corners[known].count += 1 } else { corners.append((cell + side, 1)) }
                }
            }
            gaps = corners.filter { $0.count >= touching }.map(\.place)
        }

        init(_ chord: ChordShape) {
            let half = Self.half, slant = half * 0.707
            self = switch (min(chord.tones.count, 4), chord.third, chord.seventh) {
            case (...1, _, _): .drop
            case (2, _, _): Form([[-1, 0], nil, [1, 0], nil], from: [[-1, 0], [1, 0]], size: 1.40)
            case (3, 3, _): Form([[-1, 1], [-1, -1], [1, -1], nil], from: [[-half, 0], [1, 0]], size: 1.14)
            case (3, _, _): Form([[-2, 0], [0, 0], [2, 0], nil], from: [[-0.99, 0], [1.33, 0]], size: 1.14)
            case (_, 3, 11): Form([[-2, 1], [0, 1], [0, -1], [2, -1]], from: [[-slant, slant], [slant, -slant]], size: 1)
            case (_, 3, _): Form([[-1, 1], [-1, -1], [1, 1], [1, -1]], from: [[-half, 0], [half, 0]], size: 1)
            case (_, 4, 11): Form([[-2, -1], [0, -1], [0, 1], [2, 1]], from: [[-slant, -slant], [slant, slant]], size: 1)
            default: Form([[-2, 1], [-2, -1], [0, -1], [2, -1]], from: [[-half, 0], [half, 0]], size: 1)
            }
        }

        /// The numbers of the cells that are there.
        var there: [Int] { cells.indices.filter { cells[$0] != nil } }

        /// Whether another cell comes from the same half.
        func isShared(_ cell: Int) -> Bool { cells[cell ^ 1] != nil }

        /// Where a cell is when the drop has divided this far, and its halves. One that isn't there stands with the one before it.
        func place(of cell: Int, _ first: Double = 1, _ second: Double = 1, isTall: Bool) -> SIMD2<Double> {
            let home = cells[...cell].compactMap { $0 }.last ?? .zero, way = halves[cell / 2] * first
            return upright(way + (home - way) * second, isTall) * mix(1, size, min(max(first, 0), 1))
        }

        /// A long form stands on its end where there is more room that way.
        func upright(_ place: SIMD2<Double>, _ isTall: Bool) -> SIMD2<Double> { isTall && abs(cells[0]?.x ?? 0) > 1.5 ? [place.y, -place.x] : place }
    }

    /// What the cells are while a chord lasts.
    private struct Cast {
        /// This chord and the one after it, and the shapes they have.
        var chord, following: ChordShape
        var form, next: Form
        /// Which note is in which cell, from 0 for C, and which will be.
        var notes, coming: [Int?]
        /// When a cell turns, and how much of the chord is over, in beats.
        var turns: [Double], beats = 0.0
        /// Seconds since it came, and beats until it has to be one drop again.
        var age = 0.0, left = 0.0
        /// How many seconds after the start of the chord it came.
        var late = 0.0
        /// How far it was allowed to divide in the last picture.
        var share = 0.0

        init(_ chord: ChordMoment, after last: [Int?], turns: [Double]) {
            (self.chord, following, form, next, self.turns) = (chord.now, chord.next, Form(chord.now), Form(chord.next), turns)
            notes = Self.notes(of: chord.now, in: form, after: last)
            coming = Self.notes(of: chord.next, in: next, after: notes)
        }

        /// Says which chord comes next, because that can change.
        mutating func expect(_ chord: ChordShape) {
            if chord.isStill(following) { return }
            (following, next) = (chord, Form(chord))
            coming = Self.notes(of: chord, in: next, after: notes)
        }

        /// Gives each note a cell. One that was in the chord before stays where it is.
        private static func notes(of chord: ChordShape, in form: Form, after last: [Int?]) -> [Int?] {
            let there = form.there
            guard there.count > 1 else { return [nil, nil, nil, nil] }
            var tones: [Int] = []
            for pitch in chord.pitches where !tones.contains(pitch % 12) && tones.count < there.count { tones.append(pitch % 12) }
            var notes = last.indices.map { cell in there.contains(cell) && tones.contains { $0 == last[cell] } ? last[cell] : nil }
            for tone in tones where !notes.contains(tone) {
                if let free = there.first(where: { notes[$0] == nil }) { notes[free] = tone }
            }
            return notes
        }

        /// The colour of a cell. Before there are any chords, D and A and E are in the drop.
        static func color(of cell: Int, _ notes: [Int?]) -> SIMD3<Float> { hue(of: notes[...cell].compactMap { $0 }.last ?? [2, 9, 4, 9][cell]) }
    }

    /// What turns the cells while a chord lasts, in beats from its start: the piano if there is one, or else the claps, or else every
    /// other beat.
    private static func turns(in chord: ChordMoment, of moment: LookMoment) -> [Double] {
        func notes(_ role: Role) -> [Note] { moment.tracks.filter { $0.role == role && $0.presence > 0.3 }.flatMap(\.notes) }
        let struck = [notes(.stabs), notes(.drums).filter { $0.drum?.beat == .clap }].first { !$0.isEmpty }
        let beats = struck?.map { ($0.beat - chord.now.beat).wrapped(to: Song.beats) } ?? Array(stride(from: 2, to: Song.beats, by: 2))
        var turns: [Double] = []
        for beat in beats.sorted() where beat > max(1.2, (turns.last ?? 0) + 0.45) && beat < chord.now.length - 0.6 { turns.append(beat) }
        return turns
    }

    /// Without chords it is one drop that lasts as long as the loop.
    private static let alone = ChordShape([62], at: 0)

    /// The chord in the glass, how far it may divide, and how much light there is.
    private mutating func follow(_ moment: LookMoment) -> (cast: Cast, share: Double, light: Double) {
        let calm = moment.isCalm ? veil.follow(moment.chord, in: moment) : nil, presence = moment.chords?.presence ?? 0
        let place = moment.beat.wrapped(to: Song.beats), others = [Role.drums, .bass, .stabs, .shaker, .arpeggio].map { moment[$0].presence }.max() ?? 0
        var chord = ChordMoment(now: Self.alone, next: Self.alone, age: place, left: Song.beats - place), share = smooth(0, 0.6, others)
        if let calm {
            // With less motion asked for, it is always in the middle of its life.
            if let shown = calm.chord { (chord.now, chord.next, share) = (shown, shown, 1) }
            (chord.age, chord.left) = (60, 60)
        } else if let there = moment.chord, presence > 0.05 {
            (chord, share) = (there, smooth(0, 0.6, presence))
        }
        share = self.share.move(to: share, speed: 9, in: moment)

        let haste = chord.haste(for: 0.9, in: moment), age = chord.age * moment.secondsPerBeat * haste, passed = moment.seconds / moment.secondsPerBeat
        if var old = cast, !old.chord.isStill(chord.now) || chord.age < old.beats - 0.1 {
            // If the old one isn't over yet, it flows together quickly, and only then the new one can come.
            old.left = min(old.left, 1.34) - passed * 1.6
            old.expect(chord.now)
            if calm != nil || old.left < 0.1 || old.share < 0.03 {
                cast = Cast(chord, after: old.notes, turns: calm == nil ? Self.turns(in: chord, of: moment) : [])
                cast!.late = calm == nil && old.share >= 0.03 && age > 0.2 ? age : 0
            } else {
                (old.age, old.beats, old.share) = (old.age + moment.seconds, old.beats + passed * moment.live, share)
                cast = old
                return (old, share, 1)
            }
        }
        var now = cast ?? Cast(chord, after: [nil, nil, nil, nil], turns: calm == nil ? Self.turns(in: chord, of: moment) : [])
        now.expect(chord.next)
        (now.age, now.left, now.beats, now.share) = (age - now.late, chord.left * haste, chord.age, share)
        cast = now
        return (now, share, calm?.light ?? 1)
    }

    /// Where the glass is, how long one unit is there, and how wide it opens around words, in points.
    private static func place(in size: SIMD2<Double>, onWall: Double) -> (middle: SIMD2<Double>, unit: Double, words: Double, isTall: Bool) {
        let isTall = size.x < size.y * 0.9, unit = isTall ? min(size.x * 0.205, size.y * 0.106) : min(size.y * 0.165, size.x * 0.132)
        return ([size.x / 2, size.y * mix(size.x < size.y ? 0.45 : 0.47, 0.5, onWall)], unit * mix(1, 1.05, onWall), min(size.y * 0.36, size.x * 0.43), isTall)
    }

    /// The room for words. The drop opens around them.
    static func words(in size: SIMD2<Double>, onWall: Bool) -> (middle: SIMD2<Double>, radius: Double) {
        let place = place(in: size, onWall: onWall ? 1 : 0)
        return (place.middle, (place.words - place.unit * 0.115) * 0.92)
    }

    // MARK: - Necks

    /// How wide the neck between two bodies is, in their radii, from 0 when they are one to 1 when they have parted. It gets thin
    /// slowly, and never within a picture or two.
    private static func neck(_ way: Double) -> Double {
        let way = min(max(way, 0), 1)
        return pow(max(cos(.pi / 2 * way), 0), 1.25) * (1 + 0.45 * pow(sin(.pi * way), 2))
    }

    /// How softly two bodies have to flow together for such a neck. `one` and `other` say how far a place is from their edges.
    ///
    /// `parting` goes past 1 while the tips draw back that a neck leaves, and `meeting` is how much of the way is left until they are one.
    private static func reach(
        from middle: SIMD2<Double>, to other: SIMD2<Double>, along way: SIMD2<Double>, radii: (Double, Double), parting: Double, meeting: Double,
        _ edges: (SIMD2<Double>) -> (Double, Double)
    ) -> Double {
        let far = length(middle - other), radius = min(radii.0, radii.1), apart = min(far / (radii.0 + radii.1), 1)
        let least = (1 - apart * apart).squareRoot() * (1 + 0.12 * min(1, 2 * apart)), width = max(neck(min(parting, meeting)), least) * radius
        let waist = middle + way * (far + radii.0 - radii.1) / 2, across = SIMD2(-way.y, way.x) * width
        let there = edges(waist + across), here = edges(waist - across)
        return max(there.0 + there.1 + here.0 + here.1, 0) * max(1 - smooth(1, 1.35, parting), smooth(1, 0.9, meeting))
    }

    /// The necks of the first two cells, of the other two, and between the halves. `split` says how far the halves have divided, and
    /// `gathering` how softly everything flows together while the drop opens or closes around words.
    private func necks(of cells: [GlassCell], in form: Form, first: (Double, Double), second: (Double, Double), split: Double, gathering: Double, isTall: Bool) -> SIMD3<Double> {
        func edge(_ cell: Int, _ place: SIMD2<Double>) -> Double { length(place - SIMD2<Double>(cells[cell].middle)) - Double(cells[cell].radius) }
        func way(_ from: SIMD2<Double>, _ to: SIMD2<Double>) -> SIMD2<Double> { normalize(form.upright(to - from, isTall)) }
        var pairs = SIMD2(0.0, 0.0)
        for half in 0..<2 {
            guard let one = form.cells[half * 2], let other = form.cells[half * 2 + 1] else { continue }
            let radius = Double(cells[half * 2].radius), number = half * 2
            let reach = Self.reach(
                from: SIMD2<Double>(cells[number].middle), to: SIMD2<Double>(cells[number + 1].middle), along: way(one, other), radii: (radius, radius),
                parting: second.0, meeting: second.1
            ) { (edge(number, $0), edge(number + 1, $0)) }
            pairs[half] = max(reach, gathering * radius)
        }
        guard form.cells[2] != nil else { return [pairs.x, pairs.y, 0] }
        /// A half, also while it divides.
        func half(_ number: Int, _ place: SIMD2<Double>) -> Double { form.isShared(number * 2) ? joined(edge(number * 2, place), edge(number * 2 + 1, place), pairs[number]) : edge(number * 2, place) }
        let middles = [0, 1].map { number in form.isShared(number * 2) ? SIMD2<Double>(cells[number * 2].middle + cells[number * 2 + 1].middle) / 2 : SIMD2<Double>(cells[number * 2].middle) }
        let along = way(form.halves[0], form.halves[1]), radius = Double(min(cells[0].radius, cells[2].radius))
        let whole = Self.reach(
            from: middles[0], to: middles[1], along: along, radii: (Double(cells[0].radius), Double(cells[2].radius)), parting: first.0, meeting: first.1
        ) { (half(0, $0), half(1, $0)) }

        // Halves that are still two cells long meet along their sides, long before their middles do. The deeper they press into each
        // other, the softer it gets where they meet.
        let seam = (middles[0] + middles[1]) / 2, across = SIMD2(-along.y, along.x) * radius
        var pressed = 0.0
        for step in -6...6 {
            let place = seam + across * Double(step) * 0.25
            pressed = max(pressed, -half(0, place) - half(1, place))
        }
        return [pairs.x, pairs.y, max(whole, min(pressed * 2.5, 0.6 * radius) * smooth(0, 0.3, split), gathering * radius)]
    }

    // MARK: - One picture

    mutating func picture(of moment: LookMoment) -> CellPicture {
        let motion = moment.isCalm ? 0 : moment.motion, move = min(motion, 1), live = moment.live, spb = moment.secondsPerBeat
        time += moment.seconds * motion
        let listen = listen.move(to: moment.isTalking ? 1 : 0, speed: 4.4, in: moment), think = think.glow(to: moment.isThinking ? 1 : 0, speed: 5, in: moment)
        let open = open.move(to: moment.isTalking ? 1 : moment.isThinking ? 0.8 : 0, speed: 4.6, damping: 0.86, in: moment), hollow = min(max(open * 1.5, 0), 1)
        let level = level.glow(to: min(moment.level, 1.2), speed: 18, in: moment) * listen, some = moment.isAnything, force = live * (1 - 0.6 * listen)
        let drums = moment[.drums], shaker = moment[.shaker], arpeggio = moment[.arpeggio], low = moment[.bass]
        let sung = chord.glow(to: moment[.chords].level(full: 2.2), speed: 9, in: moment), bass = bass.glow(to: low.level(), speed: 12, in: moment)
        let kick = drums.beats(.kick).reduce(0) { $0 + $1.strength * blow($1.age, fall: 7.5) } * force
        let clap = drums.beats(.clap).reduce(0) { $0 + $1.strength * blow($1.age, fall: 6.5) } * force
        let struck = moment[.stabs].hits.reduce(0) { max($0, $1.strength * blow($1.age, fall: 5)) } * live
        for index in presses.indices { presses[index].age += moment.seconds }
        presses = presses.filter { $0.age < 3 }

        var picture = CellPicture(), uniforms = CellUniforms()

        // The life of a chord. It divides on the beat, its halves divide a moment later, and before it ends they flow back together.
        let last = cast, (cast, share, light) = follow(moment), left = cast.left, on = share * (1 - smooth(0, 0.5, open)), form = on > 0.001 ? cast.form : .drop
        if let last, !last.chord.isStill(cast.chord) || cast.beats < last.beats { for index in presses.indices { presses[index].cell = nil } }
        let first = land(cast.age, speed: 11.5, damping: 0.52) * (1 - smooth(0.40, 0, left)) * on
        let second = land(cast.age - 0.21, speed: 11.5, damping: 0.52) * (1 - smooth(0.66, 0.20, left)) * on
        let end = smooth(0, 0.4, left), there = form.there

        // What turns a cell also lights it, one after the other.
        var angles = [0.0, 0, 0, 0], strikes = angles, lifts = angles
        let order = [0, 3, 1, 2].filter(there.contains)
        for (index, beat) in cast.turns.enumerated() where cast.beats > beat {
            let cell = order[index % order.count], age = (cast.beats - beat) * spb
            angles[cell] += (index % 2 == 0 ? 1 : -1) * .pi / 2 * land(age, speed: 13, damping: 0.55)
            strikes[cell] += blow(age, fall: 4.2) * end
        }
        for press in presses {
            guard let cell = press.cell else { continue }
            if !moment.isCalm { angles[cell] += .pi / 2 * land(press.age, speed: 13, damping: 0.55) }
            lifts[cell] += blow(press.age, fall: 5) * end
        }

        // The cells, and the notes in them.
        let place = Self.place(in: moment.size, onWall: moment.onWall), thin = mix(0.115, 0.15, think), ring = place.words / place.unit
        let whole = mix(1.35, 1.72, on) * (1 + 0.012 * sin(time * 1.1) * (1 - on)), pulse = (1 + 0.035 * kick * motion) * (1 + 0.03 * level)
        let isLeaving = left * spb < 0.10, settled = form.cells[1] == nil && form.cells[2] == nil ? 0 : on * (isLeaving ? 1 : smooth(0.42, 0.82, left)), turn = smooth(0.65, 0.15, left)
        var cells: [GlassCell] = []
        for slot in 0..<4 {
            let number = there.firstIndex(of: slot) ?? 0, middle = form.place(of: slot, first, second, isTall: place.isTall) * pulse
            let half = (form.isShared(slot) ? Form.half : 1) * form.size, radius = mix(mix(whole, half, min(max(first, 0), 1)), form.size, min(max(second, 0), 1))
            var cell = GlassCell()
            cell.middle = SIMD2<Float>(middle)
            cell.radius = there.contains(slot) ? Float(mix(radius, ring + thin, open) * pulse) : 0
            cell.angle = Float([1.0, 0, 3, 2][number] * .pi / 2 + angles[slot])

            // Channels run in one after the other, and heal in the same order. On the way to the timeline there is no room for them.
            let healed = smooth(0, 0.42, moment.passage), from = max(smooth(0, 1, (1.32 - left - Double(number) * 0.05) / 0.46), healed), to = smooth(0, 1, (cast.age - 0.44 - Double(number) * 0.05) / 0.38) * smooth(0.45, 1, on)
            (cell.from, cell.to) = (Float(from), Float(max(from, to)))
            cell.lift = Float((0.10 * strikes[slot] + 0.16 * lifts[slot]) * on * motion)
            cell.struck = Float(min(strikes[slot] * max(struck, 0.55) + lifts[slot], 1.6) * on)

            // The notes go first. They come home a moment before the chord ends, and leave for their new cells a moment before it lands.
            let spin = time * 0.55 + Double(slot) * .pi / 2 + 1.1, orbit = SIMD2(cos(spin), sin(spin)) * mix(0.72, ring, hollow)
            let home = (isLeaving ? cast.next : form).place(of: slot, isTall: place.isTall), goal = orbit + (home - orbit) * settled
            let lamp = lamps[slot].move(to: [goal.x, goal.y, settled], speed: 13, damping: 0.62, in: moment), loose = 1 - min(max(lamp.z, 0), 1)
            cell.lamp = [Float(lamp.x), Float(lamp.y)]
            cell.color = tints[slot].glow(to: mix(Cast.color(of: slot, cast.notes), Cast.color(of: slot, cast.coming), turn), speed: 24, in: moment)
            func part(of form: Form) -> Double { form.there.count == 1 || form.there.contains(slot) ? 1 : 0 }
            cell.share = Float(shares[slot].glow(to: mix(part(of: form), part(of: cast.next), turn), speed: 24, in: moment))
            let glow = 0.22 + 0.30 * some * mix(0.5, 1, live) + 0.75 * sung + 0.7 * strikes[slot] * on + 0.6 * level
            cell.light = Float(glow * mix(1, 0.8, hollow))
            cell.spread = Float(mix(0.34, 0.30, loose) * (1 + 0.3 * sung) * mix(1, 1.6, hollow))
            cells.append(cell)
        }
        fill(&uniforms.cells, with: cells)
        uniforms.joins = SIMD3<Float>(necks(
            of: cells, in: form, first: (cast.age / 0.34, (left - 0.06) / 0.5), second: ((cast.age - 0.21) / 0.34, (left - 0.25) / 0.6),
            split: second, gathering: 3.6 * on * (1 - on), isTall: place.isTall
        ))
        // While they are one body, their colours and their light run into each other.
        let loose = max(1 - smooth(0.10, 0.62, cast.age), smooth(1, 0.45, left), 1 - on)
        uniforms.keep = Float(36 * pow(0.07, loose))
        uniforms.blend = [Float(mix(0.05, 0.9, loose)), Float(mix(2.8, 1.5, loose))]

        // Around somebody's words it is only a ring, and the agent runs along it.
        let edge = Double(cells[0].radius), head = .pi / 2 - moment.head * 2 * .pi, way = SIMD2<Float>(Float(cos(head)), Float(sin(head))), inside = Float(edge - thin)
        uniforms.hole = hollow > 0.01 ? Float(mix(-0.2, edge - 2 * thin, smooth(0, 1, hollow))) : -1
        uniforms.drop = [way.x * inside, way.y * inside, Float(think * 0.20)]
        uniforms.lamp = [way.x * Float(edge), way.y * Float(edge), Float(think * 1.6)]
        (uniforms.voice, uniforms.sway, uniforms.time) = (Float(0.035 * level + 0.006 * hollow), Float(0.02 * (1 - on) * (1 - hollow)), Float(time * 2.6))
        let jelly = Float(low.hits.reduce(0) { $0 + $1.strength * exp(-$1.age * 5.5) * sin($1.age * 19) } * 0.030 * live * motion)
        uniforms.squash = [1 - jelly, 1 + jelly]

        // Small dots in the gaps keep the eighths: those on a beat in every other gap, and the ones between beats in the rest.
        let ticks = drums.beats(.hat).map { ($0, 0.8) } + shaker.hits.map { ($0, 1.0) }, isTicking = min((drums.presence + shaker.presence) * 1.2, 1)
        uniforms.dotCount = fill(&uniforms.dots, with: form.gaps.enumerated().map { index, gap in
            let tick = ticks.filter { Int(($0.0.beat * 2).rounded()) % 2 == index % 2 }.reduce(0) { max($0, $1.0.strength * $1.1 * blow($1.0.age, fall: 5.5)) } * live
            let middle = form.upright(gap, place.isTall) * form.size * second * pulse
            let size = form.size * (0.030 + 0.075 * min(tick, 1)) * min(max(second * 1.6 - 0.6, 0), 1) * isTicking * smooth(0.4, 1, on)
            return SIMD4<Float>(Float(middle.x), Float(middle.y), Float(size), Float((0.55 + 1.6 * tick) * smooth(0.005, 0.03, size)))
        })

        // The arpeggio rolls through the channels, one bead for each note.
        uniforms.beadCount = fill(&uniforms.beads, with: arpeggio.hits.filter { $0.age < 0.8 }.map { hit in
            let step = Int((hit.beat * 4).rounded()), cell = cells[there[step % there.count]], way = 1 - pow(1 - min(hit.age / 0.62, 1), 1.7), turn = way * .pi / 2
            let side = (step * 2 + step / 4) % 3, across = side == 0 ? SIMD2(mix(-1.02, 1.02, way), 0) : SIMD2(1 - cos(turn), (1 - sin(turn)) * (side == 1 ? 1 : -1))
            let (c, s) = (Double(cos(cell.angle)), Double(sin(cell.angle))), at = SIMD2(c * across.x - s * across.y, s * across.x + c * across.y)
            let light = hit.strength * live * smooth(0, 0.05, hit.age) * smooth(0.8, 0.35, hit.age) * min(Double(cell.to - cell.from) * 1.4, 1)
            return SIMD4<Float>(cell.middle.x + cell.radius * Float(at.x), cell.middle.y + cell.radius * Float(at.y), Float(light), 0)
        })

        // Every kick sends an outline outward. Further out it forgets its corners.
        func outline(_ age: Double, _ light: Double) -> SIMD4<Float> { [Float(0.10 + 3.1 * (1 - exp(-age * 1.25))), Float(light * blow(age, fall: 2)), 0, 0] }
        let outlines = drums.beats(.kick).filter { $0.age < 2.8 }.map { outline($0.age, 0.62 * $0.strength * force * (1 - 0.9 * listen) * mix(0.4, 1, move)) } + presses.map { outline($0.age, 0.8) }
        uniforms.echoCount = fill(&uniforms.echoes, with: outlines.sorted { $0.y > $1.y })

        // The bass is the light in the channels, in the colour of its note, and a clap makes it flash.
        let color = wire.glow(to: low.hits.first.map { hue(of: $0.pitch) } ?? [0.045, 0.15, 1], speed: 14, in: moment)
        uniforms.wire = mix(color, [1, 1, 1], 0.12 + 0.42 * clap) * Float((0.95 * bass + 1.05 * clap) * on)
        uniforms.halo = [Float(0.12 * some + 0.20 * sung + 0.24 * kick), Float(0.010 * some + 0.018 * sung + 0.030 * bass)]
        uniforms.glow = Float((0.10 + 0.12 * some + 0.16 * sung) * mix(1, 0.75, hollow))
        (uniforms.rim, uniforms.dome, uniforms.light) = (Float(0.42 + 0.42 * sung + 0.2 * level), Float(1 - smooth(0, 0.4, hollow)), Float(light))

        // Melodies pass behind the glass, and voices below them.
        uniforms.head = Float(min(3.05, moment.size.x / 2 / place.unit * 0.81))
        var sounds: [SIMD4<Float>] = []
        for (index, line) in moment.lines.enumerated() {
            if index == heads.count { heads.append(Eases()) }
            let point = line.point(at: line.beat - 0.03), sound = heads[index].glow(to: SIMD2<Float>(point.width, point.heat), speed: 26, in: moment), count = picture.lines.all.count
            picture.lines.add(line, strength: 1 - listen, place: line.isVoice ? -1 : 0)
            if picture.lines.all.count > count { sounds.append([sound.x, sound.y, 0, 0]) }
        }
        uniforms.lineCount = fill(&uniforms.sung, with: sounds)

        // It stands nearly square to whoever looks, breathes a little, and faces whoever talks.
        let free = 1 - listen, far = 15.0, pitch = (-0.20 + moment.turn.y * 0.9 + 0.035 * sin(time * 0.37)) * free
        let across = -0.455 + moment.turn.x * 0.95 + 0.053 * sin(time * 0.21) + 0.10 * sin(time * 0.29), yaw = 1.2 * tanh(across / 1.2) * free
        let sides: [SIMD3<Double>] = [[cos(yaw), sin(pitch) * sin(yaw), -cos(pitch) * sin(yaw)], [0, cos(pitch), sin(pitch)], [sin(yaw), -sin(pitch) * cos(yaw), cos(pitch) * cos(yaw)]]
        let eye = SIMD3(sides[0].z, sides[1].z, sides[2].z) * far
        uniforms.pose = simd_float3x3(SIMD3<Float>(sides[0]), SIMD3<Float>(sides[1]), SIMD3<Float>(sides[2]))
        (uniforms.eye, uniforms.far) = (SIMD3<Float>(eye), Float(far))
        uniforms.deep = Float(mix(0.20, 0.13, hollow))
        uniforms.top = uniforms.deep + cells.reduce(0) { max($0, $1.lift) } + 0.001
        (uniforms.middle, uniforms.unit) = (SIMD2<Float>(place.middle * moment.scale), SIMD2<Float>(moment.scale * place.unit))
        let reach = cells.filter { $0.radius > 0 }.reduce(SIMD2<Float>(2.05, 1.45)) { pointwiseMax($0, SIMD2(abs($1.middle.x), abs($1.middle.y)) + $1.radius) }
        // Where cells flow together, the glass is larger than they are.
        uniforms.box = reach + 0.35 + 0.25 * (max(uniforms.joins.x, uniforms.joins.y) + uniforms.joins.z)

        if let press = moment.press {
            let ray = SIMD3((press.x - place.middle.x) / place.unit, (place.middle.y - press.y) / place.unit, -far), seen = SIMD3(dot(ray, sides[0]), dot(ray, sides[1]), dot(ray, sides[2]))
            let spot = eye - seen * (eye.z / seen.z), at = SIMD2<Float>(Float(spot.x), Float(spot.y))
            let hit = on > 0.5 ? there.last { length(at - cells[$0].middle) < cells[$0].radius } : nil
            presses = (presses + [Press(cell: hit)]).suffix(8)
        }
        picture.uniforms = uniforms
        return picture
    }
}
