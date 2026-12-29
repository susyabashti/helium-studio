import CoreGraphics
import Foundation
import HeliumSong
@testable import HeliumStage
import HeliumStageTypes
import Metal
import Testing
import simd

private let others = Look.allCases.filter { $0 != .ring }

/// Somebody who looks at the demo, and goes to and fro between the look and the timeline.
private struct Visitor {
    var director = StageDirector(), input = StageInput(), beat = 0.0

    init(_ look: Look, isCalm: Bool = false) {
        input.arrangement = Arrangement(always: DiscoSession.session.song)
        (input.isIdle, input.look, input.isCalm) = (false, look, isCalm)
        stay(seconds: 1)
    }

    mutating func stay(seconds: Double, size: SIMD2<Double> = [1280, 800], rate: Double = 60, _ each: (StageFrame) -> Void = { _ in }) {
        for _ in 0..<Int((seconds * rate).rounded()) {
            director.update(input, clock: Moment(beat: beat, isPlaying: true), seconds: 1 / rate, size: size)
            beat += Song.defaultTempo / 60 / rate
            each(director.frame)
        }
    }

    mutating func go(to view: StageInput.View, seconds: Double = 2, _ each: (StageFrame) -> Void = { _ in }) {
        input.view = view
        stay(seconds: seconds, each)
    }

    /// The song is wide open.
    mutating func openSong() {
        let form = DiscoSession.session.form
        input.sheet = SongSheet(form, window: { SongSheet.Window(start: 0, span: 64) })
    }

    mutating func openSound() {
        let shape = (0..<Portrait.moments).map { Float(exp(-Double($0) / 60)) }
        let portrait = Portrait(shape: shape, brightness: shape, seconds: 1.4, isHeld: false, attack: 0.01, width: 0.4, octaves: [])
        input.sound = SoundSketch(id: UUID(), portrait: portrait, frame: CGRect(x: 300, y: 200, width: 680, height: 300))
    }
}

extension StageFrame {
    /// The ring itself is in the picture, and not only the lanes that it lies in once it is straight.
    fileprivate var hasRing: Bool { layers.contains { layer in if case .ring = layer.picture { layer.share > 0 && uniforms.unroll < 0.999 } else { false } } }
    fileprivate var hasLanes: Bool { layers.contains { layer in if case .ring = layer.picture { true } else { false } } }
}

struct PassageTests {
    /// The ring unrolls into the timeline, and has no place on the way there from another look.
    @Test(arguments: others, [false, true]) func theRingStaysOutOfTheOtherLooks(look: Look, isCalm: Bool) {
        var visitor = Visitor(look, isCalm: isCalm), seen = 0
        func watch(_ frame: StageFrame) {
            #expect(!frame.hasRing)
            if frame.passage != nil {
                #expect(frame.layers.map(\.look) == [look, .ring])
                seen += 1
            }
        }
        visitor.go(to: .timeline, watch)
        #expect(visitor.director.frame.layers.map(\.look) == [.ring] && visitor.director.frame.passage == nil)
        visitor.go(to: .ring, watch)
        #expect(visitor.director.frame.layers.map(\.look) == [look] && visitor.director.frame.passage == nil)
        // With less motion asked for, one picture dissolves into the other instead.
        #expect(isCalm ? seen == 0 : seen > 100)
    }

    @Test func theRingStillUnrolls() {
        var visitor = Visitor(.ring), seen = 0
        for view in [StageInput.View.timeline, .ring] {
            visitor.go(to: view) { frame in
                #expect(frame.passage == nil && frame.layers.map(\.look) == [.ring])
                if frame.uniforms.unroll > 0.01, frame.uniforms.unroll < 0.99 { seen += 1 }
            }
        }
        #expect(seen > 60)
    }

