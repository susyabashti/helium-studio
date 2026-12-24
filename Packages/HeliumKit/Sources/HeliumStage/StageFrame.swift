import HeliumStageTypes
import simd

/// Everything the renderer needs for one picture. Nothing in here knows about music.
public struct StageFrame {
    public static let maximumNotes = 1200
    public static let maximumSparks = 320

    var uniforms = StageUniforms()
    var glass: [StageGlass] = []
    /// Short and long notes are bent by different meshes: a beat needs few segments, eight beats need many.
    var shortNotes: [StageNote] = []
    var longNotes: [StageNote] = []
    var lines: [StageLine] = []
    var sparks: [StageSpark] = []
    var light = [SIMD4<Float>](repeating: .zero, count: StageLightWidth * StageLightRows)
    var path: [StagePathPoint] = []

    /// How much of the reflection is sharp.
    var gloss: Float = 0.12
    var bloom: Float = 0.16
    var bloomSpread: Float = 0.80
    var exposure: Float = 1
    /// How much brighter than white the brightest light may get.
    var headroom: Float = 1
    /// The needle of the timeline, in pixels. It is drawn on top of the picture, because light would blur it.
    var needle = StageNeedle()
    /// Finds the point of the picture that belongs to a point of the view.
    var toPicture = matrix_identity_float3x3
    /// How much of the picture fades out toward its edges, so that none can be seen on a wall.
    var feather: Float = 0
    /// How much of the room around the picture is to be seen.
    var room: Float = 0
    /// Where the middle of the picture is in the view, and how high the picture is there. The light in the room comes from it.
    var middle = SIMD2<Float>(0.5, 0.5), height: Float = 1

    public init() {}

    mutating func clear() {
        glass.removeAll(keepingCapacity: true)
        shortNotes.removeAll(keepingCapacity: true)
        longNotes.removeAll(keepingCapacity: true)
        lines.removeAll(keepingCapacity: true)
        sparks.removeAll(keepingCapacity: true)
        path.removeAll(keepingCapacity: true)
        for index in light.indices { light[index] = .zero }
    }
}
