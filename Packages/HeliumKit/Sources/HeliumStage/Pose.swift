import CoreGraphics
import simd

/// How the ring is held, and from where it is seen.
struct Pose {
    /// Degrees. The ring lies flat at 0 and faces you at 90.
    var stand = 0.0
    /// 1 when the tracks have drawn aside to make room for words.
    var open = 0.0
    /// 1 when the camera has come closer to watch somebody hum.
    var near = 0.0
    /// How high it floats.
    var lift: Double
    /// Degrees.
    var pitch, yaw: Double
    /// How much of the world fits in the picture, and the height it looks at.
    var width, height, aim: Double
    var fog: Double

    /// The ring leans toward you a little and turns a little to the left.
    static let lying = Pose(lift: 0.24, pitch: 22, yaw: -14, width: 2.44, height: 1.98, aim: 0.07, fog: 0.62)
    /// It faces you, for as long as you talk.
    static let standing = Pose(stand: 84, open: 1, lift: 1.12, pitch: 6, yaw: 0, width: 2.24, height: 2.62, aim: 1.05, fog: 0)
    /// It lies there, seen from a little higher up and closer, for as long as you hum.
    static let humming = Pose(near: 1, lift: 0.20, pitch: 30, yaw: 8, width: 2.30, height: 1.72, aim: 0.08, fog: 0.5)

    var camera: Camera { Camera(pitch: pitch * .pi / 180, yaw: yaw * .pi / 180, aim: aim, width: width, height: height, rise: 0.022) }

    /// Turns the ring about its left-to-right axis.
    var ring: simd_float3x3 {
        let angle = Float(stand * .pi / 180)
        return simd_float3x3([1, 0, 0], [0, sin(angle), -cos(angle)], [0, cos(angle), sin(angle)])
    }
}

/// A pose on its way to another one. It is one movement: how high the ring floats and how much of it is seen follow from
/// how far it stands up. With springs of their own they drift apart, and the rim dips into the water or leaves the picture.
struct PoseSprings {
    private var stand, open, near, pitch, yaw, fog: Spring

    init(_ pose: Pose, pitch: Double, yaw: Double) {
        (stand, open, near, fog) = (Spring(pose.stand), Spring(pose.open), Spring(pose.near), Spring(pose.fog))
        (self.pitch, self.yaw) = (Spring(pitch), Spring(yaw))
    }

    var value: Pose {
        let from = Pose.lying, up = Pose.standing, close = Pose.humming, way = sin(stand.value * .pi / 180) / sin(up.stand * .pi / 180)
        func at(_ part: KeyPath<Pose, Double>) -> Double {
            from[keyPath: part] + (up[keyPath: part] - from[keyPath: part]) * way + (close[keyPath: part] - from[keyPath: part]) * near.value
        }
        return Pose(
            stand: stand.value, open: open.value, near: near.value, lift: at(\.lift), pitch: pitch.value, yaw: yaw.value,
            width: at(\.width), height: at(\.height), aim: at(\.aim), fog: fog.value
        )
    }

    /// Without `seconds` it is there at once.
    mutating func move(to goal: Pose, turning: Double, over seconds: Double?) {
        guard let seconds else {
            self = PoseSprings(goal, pitch: goal.pitch, yaw: goal.yaw)
            return
        }
        stand.move(to: goal.stand, speed: 4.4, damping: 0.86, over: seconds)
        open.move(to: goal.open, speed: 4.8, over: seconds)
        near.move(to: goal.near, speed: 3.8, over: seconds)
        pitch.move(to: goal.pitch, speed: turning, over: seconds)
        yaw.move(to: goal.yaw, speed: turning, over: seconds)
        fog.move(to: goal.fog, speed: 4, over: seconds)
    }
}

/// The circle of light that stands for the voice, and for the agent.
struct VoiceSprings {
    private(set) var radius = Spring(0.43), glow = Spring(0), comet = Spring(0), level = Spring(0)
    /// Where the comet is, in turns.
    private(set) var head = 0.0

    struct Goal {
        var level = 0.0, radius = 0.43, glow = 0.0, comet = 0.0
    }

    mutating func move(to goal: Goal, over seconds: Double, isCalm: Bool) {
        let isNew = glow.value <= 0.002                                       // nothing is drawn below that
        head = (head + seconds * 0.82).truncatingRemainder(dividingBy: 1)
        level.move(to: goal.level, speed: 24, over: seconds)
        glow.move(to: goal.glow, speed: 5, over: seconds)
        guard goal.glow > 0 else { return }                                   // it goes out as what it is
        if isCalm || isNew {
            // A comet starts on its ring. The voice grows out of the middle, where there is nothing else.
            comet = Spring(goal.comet)
            radius = Spring(isCalm || goal.comet > 0 ? goal.radius : 0.43)
        } else {
            radius.move(to: goal.radius, speed: 5, over: seconds)
            comet.move(to: goal.comet, speed: 6, over: seconds)
        }
    }
}

public enum StageLayout {
    /// The room inside the standing ring, for the words somebody says. In points from the top left corner.
    public static func words(in size: CGSize) -> CGRect {
        let pose = Pose.standing, seen = max(pose.height, pose.width * size.height / size.width)
        let radius = 0.635 * size.height / seen
        let middle = CGPoint(x: size.width / 2, y: size.height * (0.5 - (pose.lift - pose.aim) / seen - pose.camera.rise))
        return CGRect(x: middle.x - radius * 0.84, y: middle.y - radius * 0.75, width: radius * 1.68, height: radius * 1.5)
    }
}
