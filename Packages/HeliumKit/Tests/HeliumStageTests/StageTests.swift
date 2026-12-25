import CoreGraphics
import HeliumSong
@testable import HeliumStage
import HeliumStageTypes
import Metal
import Testing
import simd

struct TrackStateTests {
    let session = Arrangement(DiscoSession.session, from: 0, spacing: 16)

    private func state(_ lane: Lane, at beat: Double) -> TrackState? {
        TrackState(lane, in: session, at: Moment(beat: beat, isPlaying: true))
    }

    @Test func aLaneIsEmptyUntilItsStep() {
        #expect(state(.bass, at: 31) == nil)
        #expect(state(.bass, at: 40) != nil)
    }

    @Test func anotherInstrumentKeepsTheNotes() throws {
        let organ = try #require(state(.chords, at: 20))
        #expect(organ.arrival == 0)
        #expect(organ.before == nil)
        #expect(abs(try #require(organ.turning) - 4 * 60 / Song.defaultTempo) < 0.001)
        #expect(try #require(state(.chords, at: 10)).turning == nil)
    }

    @Test func turningATrackDownLeavesItsPictureAlone() throws {
        var arrangement = Arrangement(always: DiscoSession.session.song), quieter = DiscoSession.session.song
        quieter.apply(.level(.chords, -6))
        arrangement.change(to: quieter, at: 4)
        let chords = try #require(TrackState(.chords, in: arrangement, at: Moment(beat: 5, isPlaying: true)))
        #expect(chords.arrival == -.infinity)
        #expect(chords.turning == .infinity)
        #expect(chords.presence == 1)
    }

    @Test func theSessionKeepsItsLookAndHighNotesStayInTheGlass() {
        for (lane, track) in DiscoSession.session.song.tracks { #expect(lane.look.fitting(track.notes).middle == lane.look.middle) }
        let notes = [Note(beat: 0, length: 1, pitch: 24), Note(beat: 1, length: 1, pitch: 60)], look = Lane.bass.look.fitting(notes)
        #expect(notes.allSatisfy { abs(look.height(of: $0)) < look.halfHeight })
    }

    @Test func newNotesAreWrittenOverTheOldOnes() throws {
        let bass = try #require(state(.bass, at: 50))
        #expect(bass.arrival == 48)
        #expect(bass.before?.track.notes == DiscoSession.session.song(after: 3).tracks[.bass]?.notes)
        #expect(try #require(state(.bass, at: 64)).before == nil)
    }

    @Test func aRemovedTrackFadesOut() throws {
        var arrangement = Arrangement(always: DiscoSession.session.song)
        arrangement.change(to: Song(), at: 4)
        let leaving = try #require(TrackState(.piano, in: arrangement, at: Moment(beat: 4.5, isPlaying: true)))
        #expect(leaving.presence > 0.2 && leaving.presence < 0.6)
        #expect(TrackState(.piano, in: arrangement, at: Moment(beat: 12, isPlaying: true)) == nil)
    }
}

struct StageDirectorTests {
    private func direct(_ director: inout StageDirector, _ input: StageInput, from: Double, to: Double) {
        for step in stride(from: from, through: to, by: 0.034) {
            director.update(input, clock: Moment(beat: step, isPlaying: true), seconds: 1 / 60, size: [1280, 800])
        }
    }

    @Test func theFullSongFitsInAFrame() {
        var director = StageDirector(), input = StageInput()
        input.arrangement = Arrangement(always: DiscoSession.session.song)
        direct(&director, input, from: 0, to: 4)
        #expect(director.frame.glass.count == 7)
        #expect(director.frame.lines.count == 1)
        #expect(director.frame.shortNotes.count + director.frame.longNotes.count > 200)
        #expect(director.frame.longNotes.count == 12)
        #expect(!director.frame.sparks.isEmpty)
        #expect(director.frame.light.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
    }

    @Test func theOldSongFadesWhenAnotherStarts() {
        var director = StageDirector(), input = StageInput()
        input.arrangement = Arrangement(always: DiscoSession.session.song)
        direct(&director, input, from: 0, to: 1)
        input.arrangement = Arrangement(DiscoSession.session, from: 0, spacing: 16)
        input.isIdle = false
        input.take = 1
        direct(&director, input, from: -2, to: -1.8)
        #expect(director.frame.glass.count == 7)
        direct(&director, input, from: -1.8, to: 1)
        #expect(director.frame.glass.count == 2)
    }

    @Test func aMutedLaneDims() throws {
        var director = StageDirector(), input = StageInput()
        input.arrangement = Arrangement(always: DiscoSession.session.song)
        input.muted = [.lead]
        direct(&director, input, from: 0, to: 4)
        #expect(try #require(director.frame.lines.first).gain < 0.1)
    }

    /// Where a point of the standing or lying ring ends up in the picture, from the top left corner.
    private func seen(_ point: SIMD3<Float>, in director: StageDirector) -> SIMD2<Double> {
        let world = director.frame.uniforms.ring * point + SIMD3(0, director.frame.uniforms.lift.y, 0)
        let clip = director.frame.uniforms.viewProjection * SIMD4(world, 1)
        return [Double(clip.x / clip.w + 1) / 2 * 1280, Double(1 - clip.y / clip.w) / 2 * 800]
    }