    /// It is one movement, as long there as back, and whoever turns round halfway goes back the same way.
    @Test func whoeverIsOnTheWayCanTurnRound() {
        var visitor = Visitor(.orb), last: Float = 0, farthest: Float = 0, pictures = 0
        func watch(_ frame: StageFrame) {
            // Before the first picture of it somebody is still at the end where it began.
            let way = frame.passage?.way ?? last.rounded()
            #expect(abs(way - last) < 0.04)
            (last, farthest, pictures) = (way, max(farthest, way), pictures + (frame.passage == nil ? 0 : 1))
        }
        visitor.go(to: .timeline, watch)
        #expect(last == 1)
        let there = pictures
        #expect(there > 54 && there < 90)
        visitor.go(to: .ring, watch)
        #expect(last == 0 && abs(pictures - 2 * there) <= 2)

        farthest = 0
        visitor.go(to: .timeline, seconds: 0.5, watch)
        visitor.go(to: .ring, watch)
        #expect(last == 0 && farthest > 0.2 && farthest < 0.7)
        #expect(visitor.director.frame.layers.map(\.look) == [.orb])
    }

    @Test func withLessMotionOnePictureDissolvesIntoTheOther() {
        var visitor = Visitor(.cell, isCalm: true), last = 0.0
        for view in [StageInput.View.timeline, .ring] {
            visitor.go(to: view) { frame in
                let share = frame.layers.last { $0.look == .ring }?.share ?? 0
                #expect(abs(share - last) < 0.08)
                last = share
            }
            #expect(last == (view == .timeline ? 1 : 0))
        }
    }

