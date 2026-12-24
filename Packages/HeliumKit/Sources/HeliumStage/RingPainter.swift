import HeliumStageTypes
import Metal
import simd

/// Draws the ring, and the timeline it unrolls into.
///
/// This takes three steps: the reflection on its own at half size, the reflection softened, and the stage itself on top of it.
final class RingPainter {
    private let glass, note, line, spark, pool, reflection: any MTLRenderPipelineState
    private let meshes: Meshes
    private var samples: Samples?

    init(_ workshop: Workshop, _ easel: Easel) throws {
        glass = try workshop.pipeline("glassVertex", "glassFragment", samples: Workshop.samples)
        note = try workshop.pipeline("noteVertex", "noteFragment", samples: Workshop.samples)
        line = try workshop.pipeline("lineVertex", "lineFragment", samples: Workshop.samples)
        spark = try workshop.pipeline("sparkVertex", "sparkFragment", samples: Workshop.samples)
        pool = try workshop.pipeline("poolVertex", "poolFragment", samples: Workshop.samples)
        reflection = try workshop.pipeline("screenVertex", "reflectionFragment", samples: Workshop.samples)
        meshes = try made(Meshes(workshop.device), "the meshes")
        easel.keep([meshes.buffer])
    }

    /// Four samples for each pixel, of the stage and of its reflection. They never leave the chip.
    private struct Samples {
        var width, height: Int
        var stage, half: any MTLTexture
    }

    private static let reflectionSpread: Float = 0.8

    func paint(_ frame: borrowing StageFrame, on canvas: Canvas, with easel: Easel) {
        if samples?.width != canvas.width || samples?.height != canvas.height {
            guard let stage = easel.texture(canvas.width, canvas.height, samples: Workshop.samples),
                  let half = easel.texture(canvas.half[0].width, canvas.half[0].height, samples: Workshop.samples)
            else { return }
            samples = Samples(width: canvas.width, height: canvas.height, stage: stage, half: half)
        }
        guard let samples else { return }
        let scene = Scene(frame, on: easel), spread = Self.reflectionSpread
        // The reflection is equally soft at every window size.
        let levels = min(max(Int(log2(Double(canvas.height) / 150).rounded()), 2), canvas.half.count)

        // Water is never a perfect mirror. The reflection is drawn alone and softened, then laid under the real thing.
        easel.pass(into: samples.half, resolvingTo: canvas.half[0]) { draw(scene, uniforms: scene.mirrored, $0) }
        easel.bloom(Array(canvas.half.prefix(levels)), from: nil, spread: spread)

        let soft = (1 - frame.gloss) * (1 - spread) / (1 - pow(spread, Float(levels)))
        let mix = easel.post(from: canvas.half[1], weights: [frame.gloss + soft, soft * spread])
        easel.pass(into: samples.stage, resolvingTo: canvas.scene) { pen in
            pen.use(reflection)
            pen.set(mix, Int(StageBufferPost))
            pen.set(canvas.half[0], 0)
            pen.set(canvas.half[1], 1)
            pen.fill()

            pen.set(scene.upright, Int(StageBufferUniforms))
            pen.use(pool)
            pen.strip(4)

            draw(scene, uniforms: scene.upright, pen)
        }
    }

    /// Nobody sees the ring for now.
    func rest() { samples = nil }

    private func draw(_ scene: Scene, uniforms: MTLGPUAddress, _ pen: Pen) {
        pen.set(uniforms, Int(StageBufferUniforms))
        pen.set(scene.light, Int(StageBufferLight))
        pen.set(scene.path, Int(StageBufferPath))
        for (pipeline, mesh, instances) in [
            (glass, meshes.strip, scene.glass), (note, meshes.short, scene.shortNotes),
            (note, meshes.long, scene.longNotes), (line, meshes.line, scene.lines),
        ] where instances.count > 0 {
            pen.use(pipeline)
            pen.set(mesh.vertices, Int(StageBufferMesh))
            pen.set(instances.address, Int(StageBufferInstances))
            pen.mesh(mesh, instances: instances.count)
        }
        if scene.sparks.count > 0 {
            pen.use(spark)
            pen.set(scene.sparks.address, Int(StageBufferInstances))
            pen.points(scene.sparks.count)
        }
    }
}

/// A frame's contents, once they are where the shaders can read them.
private struct Scene {
    typealias Instances = (address: MTLGPUAddress, count: Int)

    var upright, mirrored, light, path: MTLGPUAddress
    var glass, shortNotes, longNotes, lines, sparks: Instances

    init(_ frame: borrowing StageFrame, on easel: Easel) {
        var uniforms = frame.uniforms
        upright = easel.push(uniforms)
        uniforms.mirrored = 1
        uniforms.pointScale /= 2
        mirrored = easel.push(uniforms)
        light = easel.push(frame.light)
        path = easel.push(frame.path)
        glass = (easel.push(frame.glass), frame.glass.count)
        shortNotes = (easel.push(frame.shortNotes), frame.shortNotes.count)
        longNotes = (easel.push(frame.longNotes), frame.longNotes.count)
        lines = (easel.push(frame.lines), frame.lines.count)
        sparks = (easel.push(frame.sparks), frame.sparks.count)
    }
}

/// Tubes. Each point is how far along it is and its angle around it; the shaders do the bending.
private struct Meshes {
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