    @Test func theRingStandsUpAroundTheWords() throws {
        var director = StageDirector(), input = StageInput()
        input.arrangement = Arrangement(always: DiscoSession.session.song)
        input.isCalm = true
        input.voice = { 0.5 }
        direct(&director, input, from: 0, to: 2)
        let lying = director.frame.glass.map(\.offset)
        input.attention = .voice
        direct(&director, input, from: 2, to: 6)
        #expect(director.frame.lines.count == 2)
        #expect(try #require(lying.min()) < 0 && director.frame.glass.allSatisfy { $0.offset + STAGE_RADIUS > 0.78 })

        // The words stay inside the circle that moves with the voice, and every ring stays in the picture.
        let words = StageLayout.words(in: CGSize(width: 1280, height: 800)), middle = seen(.zero, in: director), edge = seen([0.705, 0, 0], in: director)
        #expect(abs(words.midX - middle.x) < 4 && abs(words.midY - middle.y) < 4)
        #expect(hypot(words.width, words.height) / 2 < (edge.x - middle.x) * 1.18)
        #expect(words.width / 2 < edge.x - middle.x)
        for angle in stride(from: Float(0), to: 6.28, by: 0.1) {
            let point = seen([cos(angle), sin(angle), 0], in: director)
            #expect(point.x > 0 && point.x < 1280 && point.y > 0 && point.y < 800)
        }
    }

    /// All the way up and back, with every shape of window.
    @Test(arguments: [SIMD2<Double>(1280, 800), [2560, 1080], [800, 800]]) func theRingStaysOverTheWaterAndInThePicture(size: SIMD2<Double>) {
        var director = StageDirector(), input = StageInput(), lowest = Float.infinity, highest = Float(-1)
        input.arrangement = Arrangement(always: DiscoSession.session.song)
        for frame in 0..<480 {
            input.attention = (120..<300).contains(frame) ? .voice : .music
            director.update(input, clock: Moment(beat: Double(frame) * 0.034, isPlaying: true), seconds: 1 / 60, size: size)
            guard frame >= 120 else { continue }
            for angle in stride(from: Float(0), to: 6.28, by: 0.1) {
                let world = director.frame.uniforms.ring * SIMD3(cos(angle), sin(angle), 0) + director.frame.uniforms.lift
                let clip = director.frame.uniforms.viewProjection * SIMD4(world, 1)
                lowest = min(lowest, world.y)
                highest = max(highest, clip.y / clip.w)
            }
        }
        #expect(lowest > 0.1)
        #expect(highest < 0.92)
    }

    @Test func aLightRunsRoundTheTrackAnAgentWorksOn() throws {
        var director = StageDirector(), input = StageInput()
        input.arrangement = Arrangement(always: DiscoSession.session.song)
        input.attention = .agent(.bass)
        direct(&director, input, from: 0, to: 4)
        let comet = try #require(director.frame.lines.last), row = Int(comet.row) * Int(StagePathLength)
        #expect(director.frame.lines.count == 2)
        #expect(abs(comet.offset + STAGE_RADIUS - Lane.bass.look.radius) < 0.01)
        let light = director.frame.path[row..<(row + Int(StagePathLength))].map(\.light)
        #expect(try #require(light.max()) > 8 * light.sorted()[light.count / 2])
        input.attention = .music
        direct(&director, input, from: 4, to: 10)
        #expect(director.frame.lines.count == 1)
    }

    /// Plays the demo without its lead, hums the lead from beat 4 on, and lets the notes arrive at beat 20.
    private func hum(_ director: inout StageDirector, until end: Double, comesTrue: Bool = true, each: (Double, StageDirector) -> Void = { _, _ in }) {
        let song = DiscoSession.session.song, melody = song.tracks[.lead]!.notes, live = LiveHum(start: 4)
        var rest = song, input = StageInput(), heard = 0.0
        rest.tracks[.lead] = nil
        input.arrangement = Arrangement(always: rest)
        input.isIdle = false
        input.voice = { 0.5 }
        input.attention = .hum
        input.singer = StageInput.Singer(hum: live, lane: .lead, from: 4, middle: 70)
        for beat in stride(from: 0.0, through: end, by: 0.034) {
            while heard < min(beat - 4.1, Song.beats) {
                let note = melody.first { (heard + 4).truncatingRemainder(dividingBy: 16) >= $0.beat && (heard + 4).truncatingRemainder(dividingBy: 16) < $0.beat + $0.length }
                live.add(Hum.Reading(beat: heard, pitch: note.map { Double($0.pitch) - 24.2 }, loudness: note == nil ? -60 : -20))
                heard += 0.02
            }
            if beat > 19.5, input.arrangement.parts.allSatisfy({ $0.lane != .lead }), comesTrue { input.arrangement.change(to: song, at: 20) }
            if beat > 20 {
                input.attention = .music
                if !comesTrue { input.singer = nil }
            }
            director.update(input, clock: Moment(beat: beat, isPlaying: true), seconds: 1 / 60, size: [1280, 800])
            each(beat, director)
        }
    }

    private func light(_ director: StageDirector) -> [Float] { director.frame.path.prefix(Int(StagePathLength)).map(\.width) }

