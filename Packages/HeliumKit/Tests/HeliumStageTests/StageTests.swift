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
        TrackState(lane, in: session.parts, at: Moment(beat: beat, isPlaying: true))
    }

    @Test func aLaneIsEmptyUntilItsStep() {
        #expect(state(.bass, at: 31) == nil)
        #expect(state(.bass, at: 40) != nil)
    }

    @Test func anotherInstrumentKeepsTheNotes() throws {
        let organ = try #require(state(.chords, at: 20))
        #expect(organ.arrival == 0)
        #expect(organ.previous == nil)
        #expect(abs(try #require(organ.turning) - 4 * 60 / Song.defaultTempo) < 0.001)
        #expect(try #require(state(.chords, at: 10)).turning == nil)
    }

    @Test func turningATrackDownLeavesItsPictureAlone() throws {
        var arrangement = Arrangement(always: DiscoSession.session.song), quieter = DiscoSession.session.song
        quieter.apply(.level(.chords, -6))
        arrangement.change(to: quieter, at: 4)
        let chords = try #require(TrackState(.chords, in: arrangement.parts, at: Moment(beat: 5, isPlaying: true)))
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
        #expect(bass.previous == DiscoSession.session.song(after: 3).tracks[.bass]?.notes)
        #expect(try #require(state(.bass, at: 64)).previous == nil)
    }

    @Test func aRemovedTrackFadesOut() throws {
        var arrangement = Arrangement(always: DiscoSession.session.song)
        arrangement.change(to: Song(), at: 4)
        let leaving = try #require(TrackState(.piano, in: arrangement.parts, at: Moment(beat: 4.5, isPlaying: true)))
        #expect(leaving.presence > 0.2 && leaving.presence < 0.6)
        #expect(TrackState(.piano, in: arrangement.parts, at: Moment(beat: 12, isPlaying: true)) == nil)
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

    @Test func anEmptySongWaitsForAVoice() {
        var director = StageDirector()
        direct(&director, StageInput(), from: 0, to: 4)
        #expect(director.frame.glass.isEmpty)
        #expect(director.frame.lines.count == 1)
    }
}

struct StageRendererTests {
    /// Draws the full song, and checks that there is light in the middle of the picture and none in its corners.
    @Test(.enabled(if: MTLCreateSystemDefaultDevice()?.supportsFamily(.metal4) == true)) func aFrameHasARingInIt() throws {
        let device = try #require(MTLCreateSystemDefaultDevice()), renderer = try StageRenderer(device: device)
        let width = 640, height = 400
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: StageRenderer.pixelFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        let texture = try #require(device.makeTexture(descriptor: descriptor)), set = try device.makeResidencySet(descriptor: MTLResidencySetDescriptor())
        set.addAllocation(texture)
        set.commit()
        renderer.use(set)

        var director = StageDirector(), input = StageInput()
        input.arrangement = Arrangement(always: DiscoSession.session.song)
        for _ in 0..<120 { director.update(input, clock: Moment(beat: 0, isPlaying: true), seconds: 1 / 60, size: [Double(width), Double(height)]) }
        for _ in 0..<5 { renderer.draw(director.frame, to: texture) }
        renderer.finishDrawing()

        var pixels = [SIMD4<Float16>](repeating: .zero, count: width * height)
        pixels.withUnsafeMutableBytes { texture.getBytes($0.baseAddress!, bytesPerRow: width * 8, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0) }
        #expect(pixels.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        #expect(pixels.contains { $0.x > 0.8 })
        #expect(pixels[0].x < 0.02 && pixels[width - 1].x < 0.02)
    }
}
