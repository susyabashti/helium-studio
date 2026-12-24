import HeliumSong
@testable import HeliumStage
import Metal
import Testing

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
