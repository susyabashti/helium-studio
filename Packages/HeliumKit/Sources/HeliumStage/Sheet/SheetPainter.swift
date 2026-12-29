import HeliumStageTypes
import Metal

/// Draws the sheet. The notes of a song stay in memory until somebody changes them, so a long song costs no more than a short one.
final class SheetPainter {
    private let glass, note: any MTLRenderPipelineState
    private var kept: [ObjectIdentifier: Kept] = [:]

    private struct Kept {
        var score: LaneScore
        var notes, light: any MTLBuffer
        var frame: UInt64
    }

    init(_ workshop: Workshop) throws {
        glass = try workshop.pipeline("sheetPaneVertex", "sheetPaneFragment")
        // Lines that cross don't add up to white.
        note = try workshop.pipeline("sheetNoteVertex", "sheetNoteFragment", keepsBrightest: true)
    }

    func paint(_ picture: SheetPicture, on canvas: Canvas, with easel: Easel, frame: UInt64) {
        let lanes = picture.lanes, uniforms = easel.push(picture.uniforms), looks = easel.push(lanes.map(\.values)), dark = easel.push([Float](repeating: 0, count: 4))
        let scores = lanes.map { $0.score.flatMap { hold($0, with: easel, frame: frame) } }
        let panes = lanes.map { easel.push($0.panes) }, live = lanes.map { easel.push($0.live) }, numbers = lanes.indices.map { easel.push(Int32($0)) }
        easel.pass(into: canvas.scene) { pen in
            pen.set(uniforms, Int(SheetBufferUniforms))
            pen.set(looks, Int(SheetBufferLanes))
            pen.use(glass)
            for (index, lane) in lanes.enumerated() where !lane.panes.isEmpty {
                pen.set(panes[index], Int(SheetBufferInstances))
                pen.set(scores[index]?.light.gpuAddress ?? dark, Int(SheetBufferLight))
                pen.strip(4, instances: lane.panes.count)
            }
            pen.use(note)
            for (index, lane) in lanes.enumerated() {
                pen.set(numbers[index], Int(SheetBufferLight))
                if let score = scores[index], !lane.seen.isEmpty {
                    pen.set(score.notes.gpuAddress + UInt64(lane.seen.lowerBound * MemoryLayout<SheetNote>.stride), Int(SheetBufferInstances))
                    pen.strip(4, instances: lane.seen.count)
                }
                if !lane.live.isEmpty {
                    pen.set(live[index], Int(SheetBufferInstances))
                    pen.strip(4, instances: lane.live.count)
                }
            }
        }
        // What was there before somebody changed it goes, once no frame needs it any more.
        for (id, old) in kept where frame > old.frame + 30 { forget(id, old, easel) }
    }

    /// Gives everything back, because nobody sees the sheet for now.
    func rest(_ easel: Easel) { for (id, old) in kept { forget(id, old, easel) } }

    private func forget(_ id: ObjectIdentifier, _ old: Kept, _ easel: Easel) {
        easel.discard(old.notes)
        easel.discard(old.light)
        kept[id] = nil
    }

    private func hold(_ score: LaneScore, with easel: Easel, frame: UInt64) -> Kept? {
        let id = ObjectIdentifier(score)
        if kept[id] == nil {
            guard let notes = easel.memory(holding: score.notes), let light = easel.memory(holding: score.light) else { return nil }
            kept[id] = Kept(score: score, notes: notes, light: light, frame: frame)
        }
        kept[id]!.frame = frame
        return kept[id]
    }
}
