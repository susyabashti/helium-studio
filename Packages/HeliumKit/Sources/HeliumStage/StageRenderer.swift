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
/// A picture takes four steps: the reflection on its own at half size, the reflection softened, the stage itself on top
/// of it, and then bloom, which is most of what reads as neon.
public final class StageRenderer {
    /// Half floats, so light can go past white on displays that can show it.
    public static let pixelFormat = MTLPixelFormat.rgba16Float

    private static let framesInFlight = 3
    private static let samples = 4
    private static let bloomLevels = 7

    private let device: any MTLDevice
    private let queue: any MTL4CommandQueue
    private let commands: any MTL4CommandBuffer
    private let allocators: [any MTL4CommandAllocator]
    private let arenas: [Arena]
    private let table: any MTL4ArgumentTable
    private let residency: any MTLResidencySet
    private let pipelines: Pipelines
    private let meshes: Meshes
    private let finished: any MTLSharedEvent
    private var frameNumber: UInt64 = 0
    private var targets: Targets?

    private let effort = Effort()
    /// How long the graphics chip worked on the last finished frame, in seconds.
    public var lastGPUTime: Double { effort.seconds.withLock { $0 } }

    /// Metal reports on a frame from a thread of its own.
    private final class Effort: Sendable {
        let seconds = Mutex(0.0)
    }

    public init(device: (any MTLDevice)? = MTLCreateSystemDefaultDevice()) throws {
        guard let device, device.supportsFamily(.metal4) else { throw StageError.needsMetal4 }
        func made<T>(_ thing: T?, _ name: String) throws -> T {
            guard let thing else { throw StageError.missing(name) }
            return thing
        }
        self.device = device
        queue = try made(device.makeMTL4CommandQueue(), "a command queue")
        commands = try made(device.makeCommandBuffer(), "a command buffer")
        allocators = try (0..<Self.framesInFlight).map { _ in try made(device.makeCommandAllocator(), "a command allocator") }
        arenas = try (0..<Self.framesInFlight).map { _ in try made(Arena(device, size: 1 << 20), "a frame buffer") }
        finished = try made(device.makeSharedEvent(), "an event")
        meshes = try made(Meshes(device), "the meshes")
        pipelines = try Pipelines(device, format: Self.pixelFormat, samples: Self.samples)

        let bindings = MTL4ArgumentTableDescriptor()
        bindings.maxBufferBindCount = 5
        bindings.maxTextureBindCount = 3
        table = try device.makeArgumentTable(descriptor: bindings)

        residency = try device.makeResidencySet(descriptor: MTLResidencySetDescriptor())
        residency.addAllocations(arenas.map(\.buffer) + [meshes.buffer])
        residency.commit()
        queue.addResidencySet(residency)
    }

    /// Keeps a layer's drawables, or any other target, ready for the graphics chip.
    public func use(_ set: any MTLResidencySet) { queue.addResidencySet(set) }

    // MARK: - One frame

    /// With a drawable, the frame is shown when it is done.
    public func draw(_ frame: borrowing StageFrame, to picture: any MTLTexture, presenting drawable: (any CAMetalDrawable)? = nil) {
        guard let targets = prepareTargets(width: picture.width, height: picture.height) else { return }
        frameNumber += 1
        let slot = Int(frameNumber % UInt64(Self.framesInFlight)), arena = arenas[slot]
        if frameNumber > UInt64(Self.framesInFlight) { finished.wait(untilSignaledValue: frameNumber - UInt64(Self.framesInFlight), timeoutMS: 1000) }
        arena.reset()
        allocators[slot].reset()
        commands.beginCommandBuffer(allocator: allocators[slot])

        let scene = Scene(frame, in: arena)
        drawReflection(frame, scene, targets, arena)
        drawStage(scene, frame, targets, arena)
        bloom(targets.half, from: targets.scene, spread: frame.bloomSpread, arena)
        finish(frame, targets, into: picture, arena)
        commands.endCommandBuffer()

        if let drawable { queue.waitForDrawable(drawable) }
        let options = MTL4CommitOptions()
        options.addFeedbackHandler { [effort] feedback in
            if let error = feedback.error { Self.log.error("A frame failed: \(error.localizedDescription)") }
            effort.seconds.withLock { $0 = feedback.gpuEndTime - feedback.gpuStartTime }
        }
        queue.commit([commands], options: options)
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

    // MARK: - Steps

    /// Water is never a perfect mirror. The reflection is drawn alone and softened, then laid under the real thing.
    private func drawReflection(_ frame: borrowing StageFrame, _ scene: Scene, _ targets: Targets, _ arena: Arena) {
        pass(into: targets.halfSamples, resolvingTo: targets.half[0]) { drawLayers(scene, uniforms: scene.mirrored, $0) }
        bloom(Array(targets.half.prefix(targets.reflectionLevels)), from: nil, spread: Self.reflectionSpread, arena)
    }

    private static let reflectionSpread: Float = 0.8

    private func drawStage(_ scene: Scene, _ frame: borrowing StageFrame, _ targets: Targets, _ arena: Arena) {
        let spread = Self.reflectionSpread, levels = Float(targets.reflectionLevels)
        let soft = (1 - frame.gloss) * (1 - spread) / (1 - pow(spread, levels))
        let mix = post(from: targets.half[1], weights: [frame.gloss + soft, soft * spread], arena)

        pass(into: targets.samples, resolvingTo: targets.scene) { encoder in
            encoder.setRenderPipelineState(pipelines.reflection)
            table.setAddress(mix, index: Int(StageBufferPost))
            table.setTexture(targets.half[0].gpuResourceID, index: 0)
            table.setTexture(targets.half[1].gpuResourceID, index: 1)
            encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)

            table.setAddress(scene.upright, index: Int(StageBufferUniforms))
            encoder.setRenderPipelineState(pipelines.pool)
            encoder.drawPrimitives(primitiveType: .triangleStrip, vertexStart: 0, vertexCount: 4)

            drawLayers(scene, uniforms: scene.upright, encoder)
        }
    }

