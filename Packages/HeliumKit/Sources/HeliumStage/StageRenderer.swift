import HeliumSong
import HeliumStageTypes
import Metal
import QuartzCore
import Synchronization
import os
import simd

public enum StageError: LocalizedError {
    case needsMetal4
    case missing(String)

    public var errorDescription: String? {
        switch self {
        case .needsMetal4: "Helium needs a Mac whose graphics support Metal 4."
        case .missing(let what): "Metal could not make \(what)."
        }
    }
}

/// Draws frames with Metal 4. Used from one thread.
///
/// A look draws its own picture. Then comes bloom, which is most of what reads as neon, and one last step turns light into
/// what the display can show. While one look gives way to another there are two pictures, which that last step adds up.
public final class StageRenderer {
    public static let pixelFormat = Easel.pixelFormat

    private let queue: any MTL4CommandQueue
    private let workshop: Workshop
    private let easel: Easel
    private let last: any MTLRenderPipelineState
    private let finished: any MTLSharedEvent
    private var frameNumber: UInt64 = 0

    private let ring: RingPainter, sheet: SheetPainter
    private var painters: [Look: any Painter] = [:]
    /// The looks that are being made ready, and the ones that can't be drawn at all.
    private var ordered: Set<Look> = [], broken: Set<Look> = []
    private let deliveries = Deliveries()
    /// The frame in which each look was last seen.
    private var seen: [Look: UInt64] = [:]
    private var canvases: [Canvas] = []
    /// The last frame that needed two of them.
    private var lastFade: UInt64 = 0

    private let effort = Effort()
    /// How long the graphics chip worked on the last finished frame, in seconds.
    public var lastGPUTime: Double { effort.seconds.withLock { $0 } }

    /// Metal reports on a frame from a thread of its own.
    private final class Effort: Sendable {
        let seconds = Mutex(0.0)
    }

    public init(device: (any MTLDevice)? = MTLCreateSystemDefaultDevice()) throws {
        guard let device, device.supportsFamily(.metal4) else { throw StageError.needsMetal4 }
        queue = try made(device.makeMTL4CommandQueue(), "a command queue")
        workshop = try Workshop(device)
        easel = try Easel(device, queue, workshop)
        last = try workshop.pipeline("screenVertex", "finishFragment", adds: false)
        finished = try made(device.makeSharedEvent(), "an event")
        ring = try RingPainter(workshop, easel)
        sheet = try SheetPainter(workshop)
    }

    /// Keeps a layer's drawables, or any other target, ready for the graphics chip.
    public func use(_ set: any MTLResidencySet) { queue.addResidencySet(set) }

    // MARK: - Looks

    /// Painters on their way from the thread that makes them.
    private final class Deliveries: Sendable {
        struct Parcel: @unchecked Sendable { var painter: (any Painter)? }

        let waiting = Mutex<[Look: Parcel]>([:])
        let thread = DispatchQueue(label: "Helium looks", qos: .userInitiated)
    }

    /// What to draw for somebody who wants to see a look: that one, or the ring if it can't be drawn.
    ///
    /// The first time anybody asks for it, it is made ready on another thread, so that no picture has to wait. The answer is nil until then.
    public func look(for wanted: Look) -> Look? {
        if wanted == .ring || painters[wanted] != nil { return wanted }
        if broken.contains(wanted) { return .ring }
        if let parcel = deliveries.waiting.withLock({ $0.removeValue(forKey: wanted) }) {
            painters[wanted] = parcel.painter
            if parcel.painter == nil { broken.insert(wanted) }
            return look(for: wanted)
        }
        if ordered.insert(wanted).inserted {
            deliveries.thread.async { [workshop, deliveries] in
                var parcel = Deliveries.Parcel()
                do { parcel.painter = try wanted.painter(workshop) } catch { Self.log.error("\(wanted.name) can't be drawn: \(error.localizedDescription)") }
                deliveries.waiting.withLock { $0[wanted] = parcel }
            }
        }
        return nil
    }

    /// Makes a look ready at once.
    public func prepare(_ look: Look) throws {
        if look != .ring, painters[look] == nil { painters[look] = try look.painter(workshop) }
    }

    // MARK: - One frame

