import HeliumStageTypes
import Metal

/// Draws Dream: the disc in one step, and the lens over it in another.
final class DreamPainter: Painter {
    private let disc, lens: any MTLRenderPipelineState
    private var sharp: (any MTLTexture)?

    init(_ workshop: Workshop) throws {
        disc = try workshop.pipeline("screenVertex", "dreamFragment", adds: false)
        lens = try workshop.pipeline("screenVertex", "dreamLensFragment", adds: false)
    }

    func paint(_ picture: LookPicture, on canvas: Canvas, with easel: Easel) {
        guard case .dream(let picture) = picture else { return }
        if sharp?.width != canvas.width || sharp?.height != canvas.height {
            rest(easel)
            sharp = easel.texture(canvas.width, canvas.height)
        }
        guard let sharp else { return }
        let uniforms = easel.push(picture.uniforms), lines = easel.push(picture.lines.all), path = easel.push(picture.lines.path)
        easel.pass(into: sharp, load: .dontCare) { pen in
            pen.use(disc)
            pen.set(uniforms, Int(LookBufferUniforms))
            pen.set(lines, Int(LookBufferLines))
            pen.set(path, Int(LookBufferPath))
            pen.fill()
        }
        easel.fill(canvas.scene, with: lens, uniforms, sharp)
    }

    func rest(_ easel: Easel) {
        if let sharp { easel.discard([sharp]) }
        sharp = nil
    }
}