    private func drawLayers(_ scene: Scene, uniforms: MTLGPUAddress, _ encoder: any MTL4RenderCommandEncoder) {
        table.setAddress(uniforms, index: Int(StageBufferUniforms))
        table.setAddress(scene.light, index: Int(StageBufferLight))
        table.setAddress(scene.path, index: Int(StageBufferPath))
        for (pipeline, mesh, instances) in [
            (pipelines.glass, meshes.strip, scene.glass), (pipelines.note, meshes.short, scene.shortNotes),
            (pipelines.note, meshes.long, scene.longNotes), (pipelines.line, meshes.line, scene.lines),
        ] where instances.count > 0 {
            encoder.setRenderPipelineState(pipeline)
            table.setAddress(mesh.vertices, index: Int(StageBufferMesh))
            table.setAddress(instances.address, index: Int(StageBufferInstances))
            encoder.drawIndexedPrimitives(
                primitiveType: .triangle, indexCount: mesh.indexCount, indexType: .uint16,
                indexBuffer: mesh.indices, indexBufferLength: mesh.indexCount * 2, instanceCount: instances.count
            )
        }
        if scene.sparks.count > 0 {
            encoder.setRenderPipelineState(pipelines.spark)
            table.setAddress(scene.sparks.address, index: Int(StageBufferInstances))
            encoder.drawPrimitives(primitiveType: .point, vertexStart: 0, vertexCount: scene.sparks.count)
        }
    }

    /// Halves the picture again and again, then adds every size back together on the way up. Without a source, the
    /// first level already holds the picture; it is then left alone, and the sum of the others ends up in the second.
    private func bloom(_ levels: [any MTLTexture], from source: (any MTLTexture)?, spread: Float, _ arena: Arena) {
        var from = source
        for level in levels {
            if let from { filter(pipelines.halve, from: from, into: level, load: .dontCare, weights: .zero, arena) }
            from = level
        }
        for index in levels.indices.dropFirst(source == nil ? 2 : 1).reversed() {
            filter(pipelines.grow, from: levels[index], into: levels[index - 1], load: .load, weights: [spread, 0], arena)
        }
    }

    private func finish(_ frame: borrowing StageFrame, _ targets: Targets, into picture: any MTLTexture, _ arena: Arena) {
        var values = StagePost()
        values.weights = [frame.bloom, 0]
        values.exposure = frame.exposure
        values.headroom = max(frame.headroom, 1)
        values.seed = (frame.uniforms.time * 7.13).truncatingRemainder(dividingBy: 61)
        values.needle = frame.needle
        (values.toPicture, values.feather, values.room) = (frame.toPicture, frame.feather, frame.room)
        values.aspect = Float(picture.width) / Float(picture.height)
        (values.middle, values.height) = (frame.middle, frame.height)
        let address = arena.push(values)
        pass(into: picture, load: .dontCare) { encoder in
            encoder.setRenderPipelineState(pipelines.finish)
            table.setAddress(address, index: Int(StageBufferPost))
            table.setTexture(targets.scene.gpuResourceID, index: 0)
            table.setTexture(targets.half[0].gpuResourceID, index: 1)
            table.setTexture(targets.half[min(Self.haze, targets.half.count - 1)].gpuResourceID, index: 2)
            encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
        }
    }

    /// The level of the bloom that is as soft as the light a picture throws around itself.
    private static let haze = 5

    // MARK: - Helpers

