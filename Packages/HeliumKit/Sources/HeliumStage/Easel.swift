import HeliumStageTypes
import Metal
import simd

/// What everything on the stage is drawn with: the commands of one frame, memory for its numbers, and the steps that all looks share.
///
/// Used from one thread, like the renderer it belongs to.
final class Easel {
    /// Half floats, so light can go past white on displays that can show it.
    static let pixelFormat = MTLPixelFormat.rgba16Float
    static let framesInFlight = 3

    let commands: any MTL4CommandBuffer
    private let device: any MTLDevice
    private let allocators: [any MTL4CommandAllocator]
    private let arenas: [Arena]
    private let table: any MTL4ArgumentTable
    private let residency: any MTLResidencySet
    private let halve, grow: any MTLRenderPipelineState
    private var arena: Arena
    private var frameNumber: UInt64 = 0
    /// Pictures that nothing new uses, until the last frame that does is done.
    private var discarded: [(frame: UInt64, things: [any MTLAllocation])] = []

    init(_ device: any MTLDevice, _ queue: any MTL4CommandQueue, _ workshop: Workshop) throws {
        self.device = device
        commands = try made(device.makeCommandBuffer(), "a command buffer")
        allocators = try (0..<Self.framesInFlight).map { _ in try made(device.makeCommandAllocator(), "a command allocator") }
        arenas = try (0..<Self.framesInFlight).map { _ in try made(Arena(device, size: 1 << 22), "a frame buffer") }
        arena = arenas[0]

        let bindings = MTL4ArgumentTableDescriptor()
        bindings.maxBufferBindCount = 6
        bindings.maxTextureBindCount = 6
        table = try device.makeArgumentTable(descriptor: bindings)
        residency = try device.makeResidencySet(descriptor: MTLResidencySetDescriptor())
        residency.addAllocations(arenas.map(\.buffer))
        residency.commit()
        queue.addResidencySet(residency)

        halve = try workshop.pipeline("screenVertex", "halveFragment", adds: false)
        grow = try workshop.pipeline("screenVertex", "growFragment")
    }

    // MARK: - One frame

    /// Every frame up to three before this one has to be done.
    func begin(_ frame: UInt64) {
        frameNumber = frame
        let slot = Int(frame % UInt64(Self.framesInFlight))
        arena = arenas[slot]
        arena.reset()
        allocators[slot].reset()
        while let first = discarded.first, first.frame + UInt64(Self.framesInFlight) <= frame {
            residency.removeAllocations(first.things)
            residency.commit()
            discarded.removeFirst()
        }
        commands.beginCommandBuffer(allocator: allocators[slot])
    }

    func end() { commands.endCommandBuffer() }

    // MARK: - Memory

    /// Puts numbers where the shaders can read them during this frame.
    func push<T: BitwiseCopyable>(_ value: T) -> MTLGPUAddress { arena.push([value]) }
    func push<T: BitwiseCopyable>(_ values: [T]) -> MTLGPUAddress { arena.push(values) }