    @Test func aVoiceIsDrawnAsItIsSung() throws {
        var director = StageDirector()
        hum(&director, until: 12)
        let line = try #require(director.frame.lines.first)
        #expect(director.frame.lines.count == 1 && director.frame.glass.count == 7)
        #expect(line.color.y > 0.8)
        #expect(abs(line.offset + STAGE_RADIUS - Lane.lead.look.radius) < 0.001)
        // Beats 4 to 12 are sung, and that is the second quarter of the loop and the third.
        let light = light(director)
        #expect(light[270..<760].count { $0 > 0.3 } > 400)
        #expect(light[790...].allSatisfy { $0 == 0 } && light[..<240].allSatisfy { $0 == 0 })
        // It stays inside its glass, which has grown.
        let glass = try #require(director.frame.glass.first { Int($0.lane) == Lane.lead.rawValue })
        #expect(glass.halfHeight > 2 * Lane.lead.look.halfHeight)
        #expect(zip(director.frame.path, light).allSatisfy { $1 == 0 || abs($0.height) < glass.halfHeight })
    }

    @Test func aVoiceFadesAtThePitchItHas() throws {
        var director = StageDirector()
        hum(&director, until: 19.9)
        let path = Array(director.frame.path.prefix(Int(StagePathLength))), full = path.indices.filter { path[$0].width > 0.99 }
        let fading = path.indices.filter { path[$0].width > 0 && path[$0].width <= 0.99 }
        #expect(fading.count > 10)
        for index in fading {
            let near = try #require(full.min { abs($0 - index) < abs($1 - index) })
            #expect(abs(path[index].height - path[near].height) < 0.002, "\(index)")
        }
    }

    @Test func theVoiceSettlesOntoTheNotes() throws {
        var director = StageDirector(), before: [StagePathPoint] = [], largest = Float(0)
        hum(&director, until: 40) { beat, director in
            #expect(director.frame.lines.count == 1, "\(beat)")
            // Nothing jumps on the way from one to the other.
            let path = director.frame.path
            if beat > 20.1, before.count == path.count { largest = max(largest, zip(before, path).map { $1.width > 0.5 && $0.width > 0.5 ? abs($1.height - $0.height) : 0 }.max() ?? 0) }
            before = path
        }
        #expect(largest < 0.008)
        var plain = StageDirector(), input = StageInput()
        input.arrangement = Arrangement(always: DiscoSession.session.song)
        plain.update(input, clock: Moment(beat: 40, isPlaying: true), seconds: 1 / 60, size: [1280, 800])
        #expect(zip(plain.frame.path, director.frame.path).allSatisfy { abs($0.height - $1.height) < 1e-5 })
        #expect(try #require(director.frame.lines.first).color == Lane.lead.look.color)
    }

    @Test func aVoiceThatWasNoMelodyGoesOut() {
        var director = StageDirector()
        hum(&director, until: 26, comesTrue: false)
        #expect(director.frame.lines.isEmpty)
        #expect(director.frame.glass.count == 6)
    }

    /// The demo with somebody who sings D for two bars and A for two, with a breath at the end of each.
    private func singing(_ voice: Voice = .natural, on lane: Lane = .vocals) -> StageInput {
        let line = Hum(stride(from: 0.0, to: 16, by: 0.02).map { Hum.Reading(beat: $0, pitch: $0.truncatingRemainder(dividingBy: 4) > 3.4 ? nil : $0 < 8 ? 50 : 57, loudness: -20) })
        var song = DiscoSession.session.song, input = StageInput()
        song.tracks[lane] = Track(name: "Vocals", Vocal(take: "one", voice: voice))
        input.arrangement = Arrangement(always: song)
        (input.takes, input.isIdle) = (["one": line], false)
        return input
    }

    @Test func aRecordingIsDrawnAsItWasSung() throws {
        var director = StageDirector()
        direct(&director, singing(), from: 16, to: 20)
        #expect(director.frame.glass.count == 8 && director.frame.lines.count == 2)
        let line = try #require(director.frame.lines.first { $0.color == Lane.vocals.look.color }), row = Int(line.row) * Int(StagePathLength)
        let path = director.frame.path[row..<(row + Int(StagePathLength))].map(\.self), glass = try #require(director.frame.glass.last)
        #expect(line.offset + STAGE_RADIUS < Lane.lead.look.radius - Lane.lead.look.halfHeight * 0.5)
        #expect(path[100].height < path[700].height - 0.04 && path[100].width > 0.9 && path[250].width < 0.05)
        #expect(path.allSatisfy { $0.width == 0 || abs($0.height) < glass.halfHeight }, "\(path.map { abs($0.height) }.max()!), \(glass.halfHeight)")
        #expect(director.frame.light[(7 * Int(StageLightWidth))...].contains { $0.x > 0.05 })
    }

