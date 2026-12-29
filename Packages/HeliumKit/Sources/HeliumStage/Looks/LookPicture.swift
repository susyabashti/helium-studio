import Foundation
import HeliumSong
import HeliumStageTypes
import simd

/// How the light of a look becomes a picture on the display.
struct Finish {
    var exposure: Float
    /// How much of the glow is added, and how far it reaches.
    var bloom, spread: Float
    /// How far very hot light goes toward white.
    var bleach: Float

    static let ring = Finish(exposure: 1, bloom: 0.16, spread: 0.80, bleach: 0.6)
}

/// What a painter needs to know to draw one look.
enum LookPicture {
    /// The frame itself holds the ring.
    case ring
    /// It is the ring still, straightened out, with more of the song in it.
    case sheet(SheetPicture)
    case orb(OrbPicture)
    case aurora(AuroraPicture)
    case bloom(BloomPicture)
    case pixel(PixelPicture)
    case cell(CellPicture)
    case dream(DreamPicture)

    var finish: Finish {
        switch self {
        case .ring, .sheet: .ring
        case .orb: OrbLook.finish
        case .aurora: AuroraLook.finish
        case .bloom: BloomLook.finish
        case .pixel: PixelLook.finish
        case .cell: CellLook.finish
        case .dream: DreamLook.finish
        }
    }
}

extension Look {
    /// The middle of the room it leaves for words, and how far that goes to each side, in points. The ring has a layout of its own.
    func words(in size: SIMD2<Double>, onWall: Bool) -> (middle: SIMD2<Double>, radius: Double)? {
        switch self {
        case .ring: nil
        case .orb: OrbLook.words(in: size, onWall: onWall)
        case .aurora: AuroraLook.words(in: size, onWall: onWall)
        case .bloom: BloomLook.words(in: size, onWall: onWall)
        case .pixel: PixelLook.words(in: size, onWall: onWall)
        case .cell: CellLook.words(in: size, onWall: onWall)
        case .dream: DreamLook.words(in: size, onWall: onWall)
        }
    }
}

/// Melodies and voices, ready for the shaders.
struct LookLines {
    private(set) var all: [LookLine] = []
    private(set) var path: [StagePathPoint] = []

    mutating func add(_ line: HeardLine, strength: Double, place: Double = 0) {
        let strength = strength * line.strength
        guard strength > 0.003, all.count < Int(LookLineCount) else { return }
        all.append(LookLine(
            color: line.color, phase: Float((line.beat / Song.beats).wrapped(to: 1)), strength: Float(strength),
            width: Float(line.width), row: Float(all.count), place: Float(place), isVoice: line.isVoice ? 1 : 0
        ))
        path += line.points
    }
}

func single(_ matrix: simd_double4x4) -> simd_float4x4 {
    simd_float4x4(SIMD4<Float>(matrix.columns.0), SIMD4<Float>(matrix.columns.1), SIMD4<Float>(matrix.columns.2), SIMD4<Float>(matrix.columns.3))
}