    /// A picture to draw into and to read from. With more than one sample for each pixel it never leaves the chip.
    func texture(_ width: Int, _ height: Int, samples: Int = 1, hasMipmaps: Bool = false, isCube: Bool = false) -> (any MTLTexture)? {
        let descriptor = isCube ? MTLTextureDescriptor.textureCubeDescriptor(pixelFormat: Self.pixelFormat, size: width, mipmapped: hasMipmaps)
            : MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.pixelFormat, width: width, height: height, mipmapped: hasMipmaps)
        descriptor.usage = samples > 1 ? .renderTarget : [.renderTarget, .shaderRead]
        descriptor.storageMode = samples > 1 ? .memoryless : .private
        if samples > 1 {
            descriptor.textureType = .type2DMultisample
            descriptor.sampleCount = samples
        }
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        if samples == 1 { keep([texture]) }                                     // a residency set can't hold the others
        return texture
    }

    /// Keeps these in memory for as long as they are drawn with.
    func keep(_ things: [any MTLAllocation]) {
        residency.addAllocations(things)
        residency.commit()
    }

    /// Gives pictures back once the frames that use them are done.
    func discard(_ textures: [any MTLTexture]) {
        let textures = textures.filter { $0.sampleCount == 1 }
        if !textures.isEmpty { discarded.append((frameNumber, textures)) }
    }

    /// Memory for things that stay the same from one frame to the next.
    func memory<T: BitwiseCopyable>(holding values: [T]) -> (any MTLBuffer)? {
        let length = values.count * MemoryLayout<T>.stride
        guard let buffer = device.makeBuffer(length: max(length, 256), options: .storageModeShared) else { return nil }
        values.withUnsafeBytes { bytes in
            if let start = bytes.baseAddress { buffer.contents().copyMemory(from: start, byteCount: length) }
        }
        keep([buffer])
        return buffer
    }

    /// Gives such memory back once the frames that use it are done.
    func discard(_ buffer: any MTLBuffer) { discarded.append((frameNumber, [buffer])) }

    // MARK: - Steps

    /// Every step reads what the ones before it drew, so each starts by waiting for them. `readsEarly` is for shapes that depend on
    /// an earlier picture, and not only their colours.
    func pass(
        into texture: any MTLTexture, level: Int = 0, slice: Int = 0, resolvingTo resolved: (any MTLTexture)? = nil,
        load: MTLLoadAction = .clear, readsEarly: Bool = false, _ draw: (Pen) -> Void
    ) {
        let descriptor = MTL4RenderPassDescriptor()
        let color = descriptor.colorAttachments[0]!
        (color.texture, color.level, color.slice) = (texture, level, slice)
        color.resolveTexture = resolved
        color.loadAction = load
        color.storeAction = resolved == nil ? .store : .multisampleResolve
        color.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: descriptor) else { return }
        encoder.barrier(afterQueueStages: [.fragment, .blit], beforeStages: readsEarly ? [.vertex, .fragment] : .fragment, visibilityOptions: .device)
        encoder.setArgumentTable(table, stages: [.vertex, .fragment])
        draw(Pen(encoder: encoder, table: table))
        encoder.endEncoding()
    }

    /// Makes one picture out of others, pixel by pixel.
    func fill(
        _ texture: any MTLTexture, level: Int = 0, slice: Int = 0, load: MTLLoadAction = .dontCare,
        with pipeline: any MTLRenderPipelineState, _ values: MTLGPUAddress, _ sources: any MTLTexture...
    ) {
        pass(into: texture, level: level, slice: slice, load: load) { pen in
            pen.use(pipeline)
            pen.set(values, Int(StageBufferPost))
            for (index, source) in sources.enumerated() { pen.set(source, index) }
            pen.fill()
        }
    }

    /// Makes the smaller sizes of a picture from the largest one.
    func shrink(_ texture: any MTLTexture) {
        guard let encoder = commands.makeComputeCommandEncoder() else { return }
        encoder.barrier(afterQueueStages: [.fragment, .blit], beforeStages: .blit, visibilityOptions: .device)
        encoder.generateMipmaps(texture: texture)
        encoder.endEncoding()
    }

    /// Halves the picture again and again, then adds every size back together on the way up. Without a source, the
    /// first level already holds the picture; it is then left alone, and the sum of the others ends up in the second.
    func bloom(_ levels: [any MTLTexture], from source: (any MTLTexture)?, spread: Float) {
        var from = source
        for level in levels {
            if let from { fill(level, with: halve, post(from: from, weights: .zero), from) }
            from = level
        }
        for index in levels.indices.dropFirst(source == nil ? 2 : 1).reversed() {
            fill(levels[index - 1], load: .load, with: grow, post(from: levels[index], weights: [spread, 0]), levels[index])
        }
    }

    func post(from texture: any MTLTexture, weights: SIMD2<Float>) -> MTLGPUAddress {
        var values = StagePost()
        values.texel = [1 / Float(texture.width), 1 / Float(texture.height)]
        values.weights = weights
        return push(values)
    }
}

/// Draws one step. What it is told to use stays in place until it is told otherwise.
struct Pen {
    fileprivate let encoder: any MTL4RenderCommandEncoder
    fileprivate let table: any MTL4ArgumentTable