    @Test func aVoiceMayComeInBeforeTheLoop() throws {
        for start in [-0.5, 0] {
            var director = StageDirector(), input = singing()
            input.takes["one"] = Hum(stride(from: -0.5, to: 16.5, by: 0.02).map { Hum.Reading(beat: $0, pitch: $0 < start || $0 > 12 ? nil : 57, loudness: -20) })
            direct(&director, input, from: 16, to: 20)
            let line = try #require(director.frame.lines.first { $0.color == Lane.vocals.look.color }), row = Int(line.row) * Int(StagePathLength)
            // It begins with the first beat, and leaves nothing at the end of the timeline.
            #expect(director.frame.path[row].width > 0.5 && director.frame.path[row + 700].width > 0.9)
            #expect(director.frame.path[(row + 800)..<(row + Int(StagePathLength))].allSatisfy { $0.width == 0 })
        }
    }

    @Test(arguments: [0.0, 2.5]) func aLineIsDarkWhereItJumps(breath: Double) throws {
        // Somebody goes from D to A without taking a breath at the end, so the line is lit on both sides of where it jumps.
        var director = StageDirector(), input = singing()
        input.takes["one"] = Hum(stride(from: -0.5, to: 16.5, by: 0.02).map { Hum.Reading(beat: $0, pitch: (8..<8 + breath).contains($0) ? nil : $0 < 8 ? 50 : 57, loudness: -20) })
        direct(&director, input, from: 16, to: 20)
        let line = try #require(director.frame.lines.first { $0.color == Lane.vocals.look.color }), row = Int(line.row) * Int(StagePathLength), count = Int(StagePathLength)
        let path = director.frame.path[row..<(row + count)].map(\.self), jumps = path.indices.filter { abs(path[($0 + 1) % count].height - path[$0].height) > 0.02 }
        #expect(jumps.contains(count - 1) && jumps.count == (breath > 0 ? 2 : 1), "\(jumps)")
        for jump in jumps { #expect((jump - 1...jump + 2).allSatisfy { path[($0 + count) % count].light == 0 }, "\(jump)") }
    }

    @Test func anOpenVoiceKeepsClearOfItsControls() throws {
        var director = StageDirector(), input = singing()
        input.view = .timeline
        input.lanes = Lane.families
        direct(&director, input, from: 16, to: 20)
        func line() throws -> (low: Float, high: Float, glass: Float) {
            let line = try #require(director.frame.lines.first { $0.color == Lane.vocals.look.color }), row = Int(line.row) * Int(StagePathLength)
            let heights = director.frame.path[row..<(row + Int(StagePathLength))].filter { $0.width > 0.5 }.map(\.height)
            return (heights.min()!, heights.max()!, try #require(director.frame.glass.last).halfHeight)
        }
        let closed = try line()
        #expect(abs(closed.low + closed.high) < closed.glass * 0.4)
        input.open = StageInput.OpenTrack(lane: .vocals)
        direct(&director, input, from: 20, to: 24)
        let open = try line(), height = director.frame.glass.last!.halfHeight * 2
        #expect(height > closed.glass * 2.5)
        #expect(open.low > -open.glass + 0.1 * height && open.high < open.glass, "\(open)")
    }

    @Test func oneVoiceBecomesMany() throws {
        var director = StageDirector(), before: [Float] = [], largest = Float(0)
        direct(&director, singing(), from: 16, to: 18)
        for (voice, count) in [(Voice.choir, 6), (.harmony, 3), (.deep, 1), (.natural, 1)] {
            var input = singing(voice)
            for step in 0..<90 {
                input.arrangement = singing(voice).arrangement
                direct(&director, input, from: 18 + Double(step) * 0.034, to: 18 + Double(step) * 0.034)
                let first = try #require(director.frame.lines.first { $0.color == Lane.vocals.look.color }), row = Int(first.row) * Int(StagePathLength), now = director.frame.path[row..<(row + 200)].map(\.height)
                if !before.isEmpty { largest = max(largest, zip(before, now).map { abs($0 - $1) }.max()!) }
                before = now
            }
            #expect(director.frame.lines.count { $0.color == Lane.vocals.look.color } == count, "\(voice)")
        }
        #expect(largest < 0.012)
        #expect(abs(try #require(director.frame.lines.first { $0.color == Lane.vocals.look.color }).radius - Lane.lead.noteLook.radius) < 1e-4)
    }

    @Test func aBackingVoiceHasTheColourOfItsRing() throws {
        var director = StageDirector()
        direct(&director, singing(.harmony, on: .piano), from: 16, to: 20)
        #expect(director.frame.glass.count == 7 && director.frame.lines.count { $0.color == Lane.piano.look.color } == 3)
    }

    @Test func aRecordingFadesWithItsSong() {
        var director = StageDirector()
        direct(&director, singing(), from: 16, to: 20)
        var other = StageInput()
        (other.take, other.isIdle) = (1, false)
        direct(&director, other, from: 0, to: 0.2)
        #expect(director.frame.lines.contains { $0.color == Lane.vocals.look.color && $0.gain > 0.1 })
    }

    @Test func anEmptySongWaitsForAVoice() {
        var director = StageDirector()
        direct(&director, StageInput(), from: 0, to: 4)
        #expect(director.frame.glass.isEmpty)
        #expect(director.frame.lines.count == 1)
    }
}

struct TimelineTests {
    private static let size = CGSize(width: 1280, height: 800)
    private let song = DiscoSession.session.song

    /// Unrolls the demo while it plays, on a display with two pixels in a point.
    private func unroll(open lane: Lane? = nil, isCalm: Bool = false, seconds: Double = 4, size: CGSize = size, then: (inout StageInput) -> Void = { _ in }, each: (Double, StageDirector) -> Void = { _, _ in }) -> StageDirector {
        var director = StageDirector(), input = StageInput()
        input.arrangement = Arrangement(always: song)
        (input.isIdle, input.isCalm, input.scale) = (false, isCalm, 2)
        input.open = lane.map { StageInput.OpenTrack(lane: $0, rows: NoteRows(for: song.tracks[$0]!, on: $0)) }
        var beat = 3.0
        for frame in 0..<Int((1 + seconds) * 60) {
            if frame == 60 { input.view = .timeline }
            if frame == Int((1 + seconds / 2) * 60) { then(&input) }
            director.update(input, clock: Moment(beat: beat, isPlaying: true), seconds: 1 / 60, size: [size.width * 2, size.height * 2])
            each(beat, director)
            beat += Song.defaultTempo / 3600
        }
        return director
    }

    /// Where a point of a strip ends up in the window, `s` turns from the middle. The shaders bend it the same way.
    private func seen(_ s: Double, _ offset: Float, _ up: Float, in director: StageDirector, size: CGSize = size) -> CGPoint {
        let u = director.frame.uniforms, k = max(1 - Double(u.unroll), 1e-4) / Double(STAGE_RADIUS), angle = k * s * Double(u.length), h = sin(angle / 2), tilt = Double(u.unroll) * .pi / 2
        let across = Double(offset) - Double(up) * sin(tilt)
        let x = sin(angle) / k + sin(angle) * across, y = 2 * h * h / k - Double(STAGE_RADIUS * (1 - u.unroll)) - cos(angle) * across
        let clip = u.viewProjection * SIMD4(u.ring * SIMD3(Float(x), Float(y), up * Float(cos(tilt))) + u.lift, 1)
        return CGPoint(x: Double(clip.x / clip.w + 1) / 2 * size.width, y: Double(1 - clip.y / clip.w) / 2 * size.height)
    }

    private func isNear(_ a: CGFloat, _ b: CGFloat, by distance: CGFloat = 0.6) -> Bool { abs(a - b) < distance }

    /// The controls are laid over the picture, so both have to agree about every lane and every beat.
    @Test(arguments: [CGSize(width: 1280, height: 800), CGSize(width: 1720, height: 900), CGSize(width: 700, height: 500)])
    func theLanesAreWhereTheControlsExpectThem(size: CGSize) throws {
        let director = unroll(size: size), layout = TimelineLayout(in: size, shares: TimelineLayout.shares(open: nil))
        #expect(director.frame.uniforms.unroll > 0.999)
        for glass in director.frame.glass {
            let lane = layout.lane(Lane.families[Int(glass.lane)])
            let left = seen(-0.5, glass.offset, 0, in: director, size: size), right = seen(0.5, glass.offset, 0, in: director, size: size), top = seen(0, glass.offset, glass.halfHeight, in: director, size: size)
            #expect(isNear(left.x, lane.minX) && isNear(right.x, lane.maxX) && isNear(left.y, lane.midY) && isNear(right.y, lane.midY))
            #expect(isNear(top.y, lane.midY - lane.height * 0.4))
        }
        let kick = try #require(director.frame.shortNotes.first { $0.color == Lane.drums.look.color && $0.radius > 0.012 })
        #expect(DiscoSession.session.song.tracks[.drums]!.notes.contains { $0.drum == .kick && isNear(layout.x(of: $0.beat + $0.length / 2), seen(Double(kick.position), 0, 0, in: director, size: size).x) })
    }

    @Test func theNeedleMovesAndTheNotesStay() {
        let layout = TimelineLayout(in: Self.size, shares: TimelineLayout.shares(open: nil))
        var places: Set<Int> = [], needles: [CGFloat] = []
        _ = unroll(seconds: 9, each: { beat, director in
            guard director.frame.uniforms.unroll > 0.9995 else { return }
            let bass = director.frame.longNotes.first { $0.color == Lane.chords.look.color }
            places.insert(Int((seen(Double(bass?.position ?? 0), 0, 0, in: director).x).rounded()))
            needles.append(CGFloat(director.frame.needle.x) / 2)
            #expect(isNear(needles.last!, layout.x(of: beat.truncatingRemainder(dividingBy: 16))))
        })
        #expect(places.count <= 2)
        #expect(needles.max()! - needles.min()! > layout.frame.width * 0.9)
    }

    /// It is one movement. Nothing jumps on the way, and nothing leaves the picture.
    @Test func theRingUnrollsWithoutAJump() {
        var last: [CGPoint] = [], fastest = 0.0, end = 0.0
        for isBack in [false, true] {
            _ = unroll(seconds: 6, then: { if isBack { $0.view = .ring } }, each: { _, director in
                let offsets = director.frame.glass.map(\.offset), needle = Double(director.frame.uniforms.needle)
                let points = [offsets.min()!, offsets.max()!].flatMap { offset in [-0.12, 0, 0.12].map { seen(needle + $0, offset, 0, in: director) } }
                if director.frame.uniforms.unroll > 0.001, !last.isEmpty {
                    let moved = zip(points, last).map { hypot($0.x - $1.x, $0.y - $1.y) }.max()!
                    if needle > -0.45 { (fastest, end) = (max(fastest, moved), moved) }
                    #expect(points.allSatisfy { $0.y > 0 && $0.y < 800 })
                }
                last = points
            })
        }
        #expect(fastest < 40)
        #expect(end < 6)
    }

    /// While they are thinner than a pixel, the gaps between the strips would be rows of dots. The ring and the timeline stay sharp.
    @Test func theGlassIsOnlySoftOnTheWay() {
        var sharp = 0, softest: Float = 0
        _ = unroll(seconds: 8, then: { $0.view = .ring }, each: { _, director in
            let uniforms = director.frame.uniforms, pixel = Float(Camera.opening / (Self.size.height * 2))
            if uniforms.unroll < 0.004 || uniforms.unroll > 0.996 {
                #expect(uniforms.soft == 0)
                sharp += 1
            } else if uniforms.unroll > 0.12, uniforms.unroll < 0.88 {
                #expect(uniforms.soft > pixel)
            }
            softest = max(softest, uniforms.soft / pixel)
        })
        #expect(sharp > 60)
        #expect(softest < 1.6)
    }

    @Test(arguments: [CGSize(width: 1280, height: 800), CGSize(width: 1000, height: 700), CGSize(width: 1920, height: 1080)])
    func theStripsStayInThePictureOnTheWay(size: CGSize) {
        _ = unroll(seconds: 6, size: size, then: { $0.view = .ring }, each: { _, director in
            guard director.frame.uniforms.unroll > 0.02, let lowest = director.frame.glass.map(\.offset).max() else { return }
            for s in stride(from: -0.5, through: 0.5, by: 0.05) {
                let point = seen(s, lowest, 0, in: director, size: size)
                #expect(point.x > 0 && point.x < size.width && point.y > 0 && point.y < size.height)
            }
        })
    }

    @Test func aNoteInAnOpenTrackSitsOnItsRow() throws {
        for lane in [Lane.piano, .drums, .lead] {
            let track = song.tracks[lane]!, rows = NoteRows(for: track, on: lane), director = unroll(open: lane)
            let layout = TimelineLayout(in: Self.size, shares: TimelineLayout.shares(open: lane)), shown = (director.frame.shortNotes + director.frame.longNotes).filter { $0.color == lane.look.color }
            #expect(shown.count >= track.notes.count)
            for note in track.notes {
                let x = layout.x(of: note.beat + note.length / 2), y = layout.y(ofRow: Double(rows.row(of: note)), rows.span, in: lane)
                #expect(shown.contains { let at = seen(Double($0.position), $0.offset, $0.row, in: director); return isNear(at.x, x) && isNear(at.y, y) })
            }
            #expect(shown.allSatisfy { Double($0.radius) * 2 < Double(layout.rowHeight(rows.span, in: lane)) * 2.03 / 800 })
        }
    }

    /// Notes can be edited before the needle has come by for the first time, so an open track shows all of them.
    @Test(arguments: [nil, Lane.bass]) func anOpenTrackShowsWhatIsYetToBeWritten(lane: Lane?) {
        var arrangement = Arrangement(tempo: song.tempo)
        arrangement.change(to: DiscoSession.session.song(after: 3), at: 0)
        arrangement.change(to: song, at: 12)
        let director = unroll(open: lane, then: { [arrangement] in $0.arrangement = arrangement })
        let bass = (director.frame.shortNotes + director.frame.longNotes).filter { $0.color == Lane.bass.look.color }, new = bass.filter { $0.written > 0 }, old = bass.filter { $0.written < 0 }
        #expect(new.count >= song.tracks[.bass]!.notes.count && !old.isEmpty)
        #expect(new.allSatisfy { lane == nil ? $0.written < 1 : $0.written > 100 && $0.strength > 0.9 })
        #expect(old.allSatisfy { lane == nil ? $0.strength > 0.9 : $0.strength < 0.01 })
    }

    @Test func rowsHaveRoomForEveryNote() {
        let bass = song.tracks[.bass]!, rows = NoteRows(for: bass, on: .bass)
        #expect(rows.range.count == 25 && bass.notes.allSatisfy { rows.range.contains($0.pitch) })
        let high = rows.moved(bass.notes[0], to: rows.range.upperBound + 3), more = rows.holding(bass.notes + [high])
        #expect(more.range.contains(high.pitch) && more.range.lowerBound <= rows.range.lowerBound)
        #expect(rows.holding(bass.notes) == rows)
        let kit = NoteRows(for: song.tracks[.drums]!, on: .drums), hat = kit.note(on: 6, at: 1, length: 1)
        #expect(kit.range.count == Drum.allCases.count && hat.drum == .hat && hat.length == Drum.hat.length && !kit.hasLengths)
        #expect(kit.moved(hat, to: 0).drum == .kick)
        #expect(Lane.allCases.map { TimelineLayout.shares(open: $0).reduce(0, +) }.allSatisfy { abs($0 - 1) < 1e-9 })
        #expect(TimelineLayout.shares(of: Lane.allCases, open: .bass).min()! > 0.025 && TimelineLayout.shares(of: Lane.families, open: .bass).max() == 0.56)
        #expect(TimelineLayout.shares()[Lane.vocals.place] == 0 && Lane.families.allSatisfy { TimelineLayout.shares(of: Lane.families)[$0.place] == 1 / 8 })
    }

    @Test func anEditIsNotWrittenAnew() throws {
        var arrangement = Arrangement(always: song), track = song.tracks[.bass]!
        track.notes[0].pitch += 2
        arrangement.change(.bass, to: track, at: 5, isEdit: true)
        let bass = try #require(TrackState(.bass, in: arrangement, at: Moment(beat: 5.5, isPlaying: true)))
        #expect(bass.arrival == -.infinity && bass.before == nil && bass.track.notes == track.notes)
        #expect(arrangement.parts.count == 8)
    }
}

struct WallTests {
    private static let crooked: Corners = {
        var corners = Corners.full
        corners = corners.moving(.topLeft, to: [0.2, 0.1]).moving(.topRight, to: [0.9, 0.25]).moving(.bottomRight, to: [0.95, 0.8])
        return corners.moving(.bottomLeft, to: [0.1, 0.95])
    }()

    private func place(_ corners: Corners, _ point: SIMD2<Double>) -> SIMD2<Double> {
        let at = corners.toView * SIMD3(point, 1)
        return [at.x / at.z, at.y / at.z]
    }

    private func isNear(_ a: SIMD2<Double>, _ b: SIMD2<Double>, by distance: Double = 1e-6) -> Bool { abs(a.x - b.x) < distance && abs(a.y - b.y) < distance }

    @Test(arguments: [Corners.full, crooked]) func thePictureHangsByItsCorners(corners: Corners) {
        let ends: [Corners.Name: SIMD2<Double>] = [.topLeft: [0, 0], .topRight: [1, 0], .bottomRight: [1, 1], .bottomLeft: [0, 1]]
        for (name, end) in ends { #expect(isNear(place(corners, end), corners[name])) }
        // Straight lines stay straight, so the middle is where the diagonals meet.
        let middle = place(corners, [0.5, 0.5]), one = corners.bottomRight - corners.topLeft, to = middle - corners.topLeft
        #expect(abs(one.x * to.y - one.y * to.x) < 1e-9)
        let back = corners.toView.inverse * SIMD3(middle, 1)
        #expect(isNear([back.x / back.z, back.y / back.z], [0.5, 0.5]))
    }

    @Test func aCornerGoesAsFarAsItCan() {
        #expect(Corners.full.moving(.topLeft, to: [-3, 0.2]).topLeft == [0, 0.2])
        // Dragged across the picture it stops before the picture folds over, and close to where that would be.
        let folded = Corners.full.moving(.topLeft, to: [0.9, 0.9])
        #expect(folded.isSound && folded.topLeft.x > 0.45 && folded.topLeft.x < 0.5)
        #expect(folded.moving(.topLeft, to: [0, 0]) == .full)
        var corners = Self.crooked
        for (index, name) in (Corners.Name.allCases + Corners.Name.allCases).enumerated() {
            corners = corners.moving(name, to: [0.5, Double(index) / 7])
            #expect(corners.isSound)
        }
    }

    @Test func theRingStaysRoundInANarrowerPicture() {
        let screen = CGSize(width: 1920, height: 1080), half = Corners(CGRect(x: 0.25, y: 0, width: 0.5, height: 1))
        #expect(Corners.full.size(on: screen) == screen)
        #expect(half.size(on: screen) == CGSize(width: 960, height: 1080))
        #expect(half.within(CGRect(x: 0, y: 0, width: 0.5, height: 0.5)) == Corners(CGRect(x: 0.125, y: 0, width: 0.25, height: 0.5)))
    }

    /// Where the middle of the ring is in the view, and how far it reaches to the right of it.
    private func ring(in director: StageDirector) -> (middle: SIMD2<Double>, right: SIMD2<Double>) {
        let u = director.frame.uniforms, back = director.frame.toPicture
        func seen(_ x: Float) -> SIMD2<Double> {
            let clip = u.viewProjection * SIMD4(u.ring * SIMD3(x, 0, 0) + u.lift, 1)
            let picture = SIMD2(Double(clip.x / clip.w + 1) / 2, Double(1 - clip.y / clip.w) / 2), turn = { (v: SIMD3<Float>) in SIMD3<Double>(v) }
            let view = simd_double3x3(turn(back.columns.0), turn(back.columns.1), turn(back.columns.2)).inverse * SIMD3(picture, 1)
            return [view.x / view.z, view.y / view.z]
        }
        return (seen(0), seen(STAGE_RADIUS))
    }

    private func play(_ input: inout StageInput, _ director: inout StageDirector, seconds: Double, each: (StageDirector) -> Void = { _ in }) {
        for _ in 0..<Int(seconds * 60) {
            director.update(input, clock: Moment(beat: 3, isPlaying: true), seconds: 1 / 60, size: [2560, 1600])
            each(director)
        }
    }

    @Test func thePictureMovesToTheWallAndBackWithoutAJump() {
        var input = StageInput(), director = StageDirector(), last: SIMD2<Double>?, fastest = 0.0
        input.arrangement = Arrangement(always: DiscoSession.session.song)
        input.motion = 0
        play(&input, &director, seconds: 6)
        let before = ring(in: director)
        #expect(director.frame.toPicture.columns.0 == [1, 0, 0] && director.frame.feather == 0 && director.frame.room == 0)
        let wall = Corners(CGRect(x: 0.26, y: 0.12, width: 0.48, height: 0.43))
        for goal in [wall, nil] {
            (input.wall, input.hasRoom) = (goal, true)
            play(&input, &director, seconds: 4) { director in
                let middle = ring(in: director).middle
                if let last { fastest = max(fastest, abs(middle.x - last.x), abs(middle.y - last.y)) }
                last = middle
            }
            guard goal != nil else { continue }
            let there = ring(in: director)
            #expect(isNear(there.middle, [0.5, 0.34], by: 0.05) && there.right.x < wall.topRight.x)
            #expect(director.frame.room == 1 && abs(director.frame.feather - 0.16) < 1e-6)
        }
        #expect(fastest < 0.012)
        #expect(isNear(ring(in: director).middle, before.middle, by: 1e-3) && director.frame.toPicture.columns.0 == [1, 0, 0])
    }

    /// The projector shows it on the wall from the start.
    @Test func aPictureThatStartsOnTheWallIsThereAtOnce() {
        var input = StageInput(), director = StageDirector()
        input.wall = Self.crooked
        input.brightness = 0.5
        play(&input, &director, seconds: 1 / 60)
        #expect(abs(director.frame.feather - 0.16) < 1e-6 && director.frame.room == 0)
        play(&input, &director, seconds: 4)
        #expect(abs(director.frame.exposure - 0.5) < 0.01)
    }

    @Test(arguments: [CGSize(width: 1920, height: 1080), CGSize(width: 1280, height: 800), CGSize(width: 1000, height: 1000)])
    func onAWallTheWordsStillFitInTheRing(size: CGSize) {
        var input = StageInput(), director = StageDirector()
        input.arrangement = Arrangement(always: DiscoSession.session.song)
        (input.wall, input.attention, input.motion) = (.full, .voice, 0)
        for _ in 0..<360 { director.update(input, clock: Moment(beat: 3, isPlaying: true), seconds: 1 / 60, size: [size.width, size.height]) }
        let ring = ring(in: director), words = StageLayout.words(in: size, onWall: true)
        #expect(isNear([words.midX / size.width, words.midY / size.height], ring.middle, by: 0.01))
        #expect(words.maxX / size.width < ring.right.x && words.maxX / size.width > ring.middle.x + (ring.right.x - ring.middle.x) * 0.5)
    }
}

@Suite(.enabled(if: MTLCreateSystemDefaultDevice()?.supportsFamily(.metal4) == true)) struct StageRendererTests {
    private static let width = 640, height = 400

    /// Draws the full song, and hands over the pixels from the top left.
    private func draw(_ change: (inout StageInput) -> Void = { _ in }) throws -> [SIMD4<Float16>] {
        let device = try #require(MTLCreateSystemDefaultDevice()), renderer = try StageRenderer(device: device), (width, height) = (Self.width, Self.height)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: StageRenderer.pixelFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        let texture = try #require(device.makeTexture(descriptor: descriptor)), set = try device.makeResidencySet(descriptor: MTLResidencySetDescriptor())
        set.addAllocation(texture)
        set.commit()
        renderer.use(set)

        var director = StageDirector(), input = StageInput()
        input.arrangement = Arrangement(always: DiscoSession.session.song)
        change(&input)
        for _ in 0..<120 { director.update(input, clock: Moment(beat: 0, isPlaying: true), seconds: 1 / 60, size: [Double(width), Double(height)]) }
        for _ in 0..<5 { renderer.draw(director.frame, to: texture) }
        renderer.finishDrawing()

        var pixels = [SIMD4<Float16>](repeating: .zero, count: width * height)
        pixels.withUnsafeMutableBytes { texture.getBytes($0.baseAddress!, bytesPerRow: width * 8, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0) }
        #expect(pixels.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        return pixels
    }

    /// There is light in the middle of the picture and none in its corners.
    @Test func aFrameHasARingInIt() throws {
        let pixels = try draw()
        #expect(pixels.contains { $0.x > 0.8 })
        #expect(pixels[0].x < 0.02 && pixels[Self.width - 1].x < 0.02)
    }

    /// A projector shows nothing at all next to the picture, and the room in the window has a wall there.
    @Test(arguments: [false, true]) func thePictureHangsOnTheWall(hasRoom: Bool) throws {
        let pixels = try draw { ($0.wall, $0.hasRoom) = (Corners(CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)), hasRoom) }
        let places = pixels.indices.map { (x: $0 % Self.width, y: $0 / Self.width, light: pixels[$0].x) }
        #expect(places.contains { $0.x > Self.width / 2 && $0.y > Self.height / 2 && $0.light > 0.8 })
        let around = places.filter { $0.x < Self.width / 2 - 1 || $0.y < Self.height / 2 - 1 }.map { Double($0.light) }, usual = around.reduce(0, +) / Double(around.count)
        #expect(hasRoom ? usual > 0.004 && usual < 0.05 : abs(usual) < 0.0002)
        #expect(around.max()! < (hasRoom ? 0.12 : 0.001))
    }
}
