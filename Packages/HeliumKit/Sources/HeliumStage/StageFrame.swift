import HeliumSong
import HeliumStageTypes
import simd

/// Everything the renderer needs for one picture. Nothing in here knows about music.
///
/// What is in here itself is the ring. The other looks come with pictures of their own.
public struct StageFrame {
    public static let maximumNotes = 4000
    public static let maximumLines = 64
    public static let maximumSparks = 320

    /// The looks that are to be seen, and how much of each. There are two while one gives way to the other.
    var layers = [Layer(look: .ring, share: 1, picture: .ring)]

    /// While a look becomes the timeline, or the other way round, the two of them are not simply added up.
    var passage: StagePassage?

    struct Layer {
        var look: Look
        var share: Double
        var picture: LookPicture
    }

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

    /// Leaves nothing of the ring.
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
