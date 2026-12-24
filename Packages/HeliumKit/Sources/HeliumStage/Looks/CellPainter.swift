import HeliumStageTypes
import Metal

/// Draws Cell: first how far every point is from the edge of the glass, and then the glass that stands on that drawing.
final class CellPainter: Painter {
    private let drawing, glass: any MTLRenderPipelineState
    private var paper: (any MTLTexture)?

    init(_ workshop: Workshop) throws {
        drawing = try workshop.pipeline("screenVertex", "cellDrawingFragment", adds: false)
        glass = try workshop.pipeline("screenVertex", "cellFragment", adds: false)
    }

    func paint(_ picture: LookPicture, on canvas: Canvas, with easel: Easel) {
        guard case .cell(let picture) = picture else { return }
        if paper == nil { paper = easel.texture(Int(CellDrawingWidth), Int(CellDrawingHeight)) }
        guard let paper else { return }
        let uniforms = easel.push(picture.uniforms), lines = easel.push(picture.lines.all), path = easel.push(picture.lines.path)
        easel.fill(paper, with: drawing, uniforms)
        easel.pass(into: canvas.scene, load: .dontCare) { pen in
            pen.use(glass)
            pen.set(uniforms, Int(LookBufferUniforms))
            pen.set(lines, Int(LookBufferLines))
            pen.set(path, Int(LookBufferPath))
            pen.set(paper, 0)
            pen.fill()
        }
    }

    func rest(_ easel: Easel) {
        if let paper { easel.discard([paper]) }
        paper = nil
    }
}
