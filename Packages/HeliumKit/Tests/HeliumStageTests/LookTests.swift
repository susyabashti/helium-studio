import CoreGraphics
import HeliumSong
@testable import HeliumStage
import HeliumStageTypes
import Metal
import Testing
import simd

struct LookFadeTests {
    /// Moves on for a while, and hands over what there is to see in every picture.
    private func run(_ fade: inout LookFade, to look: Look, seconds: Double, each: ([Look: Double]) -> Void) {
        for _ in 0..<Int((seconds * 60).rounded()) {
            fade.move(to: look, over: 1 / 60)
            each(Dictionary(uniqueKeysWithValues: fade.shares.map { ($0.look, $0.share) }))
        }
    }

    @Test func oneLookGivesWayToAnotherWithoutAJump() {
        var fade = LookFade(.ring), last: [Look: Double] = [.ring: 1]
        // Somebody goes through all of them faster than they can follow, and back again.
        let way: [(Look, Double)] = [(.orb, 0.3), (.aurora, 0.1), (.bloom, 1.2), (.cell, 0.3), (.bloom, 0.2), (.cell, 0.1), (.ring, 2)]
        for (look, seconds) in way {
            run(&fade, to: look, seconds: seconds) { shares in
                #expect(shares.count <= 2)
                #expect(abs(shares.values.reduce(0, +) - 1) < 1e-9)
                for look in Look.allCases {
                    let now = shares[look] ?? 0, before = last[look] ?? 0
                    #expect(abs(now - before) < 0.08)
                }
                last = shares
            }
        }
        #expect(last == [.ring: 1])
    }

    @Test func theLooksGoRound() {
        #expect(Look.ring.next() == .orb && Look.ring.next(-1) == .dream && Look.dream.next() == .ring)
        #expect(Look.aurora.name == "Aurora")
    }
}