    private func filter(_ pipeline: any MTLRenderPipelineState, from: any MTLTexture, into: any MTLTexture, load: MTLLoadAction, weights: SIMD2<Float>, _ arena: Arena) {
        let address = post(from: from, weights: weights, arena)
        pass(into: into, load: load) { encoder in
            encoder.setRenderPipelineState(pipeline)
            table.setAddress(address, index: Int(StageBufferPost))
            table.setTexture(from.gpuResourceID, index: 0)
            encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
        }
    }

    private func post(from texture: any MTLTexture, weights: SIMD2<Float>, _ arena: Arena) -> MTLGPUAddress {
        var values = StagePost()
        values.texel = [1 / Float(texture.width), 1 / Float(texture.height)]
        values.weights = weights
        return arena.push(values)
    }

    /// Every pass reads what the ones before it drew, so each starts by waiting for them.
    private func pass(into texture: any MTLTexture, resolvingTo resolved: (any MTLTexture)? = nil, load: MTLLoadAction = .clear, _ draw: (any MTL4RenderCommandEncoder) -> Void) {
        let descriptor = MTL4RenderPassDescriptor()
        let color = descriptor.colorAttachments[0]!
        color.texture = texture
        color.resolveTexture = resolved
        color.loadAction = load
        color.storeAction = resolved == nil ? .store : .multisampleResolve
        color.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: descriptor) else { return }
        encoder.barrier(afterQueueStages: .fragment, beforeStages: .fragment, visibilityOptions: .device)
        encoder.setArgumentTable(table, stages: [.vertex, .fragment])
        draw(encoder)
        encoder.endEncoding()
    }

    // MARK: - Textures

    private struct Targets {
        var width, height: Int
        /// The stage at full size: four samples per pixel that never leave the chip, and the picture they become.
        var samples, scene: any MTLTexture
        /// The reflection's samples, and the picture at a half, a quarter, an eighth and so on.
        var halfSamples: any MTLTexture
        var half: [any MTLTexture]
        /// The reflection is equally soft at every window size.
        var reflectionLevels: Int

        /// What has to be in memory. The samples never are, and a residency set can't hold those.
        var resident: [any MTLTexture] { [scene] + half }
    }

    private func prepareTargets(width: Int, height: Int) -> Targets? {
        if let targets, targets.width == width, targets.height == height { return targets }
        guard width >= 16, height >= 16 else { return nil }

        func texture(_ width: Int, _ height: Int, samples: Int = 1) -> (any MTLTexture)? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.pixelFormat, width: width, height: height, mipmapped: false)
            descriptor.usage = samples > 1 ? .renderTarget : [.renderTarget, .shaderRead]
            descriptor.storageMode = samples > 1 ? .memoryless : .private
            if samples > 1 {
                descriptor.textureType = .type2DMultisample
                descriptor.sampleCount = samples
            }
            return device.makeTexture(descriptor: descriptor)
        }
        let sizes = (1...Self.bloomLevels).map { (max(width >> $0, 1), max(height >> $0, 1)) }.enumerated().filter { $0.offset < 2 || min($0.element.0, $0.element.1) > 4 }.map(\.element)
        guard let samples = texture(width, height, samples: Self.samples), let scene = texture(width, height),
              let halfSamples = texture(sizes[0].0, sizes[0].1, samples: Self.samples)
        else { return nil }
        let half = sizes.compactMap { texture($0.0, $0.1) }
        guard half.count == sizes.count else { return nil }

        finishDrawing()     // frames on their way may still use the old textures
        if let targets { residency.removeAllocations(targets.resident) }
        let levels = Int(log2(Double(height) / 150).rounded())
        let made = Targets(width: width, height: height, samples: samples, scene: scene, halfSamples: halfSamples, half: half, reflectionLevels: min(max(levels, 2), half.count))
        residency.addAllocations(made.resident)
        residency.commit()
        targets = made
        return made
    }
}

// MARK: - Buffers

/// Memory for everything one frame sends to the shaders. It is written front to back and reused three frames later.
private final class Arena {
    let buffer: any MTLBuffer
    private var used = 0

    init?(_ device: any MTLDevice, size: Int) {
        guard let buffer = device.makeBuffer(length: size, options: [.storageModeShared, .cpuCacheModeWriteCombined]) else { return nil }
        self.buffer = buffer
    }

    func reset() { used = 0 }

    func push<T: BitwiseCopyable>(_ value: T) -> MTLGPUAddress { push([value]) }

    func push<T: BitwiseCopyable>(_ values: [T]) -> MTLGPUAddress {
        let start = used, size = values.count * MemoryLayout<T>.stride
        precondition(start + size <= buffer.length, "A frame needs more memory than expected.")
        values.withUnsafeBytes { bytes in
            if let source = bytes.baseAddress { (buffer.contents() + start).copyMemory(from: source, byteCount: size) }
        }
        used = (start + size + 255) & ~255
        return buffer.gpuAddress + UInt64(start)
    }
}

