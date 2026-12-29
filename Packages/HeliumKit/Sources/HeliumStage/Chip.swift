import Metal
import QuartzCore

/// The way to the graphics chip, one step of one frame at a time. What a step is told to use stays in place until it is told otherwise.
///
/// Every Mac that Helium runs on has Metal 4. A virtual Mac, such as those at GitHub that test Helium, only has what came before it.
/// So there are two of these. They draw the same picture.
protocol Chip: AnyObject {
    /// Keeps these in memory for as long as they are drawn with.
    func keep(_ things: [any MTLAllocation])
    func letGo(_ things: [any MTLAllocation])
    /// Keeps whatever this layer shows ready to be drawn into.
    func use(_ layer: CAMetalLayer)

    /// The frame that had this slot before has to be done.
    func begin(_ slot: Int)
    /// Every step reads what the ones before it drew, so each starts by waiting for them.
    func startStep(into target: Target, readsEarly: Bool) -> Bool
    func use(_ pipeline: any MTLRenderPipelineState)
    func set(_ address: MTLGPUAddress, _ index: Int)
    func set(_ texture: any MTLTexture, _ index: Int)
    func hide(_ side: MTLCullMode)
    func draw(_ shape: MTLPrimitiveType, _ count: Int, instances: Int)
    func draw(_ mesh: Mesh, instances: Int)
    func endStep()
    /// Makes the smaller sizes of a picture from the largest one.
    func shrink(_ texture: any MTLTexture)

    /// Sends the frame off. With a drawable, it is shown when it is done. `report` hears how long the chip worked on it, or what went wrong.
    func commit(_ number: UInt64, presenting drawable: (any CAMetalDrawable)?, _ report: @escaping @Sendable (Double, (any Error)?) -> Void)
    func wait(for number: UInt64, milliseconds: UInt64)
}

/// What one step draws into.
struct Target {
    var texture: any MTLTexture
    var level = 0, slice = 0
    var resolved: (any MTLTexture)?
    var load = MTLLoadAction.clear

    static let black = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
    /// What the shaders are told in one step at most.
    static let buffers = 6, textures = 6
}

// MARK: - Metal 4

final class Metal4: Chip {
    private let queue: any MTL4CommandQueue
    private let commands: any MTL4CommandBuffer
    private let allocators: [any MTL4CommandAllocator]
    private let table: any MTL4ArgumentTable
    private let residency: any MTLResidencySet
    private let finished: any MTLSharedEvent
    private var encoder: (any MTL4RenderCommandEncoder)?

    init(_ device: any MTLDevice, slots: Int) throws {
        queue = try made(device.makeMTL4CommandQueue(), "a command queue")
        commands = try made(device.makeCommandBuffer(), "a command buffer")
        allocators = try (0..<slots).map { _ in try made(device.makeCommandAllocator(), "a command allocator") }
        finished = try made(device.makeSharedEvent(), "an event")
        let bindings = MTL4ArgumentTableDescriptor()
        bindings.maxBufferBindCount = Target.buffers
        bindings.maxTextureBindCount = Target.textures
        table = try device.makeArgumentTable(descriptor: bindings)
        residency = try device.makeResidencySet(descriptor: MTLResidencySetDescriptor())
        queue.addResidencySet(residency)
    }

    func keep(_ things: [any MTLAllocation]) {
        residency.addAllocations(things)
        residency.commit()
    }

    func letGo(_ things: [any MTLAllocation]) {
        residency.removeAllocations(things)
        residency.commit()
    }

    func use(_ layer: CAMetalLayer) { queue.addResidencySet(layer.residencySet) }

    func begin(_ slot: Int) {
        allocators[slot].reset()
        commands.beginCommandBuffer(allocator: allocators[slot])
    }

    func startStep(into target: Target, readsEarly: Bool) -> Bool {
        let descriptor = MTL4RenderPassDescriptor(), color = descriptor.colorAttachments[0]!
        (color.texture, color.level, color.slice, color.resolveTexture) = (target.texture, target.level, target.slice, target.resolved)
        (color.loadAction, color.storeAction, color.clearColor) = (target.load, target.resolved == nil ? .store : .multisampleResolve, Target.black)
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: descriptor) else { return false }
        encoder.barrier(afterQueueStages: [.fragment, .blit], beforeStages: readsEarly ? [.vertex, .fragment] : .fragment, visibilityOptions: .device)
        encoder.setArgumentTable(table, stages: [.vertex, .fragment])
        self.encoder = encoder
        return true
    }

    func use(_ pipeline: any MTLRenderPipelineState) { encoder?.setRenderPipelineState(pipeline) }
    func set(_ address: MTLGPUAddress, _ index: Int) { table.setAddress(address, index: index) }
    func set(_ texture: any MTLTexture, _ index: Int) { table.setTexture(texture.gpuResourceID, index: index) }
    func hide(_ side: MTLCullMode) { encoder?.setCullMode(side) }

    func draw(_ shape: MTLPrimitiveType, _ count: Int, instances: Int) {
        encoder?.drawPrimitives(primitiveType: shape, vertexStart: 0, vertexCount: count, instanceCount: instances)
    }

    func draw(_ mesh: Mesh, instances: Int) {
        encoder?.drawIndexedPrimitives(
            primitiveType: .triangle, indexCount: mesh.indexCount, indexType: .uint16,
            indexBuffer: mesh.indices, indexBufferLength: mesh.indexCount * 2, instanceCount: instances
        )
    }

    func endStep() {
        encoder?.endEncoding()
        encoder = nil
    }

    func shrink(_ texture: any MTLTexture) {
        guard let encoder = commands.makeComputeCommandEncoder() else { return }
        encoder.barrier(afterQueueStages: [.fragment, .blit], beforeStages: .blit, visibilityOptions: .device)
        encoder.generateMipmaps(texture: texture)
        encoder.endEncoding()
    }

    func commit(_ number: UInt64, presenting drawable: (any CAMetalDrawable)?, _ report: @escaping @Sendable (Double, (any Error)?) -> Void) {
        commands.endCommandBuffer()
        if let drawable { queue.waitForDrawable(drawable) }
        let options = MTL4CommitOptions()
        options.addFeedbackHandler { report($0.gpuEndTime - $0.gpuStartTime, $0.error) }
        queue.commit([commands], options: options)
        if let drawable {
            queue.signalDrawable(drawable)
            drawable.present()
        }
        queue.signalEvent(finished, value: number)
    }

    func wait(for number: UInt64, milliseconds: UInt64) { finished.wait(untilSignaledValue: number, timeoutMS: milliseconds) }
}