    /// Nobody saw sixteen beats before, so there is nothing that would have to open up into the whole song.
    @Test func theWholeSongIsThereAtOnce() {
        var visitor = Visitor(.bloom), seen = 0
        visitor.openSong()
        visitor.go(to: .timeline) { frame in
            #expect(!frame.hasLanes)
            if frame.passage != nil { seen += 1 }
        }
        #expect(seen > 50 && visitor.director.frame.layers.count == 1)
        visitor.input.sheet = nil
        visitor.go(to: .ring) { #expect(!$0.hasRing) }
        #expect(visitor.director.frame.layers.map(\.look) == [.bloom])
    }

    /// A page of the timeline can end while the whole song makes way for the ring, or just as the ring rolls up again.
    @Test(arguments: [true, false], [15.0, 15.4, 15.9]) func theNeedleStaysOnTheTracks(isSong: Bool, leaves: Double) {
        let lanes = TimelineLayout(in: CGSize(width: 1280, height: 800), shares: TimelineLayout.shares()).frame
        var visitor = Visitor(.ring), seen = 0
        if isSong { visitor.openSong() }
        visitor.go(to: .timeline, seconds: (leaves - visitor.beat) * 60 / Song.defaultTempo)
        visitor.input.sheet = nil
        visitor.go(to: .ring) { frame in
            guard frame.needle.light > 0.01 else { return }
            seen += 1
            #expect(CGFloat(frame.needle.x) > lanes.minX - 1 && CGFloat(frame.needle.x) < lanes.maxX + 1)
        }
        #expect(seen > 3)
    }

    /// There are never more than two pictures at a time.
    @Test func aSoundWaitsForWhoeverIsOnTheWay() {
        var visitor = Visitor(.dream), before = 0, since = 0
        visitor.go(to: .timeline, seconds: 0.3)
        #expect(visitor.director.frame.passage != nil)
        visitor.openSound()
        visitor.go(to: .ring) { frame in
            #expect(frame.layers.count <= 2 && !frame.hasRing)
            if frame.passage != nil { before += 1 } else { since += 1 }
        }
        // That doesn't take long.
        #expect(before > 5 && before < 30 && since > 80)
        #expect(visitor.director.frame.layers.count == 1)
        // What lies below the sound has gone to its place in the meantime, and nobody saw it.
        visitor.input.sound = nil
        visitor.go(to: .timeline) { #expect($0.passage == nil && !$0.hasRing) }
        #expect(visitor.director.frame.layers.map(\.look) == [.ring] && visitor.director.frame.uniforms.unroll > 0.999)
    }

    /// The looks go to where the controls expect the lanes.
    @Test(arguments: [LookNumber(.bloom), LookNumber(.cell)]) func theWayLeadsToTheLanes(number: LookNumber) throws {
        var visitor = Visitor(number.look)
        visitor.go(to: .timeline, seconds: 0.5)
        let passage = try #require(visitor.director.frame.passage), layout = TimelineLayout(in: CGSize(width: 1280, height: 800), shares: TimelineLayout.shares(open: nil))
        let lanes = withUnsafeBytes(of: passage.lanes) { Array($0.bindMemory(to: SIMD4<Float>.self).prefix(Int(passage.laneCount))) }
        let middles = Lane.families.map(layout.lane).filter { $0.height > 1 }.map { Float($0.midY) }.sorted()
        #expect(lanes.count == middles.count && zip(lanes, middles).allSatisfy { abs($0.x - $1) < 0.5 })
        #expect(abs(passage.lanesMiddle.x - Float(layout.frame.midX)) < 0.5 && abs(passage.lanesReach.x - Float(layout.frame.width / 2)) < 0.5)
    }

    struct LookNumber: CustomTestStringConvertible {
        var look: Look
        init(_ look: Look) { self.look = look }
        var testDescription: String { look.name }
    }
}

@Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil)) struct PassagePictureTests {
    private static let width = 640, height = 400

    /// Draws the pictures of a look, and looks at them.
    private struct Canvas {
        let renderer: StageRenderer, texture: any MTLTexture

        init(_ look: Look) throws {
            let device = try #require(MTLCreateSystemDefaultDevice())
            renderer = try StageRenderer(device: device)
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: StageRenderer.pixelFormat, width: width, height: height, mipmapped: false)
            descriptor.usage = .renderTarget
            descriptor.storageMode = .shared
            texture = try #require(device.makeTexture(descriptor: descriptor))
            renderer.use(texture)
            try renderer.prepare(look)
        }

        func draw(_ frame: StageFrame) -> [SIMD4<Float16>] {
            renderer.draw(frame, to: texture)
            renderer.finishDrawing()
            var pixels = [SIMD4<Float16>](repeating: .zero, count: width * height)
            pixels.withUnsafeMutableBytes { texture.getBytes($0.baseAddress!, bytesPerRow: width * 8, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0) }
            return pixels
        }
    }

    /// The tracks lie in the opening of the disc. A ring of cells that is born there begins at its rim.
    @Test func nothingShinesInTheOpeningOfTheDream() throws {
        let canvas = try Canvas(.dream), size = SIMD2(Double(Self.width), Double(Self.height))
        var visitor = Visitor(.dream), brightest: Float16 = 0, pictures = 0
        visitor.stay(seconds: (13 - visitor.beat) * 60 / Song.defaultTempo, size: size)
        visitor.input.view = .timeline
        visitor.stay(seconds: 0.75, size: size, rate: 120) { frame in
            guard let passage = frame.passage, passage.way > 0.4 else { return }
            var disc = frame
            (disc.passage, disc.layers) = (nil, [frame.layers[0]])
            let pixels = canvas.draw(disc), reach = Self.height / 8
            for y in -reach...reach {
                for x in -reach...reach where x * x + y * y < reach * reach {
                    let light = pixels[(Self.height / 2 + y) * Self.width + Self.width / 2 + x]
                    brightest = max(brightest, light.x, light.y, light.z)
                }
            }
            pictures += 1
        }
        #expect(pictures > 20)
        #expect(brightest < 0.15, "Something as bright as \(brightest) is in the way of the tracks.")
    }

    /// At both of its ends, the way shows just what there is to see without it. Otherwise something would jump there.
    @Test(arguments: others) func aWayBeginsAndEndsWithoutAJump(look: Look) throws {
        let canvas = try Canvas(look), size = SIMD2(Double(Self.width), Double(Self.height)), layout = TimelineLayout(in: CGSize(width: size.x, height: size.y), shares: TimelineLayout.shares())
        var visitor = Visitor(look)
        visitor.input.view = .timeline
        for end in [0, 1] {
            visitor.stay(seconds: end == 0 ? 0.1 : 0.8, size: size)
            var frame = visitor.director.frame
            try #require(frame.passage != nil)
            frame.passage = StagePassage(frame.layers[0], way: Double(end), layout: layout, size: size)
            let way = canvas.draw(frame)
            frame.passage = nil
            frame.layers = [frame.layers[end]]
            let still = canvas.draw(frame)
            #expect(still.contains { max($0.x, $0.y, $0.z) > 0.3 })
            let most = zip(way, still).map { max(abs($0.x - $1.x), abs($0.y - $1.y), abs($0.z - $1.z)) }.max()!
            #expect(most < 0.02, "At \(end) the two pictures differ by \(most).")
        }
    }
}
