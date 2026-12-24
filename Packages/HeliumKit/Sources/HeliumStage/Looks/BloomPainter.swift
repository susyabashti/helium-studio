import HeliumStageTypes
import Metal

/// Draws Bloom. Everything is a point of light.
final class BloomPainter: Painter {
    private let petals, field, thread: any MTLRenderPipelineState

    init(_ workshop: Workshop) throws {
        petals = try workshop.pipeline("bloomPetalVertex", "bloomFragment")
        field = try workshop.pipeline("bloomFieldVertex", "bloomFragment")
        thread = try workshop.pipeline("bloomThreadVertex", "bloomFragment")
    }

    func paint(_ picture: LookPicture, on canvas: Canvas, with easel: Easel) {
        guard case .bloom(let picture) = picture else { return }
        let uniforms = easel.push(picture.uniforms), lines = easel.push(picture.threads.all), path = easel.push(picture.threads.path)
        easel.pass(into: canvas.scene) { pen in
            pen.set(uniforms, Int(LookBufferUniforms))
            pen.use(field)
            pen.points(Int(BloomFieldRings * BloomFieldRound))
            pen.use(petals)
            pen.points(Int(BloomRings * BloomRound) * 2)
            guard !picture.threads.all.isEmpty else { return }
            pen.set(lines, Int(LookBufferLines))
            pen.set(path, Int(LookBufferPath))
            pen.use(thread)
            pen.points(Int(BloomThreadLength), instances: picture.threads.all.count)
        }
    }

    func rest(_ easel: Easel) {}
}