// MARK: - What came before it

final class Metal3: Chip {
    private let queue: any MTLCommandQueue
    private let finished: any MTLSharedEvent
    private var commands: (any MTLCommandBuffer)?
    private var encoder: (any MTLRenderCommandEncoder)?
    /// All memory that an address can lead to.
    private var buffers: [any MTLBuffer] = []
    private var addresses = [MTLGPUAddress?](repeating: nil, count: Target.buffers)
    private var textures = [(any MTLTexture)?](repeating: nil, count: Target.textures)

    init(_ device: any MTLDevice) throws {
        queue = try made(device.makeCommandQueue(), "a command queue")
        finished = try made(device.makeSharedEvent(), "an event")
    }

    func keep(_ things: [any MTLAllocation]) { buffers += things.compactMap { $0 as? any MTLBuffer } }
    func letGo(_ things: [any MTLAllocation]) { buffers.removeAll { buffer in things.contains { $0 === buffer } } }
    func use(_ layer: CAMetalLayer) {}

    func begin(_ slot: Int) { commands = queue.makeCommandBuffer() }

    func startStep(into target: Target, readsEarly: Bool) -> Bool {
        let descriptor = MTLRenderPassDescriptor(), color = descriptor.colorAttachments[0]!
        (color.texture, color.level, color.slice, color.resolveTexture) = (target.texture, target.level, target.slice, target.resolved)
        (color.loadAction, color.storeAction, color.clearColor) = (target.load, target.resolved == nil ? .store : .multisampleResolve, Target.black)
        encoder = commands?.makeRenderCommandEncoder(descriptor: descriptor)
        // What was set before the step still counts in it.
        for (index, address) in addresses.enumerated() { if let address { set(address, index) } }
        for (index, texture) in textures.enumerated() { if let texture { set(texture, index) } }
        return encoder != nil
    }

    func use(_ pipeline: any MTLRenderPipelineState) { encoder?.setRenderPipelineState(pipeline) }
    func hide(_ side: MTLCullMode) { encoder?.setCullMode(side) }

    func set(_ address: MTLGPUAddress, _ index: Int) {
        addresses[index] = address
        guard let place = place(of: address) else { return }
        encoder?.setVertexBuffer(place.buffer, offset: place.offset, index: index)
        encoder?.setFragmentBuffer(place.buffer, offset: place.offset, index: index)
    }

    func set(_ texture: any MTLTexture, _ index: Int) {
        textures[index] = texture
        encoder?.setVertexTexture(texture, index: index)
        encoder?.setFragmentTexture(texture, index: index)
    }

    private func place(of address: MTLGPUAddress) -> (buffer: any MTLBuffer, offset: Int)? {
        buffers.first { $0.gpuAddress <= address && address < $0.gpuAddress + UInt64($0.length) }.map { ($0, Int(address - $0.gpuAddress)) }
    }

    func draw(_ shape: MTLPrimitiveType, _ count: Int, instances: Int) {
        encoder?.drawPrimitives(type: shape, vertexStart: 0, vertexCount: count, instanceCount: instances)
    }

    func draw(_ mesh: Mesh, instances: Int) {
        guard let place = place(of: mesh.indices) else { return }
        encoder?.drawIndexedPrimitives(
            type: .triangle, indexCount: mesh.indexCount, indexType: .uint16,
            indexBuffer: place.buffer, indexBufferOffset: place.offset, instanceCount: instances
        )
    }

    func endStep() {
        encoder?.endEncoding()
        encoder = nil
    }

    func shrink(_ texture: any MTLTexture) {
        guard let encoder = commands?.makeBlitCommandEncoder() else { return }
        encoder.generateMipmaps(for: texture)
        encoder.endEncoding()
    }

    func commit(_ number: UInt64, presenting drawable: (any CAMetalDrawable)?, _ report: @escaping @Sendable (Double, (any Error)?) -> Void) {
        guard let commands else { return finished.signaledValue = number }
        if let drawable { commands.present(drawable) }
        commands.encodeSignalEvent(finished, value: number)
        commands.addCompletedHandler { report($0.gpuEndTime - $0.gpuStartTime, $0.error) }
        commands.commit()
        self.commands = nil
    }

    func wait(for number: UInt64, milliseconds: UInt64) { finished.wait(untilSignaledValue: number, timeoutMS: milliseconds) }
}