/// A frame's contents, once they are where the shaders can read them.
private struct Scene {
    typealias Instances = (address: MTLGPUAddress, count: Int)

    var upright, mirrored, light, path: MTLGPUAddress
    var glass, shortNotes, longNotes, lines, sparks: Instances

    init(_ frame: borrowing StageFrame, in arena: Arena) {
        var uniforms = frame.uniforms
        upright = arena.push(uniforms)
        uniforms.mirrored = 1
        uniforms.pointScale /= 2
        mirrored = arena.push(uniforms)
        light = arena.push(frame.light)
        path = arena.push(frame.path)
        glass = (arena.push(frame.glass), frame.glass.count)
        shortNotes = (arena.push(frame.shortNotes), frame.shortNotes.count)
        longNotes = (arena.push(frame.longNotes), frame.longNotes.count)
        lines = (arena.push(frame.lines), frame.lines.count)
        sparks = (arena.push(frame.sparks), frame.sparks.count)
    }
}

/// Tubes. Each point is how far along it is and its angle around it; the shaders do the bending.
private struct Meshes {
    struct Mesh {
        var vertices, indices: MTLGPUAddress
        var indexCount: Int
    }

    let buffer: any MTLBuffer
    let strip, short, long, line: Mesh

    init?(_ device: any MTLDevice) {
        guard let arena = Arena(device, size: 1 << 20) else { return nil }
        func tube(_ along: [Float], around: Int) -> Mesh {
            let vertices = along.flatMap { x in (0...around).map { SIMD2(x, Float($0) / Float(around) * 2 * .pi) } }
            let row = around + 1
            let indices = (0..<along.count - 1).flatMap { i in
                (0..<around).flatMap { j in
                    let a = i * row + j
                    return [a, a + row, a + 1, a + 1, a + row, a + row + 1].map(UInt16.init)
                }
            }
            return Mesh(vertices: arena.push(vertices), indices: arena.push(indices), indexCount: indices.count)
        }
        func steps(_ count: Int, from: Float, to: Float) -> [Float] {
            (0...count).map { from + (to - from) * Float($0) / Float(count) }
        }
        /// The outer parts become the rounded ends.
        func capsule(_ body: Int) -> [Float] {
            steps(5, from: -1, to: -0.6) + steps(body, from: -0.6, to: 0.6).dropFirst() + steps(5, from: 0.6, to: 1).dropFirst()
        }
        strip = tube(steps(360, from: -0.5, to: 0.5), around: 20)
        short = tube(capsule(4), around: 10)
        long = tube(capsule(110), around: 10)
        line = tube(steps(1100, from: -0.5, to: 0.5), around: 10)
        buffer = arena.buffer
    }
}

private struct Pipelines {
    let glass, note, line, spark, pool, reflection, halve, grow, finish: any MTLRenderPipelineState

    init(_ device: any MTLDevice, format: MTLPixelFormat, samples: Int) throws {
        let library = try device.makeDefaultLibrary(bundle: .module)
        let compiler = try device.makeCompiler(descriptor: MTL4CompilerDescriptor())

        func pipeline(_ vertex: String, _ fragment: String, samples: Int = 1, adds: Bool = true) throws -> any MTLRenderPipelineState {
            func function(_ name: String) -> MTL4LibraryFunctionDescriptor {
                let descriptor = MTL4LibraryFunctionDescriptor()
                descriptor.library = library
                descriptor.name = name
                return descriptor
            }
            let descriptor = MTL4RenderPipelineDescriptor()
            descriptor.label = fragment
            descriptor.vertexFunctionDescriptor = function(vertex)
            descriptor.fragmentFunctionDescriptor = function(fragment)
            descriptor.rasterSampleCount = samples
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = format
            if adds {
                color.blendingState = .enabled
                color.sourceRGBBlendFactor = .one
                color.destinationRGBBlendFactor = .one
                color.sourceAlphaBlendFactor = .zero
                color.destinationAlphaBlendFactor = .one
            }
            return try compiler.makeRenderPipelineState(descriptor: descriptor)
        }
        glass = try pipeline("glassVertex", "glassFragment", samples: samples)
        note = try pipeline("noteVertex", "noteFragment", samples: samples)
        line = try pipeline("lineVertex", "lineFragment", samples: samples)
        spark = try pipeline("sparkVertex", "sparkFragment", samples: samples)
        pool = try pipeline("poolVertex", "poolFragment", samples: samples)
        reflection = try pipeline("screenVertex", "reflectionFragment", samples: samples)
        halve = try pipeline("screenVertex", "halveFragment", adds: false)
        grow = try pipeline("screenVertex", "growFragment")
        finish = try pipeline("screenVertex", "finishFragment", adds: false)
    }
}
