import HeliumStageTypes
import Metal

/// Draws Pixel: first a small picture with one point for every pixel, and then the wall of lamps that shows it.
final class PixelPainter: Painter {
    private let drawing, wall: any MTLRenderPipelineState
    private var small: (any MTLTexture)?

    init(_ workshop: Workshop) throws {
        drawing = try workshop.pipeline("screenVertex", "pixelFragment", adds: false)
        wall = try workshop.pipeline("screenVertex", "pixelWallFragment", adds: false)
    }

    func paint(_ picture: LookPicture, on canvas: Canvas, with easel: Easel) {
        guard case .pixel(let picture) = picture else { return }
        if small?.width != picture.count.x || small?.height != picture.count.y {
            rest(easel)
            small = easel.texture(picture.count.x, picture.count.y)
        }
        guard let small else { return }
        let uniforms = easel.push(picture.uniforms), lines = easel.push(picture.lines.all), path = easel.push(picture.lines.path)
        easel.pass(into: small, load: .dontCare) { pen in
            pen.use(drawing)
            pen.set(uniforms, Int(LookBufferUniforms))
            pen.set(lines, Int(LookBufferLines))
            pen.set(path, Int(LookBufferPath))
            pen.fill()
        }
        easel.fill(canvas.scene, with: wall, uniforms, small)
    }

    func rest(_ easel: Easel) {
        if let small { easel.discard([small]) }
        small = nil
    }
}
