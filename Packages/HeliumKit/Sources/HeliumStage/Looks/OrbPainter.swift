import HeliumStageTypes
import Metal

/// Draws Orb: its surface and the room around it as two cubes, then the drop with everything that is to be seen in it, and at last the
/// lens, and the dust in front of it.
final class OrbPainter: Painter {
    private let surface, room, drop, lens, dust: any MTLRenderPipelineState
    private var skin, walls, sharp: (any MTLTexture)?

    init(_ workshop: Workshop) throws {
        surface = try workshop.pipeline("screenVertex", "orbSurfaceFragment", adds: false)
        room = try workshop.pipeline("screenVertex", "orbRoomFragment", adds: false)
        drop = try workshop.pipeline("orbVertex", "orbFragment", adds: false)
        lens = try workshop.pipeline("orbLensVertex", "orbLensFragment", adds: false)
        dust = try workshop.pipeline("orbDustVertex", "orbDustFragment")
    }

    func paint(_ picture: LookPicture, on canvas: Canvas, with easel: Easel) {
        guard case .orb(let picture) = picture else { return }
        let width = Int(picture.uniforms.extent.x), height = Int(picture.uniforms.extent.y)
        if sharp?.width != width || sharp?.height != height {
            if let sharp { easel.discard([sharp]) }
            sharp = easel.texture(width, height, hasMipmaps: true)
        }
        if skin == nil { skin = easel.texture(Int(OrbSurfaceSize), Int(OrbSurfaceSize), isCube: true) }
        if walls == nil { walls = easel.texture(Int(OrbRoomSize), Int(OrbRoomSize), hasMipmaps: true, isCube: true) }
        guard let sharp, let skin, let walls else { return }
        let uniforms = easel.push(picture.uniforms), lines = easel.push(picture.lines.all), path = easel.push(picture.lines.path)

        for side in 0..<6 {
            let number = easel.push(Int32(side))
            for (cube, pipeline) in [(skin, surface), (walls, room)] {
                easel.pass(into: cube, slice: side, load: .dontCare) { pen in
                    pen.use(pipeline)
                    pen.set(uniforms, Int(LookBufferUniforms))
                    pen.set(number, Int(LookBufferInstances))
                    pen.fill()
                }
            }
        }
        easel.shrink(walls)

        easel.pass(into: sharp, readsEarly: true) { pen in
            pen.use(drop)
            pen.set(uniforms, Int(LookBufferUniforms))
            pen.set(lines, Int(LookBufferLines))
            pen.set(path, Int(LookBufferPath))
            pen.set(skin, 0)
            pen.set(walls, 1)
            pen.strip(Int(OrbRound + 1) * 2, instances: Int(OrbRings))
        }
        easel.shrink(sharp)

        easel.pass(into: canvas.scene) { pen in
            pen.set(uniforms, Int(LookBufferUniforms))
            pen.use(lens)
            pen.set(sharp, 0)
            pen.strip(4)
            pen.use(dust)
            pen.set(easel.push(Self.grains), Int(LookBufferInstances))
            pen.points(Self.grains.count)
        }
    }

    func rest(_ easel: Easel) {
        easel.discard([skin, walls, sharp].compactMap { $0 })
        (skin, walls, sharp) = (nil, nil, nil)
    }

    /// Most of the dust is close to the rim, to the right and to the left of the drop, and a few grains are much larger than the others.
    private static let grains: [OrbGrain] = {
        var seed = 7
        func chance() -> Double {
            seed = seed * 16807 % 2_147_483_647
            return Double(seed) / 2_147_483_647
        }
        func bell() -> Double { chance() + chance() + chance() + chance() - 2 }
        return (0..<Int(OrbGrainCount)).map { _ in
            let angle = (chance() < 0.5 ? 0.10 : .pi + 0.04) + bell() * 0.46
            let away = chance() < 0.6 ? -0.16 * pow(chance(), 1.4) : -log(1 - chance() * 0.985) * 0.030 - 0.03
            let depth = bell() * 0.30, size = 0.55 + 0.75 * chance() + 4.2 * pow(chance(), 16)
            let chances = SIMD3<Float>(Float(chance()), Float(chance()), Float(chance()))
            return OrbGrain(
                angle: Float(angle), away: Float(away), depth: Float(depth), size: Float(size), chance: chances,
                puff: Int32(chance() < 0.55 ? Double(OrbPuffCount) * chance() : Double(OrbPuffCount))
            )
        }
    }()
}