    func use(_ pipeline: any MTLRenderPipelineState) { encoder.setRenderPipelineState(pipeline) }
    func set(_ address: MTLGPUAddress, _ index: Int) { table.setAddress(address, index: index) }
    func set(_ texture: any MTLTexture, _ index: Int) { table.setTexture(texture.gpuResourceID, index: index) }

    /// Leaves out the triangles that face whoever looks, or those that face away.
    func hide(_ side: MTLCullMode) { encoder.setCullMode(side) }

    /// One triangle that covers everything.
    func fill() { encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3) }

    func points(_ count: Int, instances: Int = 1) {
        if instances > 0 { encoder.drawPrimitives(primitiveType: .point, vertexStart: 0, vertexCount: count, instanceCount: instances) }
    }

    func strip(_ count: Int, instances: Int = 1) {
        if instances > 0 { encoder.drawPrimitives(primitiveType: .triangleStrip, vertexStart: 0, vertexCount: count, instanceCount: instances) }
    }

    func mesh(_ mesh: Mesh, instances: Int = 1) {
        encoder.drawIndexedPrimitives(
            primitiveType: .triangle, indexCount: mesh.indexCount, indexType: .uint16,
            indexBuffer: mesh.indices, indexBufferLength: mesh.indexCount * 2, instanceCount: instances
        )
    }
}

/// Triangles that never change.
struct Mesh {
    var vertices, indices: MTLGPUAddress
    var indexCount: Int
}

/// What one look draws into: its picture at full size, and the same at a half, a quarter, an eighth and so on for the glow.
struct Canvas {
    let scene: any MTLTexture
    let half: [any MTLTexture]

    var width: Int { scene.width }
    var height: Int { scene.height }
    var textures: [any MTLTexture] { [scene] + half }

    private static let levels = 7

    init?(_ width: Int, _ height: Int, on easel: Easel) {
        let sizes = (1...Self.levels).map { (max(width >> $0, 1), max(height >> $0, 1)) }.enumerated().filter { $0.offset < 2 || min($0.element.0, $0.element.1) > 4 }.map(\.element)
        guard let scene = easel.texture(width, height) else { return nil }
        self.scene = scene
        half = sizes.compactMap { easel.texture($0.0, $0.1) }
        if half.count < sizes.count { return nil }
    }
}

/// Memory for everything one frame sends to the shaders. It is written front to back and reused three frames later.
final class Arena {
    let buffer: any MTLBuffer
    private var used = 0

    init?(_ device: any MTLDevice, size: Int) {
        guard let buffer = device.makeBuffer(length: size, options: [.storageModeShared, .cpuCacheModeWriteCombined]) else { return nil }
        self.buffer = buffer
    }

    func reset() { used = 0 }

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

/// Makes pipelines out of the shaders. This takes a while, so it can be done on any thread.
final class Workshop: @unchecked Sendable {
    static let samples = 4

    let device: any MTLDevice
    private let library: any MTLLibrary
    private let compiler: any MTL4Compiler

    init(_ device: any MTLDevice) throws {
        self.device = device
        library = try device.makeDefaultLibrary(bundle: .module)
        compiler = try device.makeCompiler(descriptor: MTL4CompilerDescriptor())
    }

    /// Nearly everything is light, so it is added to what is there already. Where things lie across each other without being brighter
    /// there, only the brightest of them is seen.
    func pipeline(_ vertex: String, _ fragment: String, samples: Int = 1, adds: Bool = true, keepsBrightest: Bool = false) throws -> any MTLRenderPipelineState {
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
        color.pixelFormat = Easel.pixelFormat
        if adds {
            color.blendingState = .enabled
            color.sourceRGBBlendFactor = .one
            color.destinationRGBBlendFactor = .one
            color.sourceAlphaBlendFactor = .zero
            color.destinationAlphaBlendFactor = .one
            if keepsBrightest { color.rgbBlendOperation = .max }
        }
        return try compiler.makeRenderPipelineState(descriptor: descriptor)
    }
}

/// Metal answers with nothing when it can't make something.
func made<T>(_ thing: T?, _ name: String) throws -> T {
    guard let thing else { throw StageError.missing(name) }
    return thing
}