    /// With a drawable, the frame is shown when it is done.
    public func draw(_ frame: borrowing StageFrame, to picture: any MTLTexture, presenting drawable: (any CAMetalDrawable)? = nil) {
        let layers = Array(frame.layers.filter { $0.look == .ring || painters[$0.look] != nil }.prefix(Int(StageLayerCount)))
        guard picture.width >= 16, picture.height >= 16, !layers.isEmpty, prepareCanvases(layers.count, picture.width, picture.height) else { return }
        frameNumber += 1
        if frameNumber > UInt64(Easel.framesInFlight) { finished.wait(untilSignaledValue: frameNumber - UInt64(Easel.framesInFlight), timeoutMS: 1000) }
        easel.begin(frameNumber)
        for (layer, canvas) in zip(layers, canvases) {
            switch layer.picture {
            case .ring: ring.paint(frame, on: canvas, with: easel)
            case .sheet(let picture): sheet.paint(picture, on: canvas, with: easel, frame: frameNumber)
            default: painters[layer.look]?.paint(layer.picture, on: canvas, with: easel)
            }
            easel.bloom(canvas.half, from: canvas.scene, spread: layer.picture.finish.spread)
            seen[layer.look] = frameNumber
        }
        finish(frame, layers, into: picture)
        tidyUp()
        easel.end()

        if let drawable { queue.waitForDrawable(drawable) }
        let options = MTL4CommitOptions()
        options.addFeedbackHandler { [effort] feedback in
            if let error = feedback.error { Self.log.error("A frame failed: \(error.localizedDescription)") }
            effort.seconds.withLock { $0 = feedback.gpuEndTime - feedback.gpuStartTime }
        }
        queue.commit([easel.commands], options: options)
        if let drawable {
            queue.signalDrawable(drawable)
            drawable.present()
        }
        queue.signalEvent(finished, value: frameNumber)
    }

    /// Waits until every frame so far is drawn.
    public func finishDrawing() {
        if frameNumber > 0 { finished.wait(untilSignaledValue: frameNumber, timeoutMS: 5000) }
    }

    private static let log = Logger(subsystem: "HeliumStudio", category: "stage")

    /// Turns the light of one or two pictures into what the display can show.
    private func finish(_ frame: borrowing StageFrame, _ layers: [StageFrame.Layer], into picture: any MTLTexture) {
        var values = StagePost()
        values.headroom = max(frame.headroom, 1)
        values.seed = (frame.uniforms.time * 7.13).truncatingRemainder(dividingBy: 61)
        values.needle = frame.needle
        (values.toPicture, values.feather, values.room) = (frame.toPicture, frame.feather, frame.room)
        values.aspect = Float(picture.width) / Float(picture.height)
        (values.middle, values.height) = (frame.middle, frame.height)
        let lights = layers.map { layer in
            let finish = layer.picture.finish
            return StageLayer(share: Float(layer.share), exposure: finish.exposure * frame.exposure, bloom: finish.bloom, bleach: finish.bleach)
        }
        values.layers.0 = lights[0]
        if lights.count > 1 { values.layers.1 = lights[1] }
        values.needle.light *= layers.reduce(0) { $0 + ($1.look == .ring ? Float($1.share) : 0) }

        let address = easel.push(values), first = canvases[0], second = canvases[layers.count - 1]
        easel.fill(
            picture, with: last, address, first.scene, first.half[0], first.half[min(Self.haze, first.half.count - 1)],
            second.scene, second.half[0], second.half[min(Self.haze, second.half.count - 1)]
        )
    }

    /// The level of the bloom that is as soft as the light a picture throws around itself.
    private static let haze = 5

    // MARK: - Memory

    /// The second one is only there for as long as two looks are to be seen.
    private func prepareCanvases(_ count: Int, _ width: Int, _ height: Int) -> Bool {
        if let canvas = canvases.first, canvas.width != width || canvas.height != height {
            canvases.forEach { easel.discard($0.textures) }
            canvases = []
        }
        while canvases.count < count {
            guard let canvas = Canvas(width, height, on: easel) else { return false }
            canvases.append(canvas)
        }
        if count > 1 { lastFade = frameNumber }
        return true
    }

    /// A look that nobody has seen for two seconds gives its own pictures back, so seven looks need no more memory than one.
    private func tidyUp() {
        let patience: UInt64 = 240
        if canvases.count > 1, frameNumber > lastFade + patience { easel.discard(canvases.removeLast().textures) }
        for (look, frame) in seen where frameNumber > frame + patience {
            if look == .ring { ring.rest() } else { painters[look]?.rest(easel) }
            if look == .ring { sheet.rest(easel) }
            seen[look] = nil
        }
    }
}

/// Draws one of the looks beside the ring.
protocol Painter: AnyObject {
    func paint(_ picture: LookPicture, on canvas: Canvas, with easel: Easel)
    /// Gives back the pictures that only this look needs, because nobody sees it for now.
    func rest(_ easel: Easel)
}

private extension Look {
    func painter(_ workshop: Workshop) throws -> any Painter {
        switch self {
        case .ring: throw StageError.missing("a painter for the ring")
        case .orb: try OrbPainter(workshop)
        case .aurora: try AuroraPainter(workshop)
        case .bloom: try BloomPainter(workshop)
        case .pixel: try PixelPainter(workshop)
        case .cell: try CellPainter(workshop)
        case .dream: try DreamPainter(workshop)
        }
    }
}