struct ChordTests {
    private func chord(_ name: String) throws -> ChordShape { ChordShape(Set(try #require(Chord(name: name, beats: 4).pitches)), at: 0) }

    @Test func aChordHasAShape() throws {
        let minor = try chord("Dm7"), major = try chord("G"), soft = try chord("Fmaj7")
        #expect((minor.root, minor.third, minor.seventh) == (2, 3, 10))
        #expect((major.root, major.third, major.seventh) == (7, 4, 0))
        #expect((soft.root, soft.third, soft.seventh) == (5, 4, 11))
    }

    @Test func theDemoHasThreeChords() throws {
        let song = DiscoSession.session.song, played = ChordShape.all(in: try #require(song.tracks[.chords]).notes)
        #expect(played.map(\.beat) == [0, 8, 12] && played.map(\.length) == [8, 4, 4])
        #expect(played.map(\.root) == [2, 5, 7])
        // Struck again and again, they are still the same three, and so they are if nobody plays them.
        #expect(ChordShape.all(in: try #require(song.tracks[.piano]).notes).count == 3)
        #expect(ChordShape.all(in: Harmony(chords: song.chords)).map(\.root) == [2, 5, 7])
    }

    @Test func strummedAndBrokenChordsAreChordsToo() {
        let strummed = [(0.0, 60), (0.04, 64), (0.08, 67), (2, 72), (4, 57), (4.05, 60), (4.1, 64)].map { Note(beat: $0.0, length: 1, pitch: $0.1) }
        #expect(ChordShape.all(in: strummed).map(\.pitches) == [[60, 64, 67], [57, 60, 64]])
        let broken = [(0.0, 60), (1, 64), (2, 67), (4, 57), (5, 60), (6, 64)].map { Note(beat: $0.0, length: 1, pitch: $0.1) }
        #expect(ChordShape.all(in: broken).map(\.beat) == [0, 4])
        #expect(ChordShape.all(in: [Note(beat: 0, length: 1, pitch: 60)]).isEmpty && ChordShape.all(in: Harmony()).isEmpty)
    }

    /// A lively piano strikes other notes in between. Shapes only follow what lasts for a beat, and get there before it is over.
    @Test func quickChordsDontCutAShapeShort() throws {
        let struck = [(0.0, [60, 64, 67]), (0.5, [62, 65]), (1, [57, 60, 64]), (2, [60, 64, 67]), (3.5, [59, 62]), (4, [57, 60, 64])]
        let shapes = ChordShape.all(in: struck.flatMap { chord in chord.1.map { Note(beat: chord.0, length: 0.4, pitch: $0) } })
        #expect(shapes.map(\.beat) == [0, 1, 2, 4] && shapes.map(\.length) == [1, 1, 2, 12])

        let track = try #require(ChordTrack(.stabs, shapes, arrival: 0, presence: 1))
        var turn = Turn<Int>(), moment = LookMoment(), last = 0.0
        moment.seconds = 1 / 60
        for frame in 0..<600 {
            moment.beat = Double(frame) / 60 / moment.secondsPerBeat
            let chord = track.at(moment.beat), form = turn.follow(chord, in: moment, for: 1.2, rest: -1) { $0.root }
            #expect(form.now == chord.now.root)
            if form.age < last { #expect(last > 1.1) }
            last = form.age
        }
        // Without chords it goes back to rest, from the beginning.
        #expect(turn.follow(nil, in: moment, for: 1.2, rest: -1) { $0.root }.age < 0.1)
    }

    /// The first chord of a song has none before it. Once round the loop, it has.
    @Test func aChordKnowsItsNeighbours() throws {
        let shapes = ChordShape.all(in: try #require(DiscoSession.session.song.tracks[.chords]).notes)
        let track = try #require(ChordTrack(.chords, shapes, arrival: 0, presence: 1))
        #expect(track.at(1).last == nil && track.at(1).next.root == 5 && track.at(1).left == 7)
        #expect(track.at(9).last?.root == 2 && track.at(9).age == 1)
        #expect(track.at(17).last?.root == 7)
    }

    /// Shapes begin to change before the chord does, so they have to know which one the next section begins with.
    @Test func theNextSectionIsKnownBeforeItBegins() throws {
        func chords(_ names: [String]) -> [ChordShape] { ChordShape.all(in: Chord.notes(names.map { Chord(name: $0, beats: 4) })) }
        let verse = chords(["Dm7", "F", "C", "G"]), chorus = chords(["Bbmaj7", "C", "Am7", "Dm"])
        let track = try #require(ChordTrack(.chords, verse, arrival: 0, coming: (chorus, 32), presence: 1))
        #expect(track.at(13).next.root == 2 && track.at(27).next.root == 7)
        #expect(track.at(29).now.root == 7 && track.at(29).next.root == 10 && track.at(29).left == 3)
        // A song can also go on somewhere else before a chord is over.
        let short = try #require(ChordTrack(.chords, verse, arrival: 0, coming: (chorus, 22), presence: 1))
        #expect(short.at(21).now.root == 5 && short.at(21).next.root == 0 && short.at(21).left == 1)
        // A section in which nobody plays chords has none to look forward to.
        #expect(try #require(ChordTrack(.chords, verse, arrival: 0, coming: ([], 32), presence: 1)).at(29).next.root == 2)
    }
}

/// The demo's chords at every picture of a song, without anything else that plays.
private struct Rehearsal {
    var moment = LookMoment()

    init(from beat: Double = 0) throws {
        (moment.beat, moment.seconds) = (beat, 1 / 60)
        change(to: ChordShape.all(in: try #require(DiscoSession.session.song.tracks[.chords]).notes))
    }

    mutating func change(to chords: [ChordShape]) { moment.chords = ChordTrack(.chords, chords, arrival: 0, presence: 1) }

    mutating func play(seconds: Double, _ each: (LookMoment) -> Void) {
        for _ in 0..<Int((seconds * 60).rounded()) {
            each(moment)
            moment.beat += 1 / 60 / moment.secondsPerBeat
        }
    }
}

struct LookShapeTests {
    /// The disc remembers the last bars, whatever happens to the song after that.
    @Test func aDropKeepsTheChordItWasBornWith() throws {
        var song = try Rehearsal(), look = DreamLook(), born: [Int: Float] = [:], angles: [Int: Float] = [:]
        song.play(seconds: 12) { moment in
            let uniforms = look.picture(of: moment).uniforms, rings = [uniforms.rings.0, uniforms.rings.1, uniforms.rings.2, uniforms.rings.3], newest = Int(moment.beat / 2)
            if born[newest] == nil { born[newest] = moment.chord!.now.root == 7 ? 8 : moment.chord!.now.root == 5 ? 7 : 5 }
            for (index, ring) in rings.enumerated() where newest >= index {
                #expect(ring.cells == born[newest - index])
                if let angle = angles[newest - index] { #expect(abs(remainder(ring.angle - angle, 2 * .pi)) < 0.01) }
                angles[newest - index] = ring.angle
            }
        }
        #expect(Set(born.values) == [5, 7, 8])
    }

    /// Whichever chords come, and even if they take over in the middle of another one, no cell is suddenly somewhere else.
    @Test func cellsMoveWithoutAJump() throws {
        var song = try Rehearsal(), look = CellLook(), last: [GlassCell] = [], most = 0
        // The longest way from one picture to the next, and the largest changes in size, color and share.
        var step: Float = 0, growth: Float = 0, turn: Float = 0, shift: Float = 0
        func watch(_ moment: LookMoment) {
            let list = look.picture(of: moment).uniforms.cells, cells = [list.0, list.1, list.2, list.3]
            for (now, before) in zip(cells, last) {
                // One that wasn't there comes out of another one.
                if now.radius > 0, let from = before.radius > 0 ? before : last.filter({ $0.radius > 0 }).min(by: { distance($0.middle, now.middle) < distance($1.middle, now.middle) }) {
                    (step, growth) = (max(step, distance(from.middle, now.middle)), max(growth, abs(from.radius - now.radius)))
                }
                (step, turn, shift) = (max(step, distance(before.lamp, now.lamp)), max(turn, distance(before.color, now.color)), max(shift, abs(before.share - now.share)))
            }
            (last, most) = (cells, max(most, cells.filter { $0.radius > 0 }.count))
        }
        song.play(seconds: 9.5, watch)
        #expect(most == 4 && step < 0.35 && growth < 0.1 && turn < 0.2 && shift < 0.2, "\(most) cells, \(step), \(growth), \(turn), \(shift)")
        // Quick chords move faster.
        func chords(_ all: [(Double, [Int])]) -> [ChordShape] { ChordShape.all(in: all.flatMap { chord in chord.1.map { Note(beat: chord.0, length: 1, pitch: $0) } }) }
        song.change(to: chords([(0, [60, 67]), (6, [57, 60, 64]), (7, [55, 59, 62, 65]), (8, [60, 64, 67]), (12, [50, 53, 57, 61, 64])]))
        song.play(seconds: 9, watch)
        // Without chords it is one drop.
        song.moment.chords = nil
        song.play(seconds: 2, watch)
        #expect(last.filter { $0.radius > 0 }.count == 1)
        #expect(step < 0.55 && growth < 0.15 && turn < 0.2 && shift < 0.2, "\(step), \(growth), \(turn), \(shift)")
    }

    /// The glass is drawn on a sheet. Wherever somebody stops talking, its cells flow together on their way back, and that makes it larger.
    @Test func theGlassStaysOnItsSheet() throws {
        var least: Float = 1
        for end in stride(from: 0.0, to: 8, by: 0.5) {
            var song = try Rehearsal(from: 2 + end), look = CellLook()
            func watch(_ moment: LookMoment) {
                let u = look.picture(of: moment).uniforms, cells = [u.cells.0, u.cells.1, u.cells.2, u.cells.3]
                /// The same as `bodyAt` in the shader, for a body that isn't swayed.
                func edge(_ place: SIMD2<Float>) -> Double {
                    let edges = cells.map { $0.radius > 0 ? Double(distance(place, $0.middle) - $0.radius) : 1e3 }
                    return joined(joined(edges[0], edges[1], Double(u.joins.x)), joined(edges[2], edges[3], Double(u.joins.y)), Double(u.joins.z))
                }
                for way in stride(from: Float(-1), through: 1, by: 0.05) {
                    for place in [SIMD2(way, 1), SIMD2(way, -1), SIMD2(1, way), SIMD2(-1, way)] { least = min(least, Float(edge(place * u.box))) }
                }
            }
            song.moment.isTalking = true
            song.play(seconds: 2, watch)
            song.moment.isTalking = false
            song.play(seconds: 1.5, watch)
        }
        #expect(least > 0.2, "\(least)")
    }

    /// Dm7 and Fmaj7 have three notes in common. They stay where they are, and so do their colours.
    @Test func aNoteKeepsItsCell() throws {
        var song = try Rehearsal(), look = CellLook(), colors: [[SIMD3<Float>]] = []
        song.play(seconds: 5) { moment in
            let list = look.picture(of: moment).uniforms.cells
            if [4.0, 10].contains(where: { abs($0 - moment.beat) < 0.017 }) { colors.append([list.0.color, list.1.color, list.2.color, list.3.color]) }
        }
        #expect(colors.count == 2 && zip(colors[0], colors[1]).filter { distance($0, $1) < 0.01 }.count == 3)
        #expect(Set(colors[0]).count == 4)
    }

    /// With less motion asked for, one chord goes out before the next one is to be seen, and quick ones are left out.
    @Test func aVeilCoversEveryChange() throws {
        var song = try Rehearsal(from: 7), veil = Veil(), last = (root: 2, light: 1.0), roots: [Int] = []
        song.play(seconds: 6) { moment in
            let (chord, light) = veil.follow(moment.chord, in: moment)
            #expect(abs(light - last.light) < 0.12)
            if let root = chord?.root, root != last.root {
                #expect(light < 0.01)
                roots.append(root)
            }
            last = (chord?.root ?? -1, light)
        }
        #expect(roots == [5, 7, 2] && last.light == 1)
        song.moment.secondsPerBeat = 0.15
        song.play(seconds: 6) { #expect(veil.follow($0.chord, in: $0).chord?.root == 2) }
    }
}

struct LookDirectorTests {
    private func play(_ director: inout StageDirector, _ input: StageInput, from: Double, seconds: Double, each: (StageDirector) -> Void = { _ in }) {
        for frame in 0..<Int((seconds * 60).rounded()) {
            director.update(input, clock: Moment(beat: from + Double(frame) * Song.defaultTempo / 3600, isPlaying: true), seconds: 1 / 60, size: [1280, 800])
            each(director)
        }
    }

    private var input: StageInput {
        var input = StageInput()
        input.arrangement = Arrangement(always: DiscoSession.session.song)
        (input.isIdle, input.look) = (false, .bloom)
        return input
    }

    @Test func aLookTakesThePlaceOfTheRing() {
        var director = StageDirector(), input = input
        play(&director, input, from: 0, seconds: 1)
        #expect(director.frame.layers.map(\.look) == [.bloom])
        #expect(director.frame.glass.isEmpty && director.frame.longNotes.isEmpty && director.frame.lines.isEmpty)
        // The timeline is the ring, whichever look there was before.
        input.view = .timeline
        play(&director, input, from: 2, seconds: 0.4)
        #expect(director.frame.layers.map(\.look) == [.bloom, .ring] && !director.frame.glass.isEmpty)
        play(&director, input, from: 2.8, seconds: 1)
        #expect(director.frame.layers.map(\.look) == [.ring])
    }

    @Test func anotherSongComesOutOfTheDark() {
        var director = StageDirector(), input = input, last = 1.0, least = 1.0
        play(&director, input, from: 0, seconds: 1)
        input.take += 1
        input.arrangement = Arrangement(DiscoSession.session, from: 0, spacing: Song.beats)
        play(&director, input, from: -2, seconds: 2) { director in
            let share = director.frame.layers[0].share
            #expect(abs(share - last) < 0.12)
            (last, least) = (share, min(least, share))
        }
        #expect(least < 0.01 && last == 1)
    }

    /// Shapes would have to move to make room for words. With less motion asked for, the look goes dark for a moment instead.
    @Test func withLessMotionALookChangesInTheDark() {
        for isCalm in [true, false] {
            var director = StageDirector(), input = input, least = 1.0
            input.isCalm = isCalm
            play(&director, input, from: 0, seconds: 1)
            input.attention = .voice
            play(&director, input, from: 2, seconds: 1.5) { least = min(least, $0.frame.layers[0].share) }
            #expect((least < 0.01) == isCalm && director.frame.layers[0].share == 1)
        }
    }

    /// On a wall, somebody can also press next to the picture. Seen from a crooked one, that can be endlessly far away.
    @Test func aPressNextToThePictureDoesNothing() throws {
        /// How many rings there are on the water of Aurora right after it.
        func rings(pressing place: SIMD2<Double>) throws -> Int32 {
            var director = StageDirector(), input = input
            input.look = .aurora
            play(&director, input, from: 0, seconds: 0.2)
            (input.press.count, input.press.place) = (1, place)
            play(&director, input, from: 0.4, seconds: 0.1)
            guard case .aurora(let picture) = try #require(director.frame.layers.first).picture else { return -1 }
            return picture.uniforms.ringCount
        }
        let none = try rings(pressing: [1.2, 0.9])
        #expect(try rings(pressing: [0.5, 0.9]) == none + 1 && rings(pressing: [.infinity, .nan]) == none)
    }

    /// The cloth is made of flat strips. They are narrow where it bends, so its folds are round however far a kick or somebody's words push it.
    @Test func theFoldsOfTheClothAreRound() {
        var director = StageDirector(), input = input, turn: Float = 0, widths: [Float] = []
        input.look = .aurora
        func watch(_ director: StageDirector) {
            guard case .aurora(let picture) = director.frame.layers[0].picture else { return }
            for (edge, next) in zip(picture.edges, picture.edges.dropFirst()) {
                turn = max(turn, abs(next.foot.z - edge.foot.z), abs(next.top.z - edge.top.z))
                widths.append((next.side - edge.side) * Float(AuroraStripCount) / 2)
            }
        }
        play(&director, input, from: 0, seconds: 12, each: watch)
        input.attention = .voice
        play(&director, input, from: 24.4, seconds: 2, each: watch)
        let (narrowest, widest) = (widths.min() ?? 0, widths.max() ?? 0)
        #expect(turn < 0.12 && narrowest > 0.2 && widest < 4, "\(turn), \(narrowest), \(widest)")
    }

    @Test func aLookHearsEveryTrack() throws {
        let notes = [Note(beat: 0, length: 1, pitch: 60)], moment = Moment(beat: 20, isPlaying: true)
        func role(_ lane: Lane, _ track: Track) throws -> Role {
            var song = Song()
            song.tracks[lane] = track
            return try #require(TrackState(lane, in: Arrangement(always: song), at: moment)).role
        }
        for (lane, track) in DiscoSession.session.song.tracks {
            let expected: Role = switch lane {
            case .drums: .drums
            case .bass: .bass
            case .chords: .chords
            case .piano: .stabs
            case .tambourine: .shaker
            case .arpeggiator: .arpeggio
            case .lead: .melody
            default: .voice
            }
            #expect(try role(lane, track) == expected)
        }
        #expect(try role(.tambourine, Track(name: "Bells", instrument: .housePiano, notes: notes)) == .arpeggio)
        #expect(try role(.lead, Track(name: "Choir", Vocal(take: "one", voice: .choir))) == .voice)
    }
}

@Suite(.enabled(if: MTLCreateSystemDefaultDevice()?.supportsFamily(.metal4) == true)) struct LookPictureTests {
    private static let width = 640, height = 400

    /// Every look has light in the middle, and never loses a number on the way.
    @Test(arguments: Look.allCases) func aLookIsAPicture(look: Look) throws {
        let device = try #require(MTLCreateSystemDefaultDevice()), renderer = try StageRenderer(device: device)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: StageRenderer.pixelFormat, width: Self.width, height: Self.height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        let texture = try #require(device.makeTexture(descriptor: descriptor)), set = try device.makeResidencySet(descriptor: MTLResidencySetDescriptor())
        set.addAllocation(texture)
        set.commit()
        renderer.use(set)
        try renderer.prepare(look)

        var director = StageDirector(), input = StageInput()
        input.arrangement = Arrangement(always: DiscoSession.session.song)
        (input.isIdle, input.look) = (false, look)
        for frame in 0..<90 {
            // It takes the place of the ring on the way, so there are two pictures for a while.
            input.look = frame < 30 ? .ring : look
            director.update(input, clock: Moment(beat: Double(frame) * 0.034, isPlaying: true), seconds: 1 / 60, size: [Double(Self.width), Double(Self.height)])
            if frame % 10 == 0 { renderer.draw(director.frame, to: texture) }
        }
        renderer.draw(director.frame, to: texture)
        renderer.finishDrawing()
        var pixels = [SIMD4<Float16>](repeating: .zero, count: Self.width * Self.height)
        pixels.withUnsafeMutableBytes { texture.getBytes($0.baseAddress!, bytesPerRow: Self.width * 8, from: MTLRegionMake2D(0, 0, Self.width, Self.height), mipmapLevel: 0) }
        #expect(pixels.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        #expect(pixels.contains { max($0.x, $0.y, $0.z) > 0.5 })
    }
}
