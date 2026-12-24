import HeliumStageTypes
import Metal

/// Draws Aurora: first the light of the last seconds as a picture, then the cloth that this light is on, once as it hangs there and once
/// upside down, and at last the water that shows the second one.
final class AuroraPainter: Painter {
    private let streaks, note, glow, cloth, voice, draw, water: any MTLRenderPipelineState
    /// The light, the rays that stand in the cloth, and what is seen in the water, before and after it is drawn out.
    private var light, rays, below, drawn: (any MTLTexture)?
    private var sharp, sharpBelow: (any MTLTexture)?

    init(_ workshop: Workshop) throws {
        streaks = try workshop.pipeline("screenVertex", "auroraRaysFragment", adds: false)
        note = try workshop.pipeline("auroraNoteVertex", "auroraNoteFragment")
        glow = try workshop.pipeline("auroraGlowVertex", "auroraGlowFragment")
        cloth = try workshop.pipeline("auroraVertex", "auroraFragment", samples: Workshop.samples)
        voice = try workshop.pipeline("auroraVoiceVertex", "auroraVoiceFragment", samples: Workshop.samples)
        draw = try workshop.pipeline("screenVertex", "auroraDrawnFragment", adds: false)
        water = try workshop.pipeline("auroraWaterVertex", "auroraWaterFragment")
    }

    func paint(_ picture: LookPicture, on canvas: Canvas, with easel: Easel) {
        guard case .aurora(let picture) = picture else { return }
        prepare(canvas.width, canvas.height, easel)
        guard let light, let rays, let below, let drawn, let sharp, let sharpBelow else { return }
        let uniforms = easel.push(picture.uniforms), lines = easel.push(picture.lines.all), path = easel.push(picture.lines.path), edges = easel.push(picture.edges)

        easel.pass(into: light) { pen in
            pen.set(uniforms, Int(LookBufferUniforms))
            pen.set(lines, Int(LookBufferLines))
            pen.set(path, Int(LookBufferPath))
            pen.set(easel.push(picture.notes), Int(LookBufferInstances))
            pen.use(note)
            pen.strip(4, instances: picture.notes.count)
            pen.use(glow)
            pen.strip(4, instances: picture.lines.all.count)
        }
        easel.shrink(light)

        func hang(_ uniforms: MTLGPUAddress, in target: any MTLTexture, resolvingTo resolved: any MTLTexture) {
            easel.pass(into: target, resolvingTo: resolved) { pen in
                pen.set(uniforms, Int(LookBufferUniforms))
                pen.set(lines, Int(LookBufferLines))
                pen.set(path, Int(LookBufferPath))
                pen.set(edges, Int(LookBufferInstances))
                pen.set(light, 0)
                pen.set(rays, 1)
                pen.use(cloth)
                pen.strip(Int(AuroraRows + 1) * 2, instances: Int(AuroraStripCount * AuroraSheetCount))
                guard picture.uniforms.voice > 0.005 else { return }
                pen.use(voice)
                pen.strip(Int(AuroraVoiceLength + 1) * 2)
            }
        }
        var mirrored = picture.uniforms
        mirrored.isBelow = 1
        hang(uniforms, in: sharp, resolvingTo: canvas.scene)
        hang(easel.push(mirrored), in: sharpBelow, resolvingTo: below)

        easel.shrink(below)
        easel.pass(into: drawn, load: .dontCare) { pen in
            pen.use(draw)
            pen.set(uniforms, Int(LookBufferUniforms))
            pen.set(below, 0)
            pen.fill()
        }
        easel.shrink(drawn)
        easel.pass(into: canvas.scene, load: .load) { pen in
            pen.use(water)
            pen.set(uniforms, Int(LookBufferUniforms))
            pen.set(drawn, 0)
            pen.strip(4)
        }
    }

    private func prepare(_ width: Int, _ height: Int, _ easel: Easel) {
        if light == nil { light = easel.texture(Int(AuroraLightWidth), Int(AuroraLightHeight), hasMipmaps: true) }
        if rays == nil, let new = easel.texture(Int(AuroraRaysWidth), Int(AuroraRaysHeight), hasMipmaps: true) {
            easel.pass(into: new, load: .dontCare) { pen in
                pen.use(streaks)
                pen.fill()
            }
            easel.shrink(new)
            rays = new
        }
        guard sharp?.width != width || sharp?.height != height else { return }
        easel.discard([below, drawn].compactMap { $0 })
        let half = max(width / 2, 1), low = max(Int((Double(height) * Double(AURORA_BELOW_TALL) / 2).rounded(.up)), 1)
        (below, drawn) = (easel.texture(half, low, hasMipmaps: true), easel.texture(half, low, hasMipmaps: true))
        (sharp, sharpBelow) = (easel.texture(width, height, samples: Workshop.samples), easel.texture(half, low, samples: Workshop.samples))
    }

    func rest(_ easel: Easel) {
        easel.discard([light, rays, below, drawn].compactMap { $0 })
        (light, rays, below, drawn, sharp, sharpBelow) = (nil, nil, nil, nil, nil, nil)
    }
}
