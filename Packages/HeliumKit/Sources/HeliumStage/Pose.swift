import CoreGraphics
import simd

/// How the ring is held, and from where it is seen.
struct Pose {
    /// Degrees. The ring lies flat at 0 and faces you at 90.
    var stand = 0.0
    /// 1 when the tracks have drawn aside to make room for words.
    var open = 0.0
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

    var camera: Camera { Camera(pitch: pitch * .pi / 180, yaw: yaw * .pi / 180, aim: aim, width: width, height: height, rise: 0.022) }

    /// Turns the ring about its left-to-right axis.
    var ring: simd_float3x3 {
        let angle = Float(stand * .pi / 180)
        return simd_float3x3([1, 0, 0], [0, sin(angle), -cos(angle)], [0, cos(angle), sin(angle)])
    }
}

/// A pose on its way to another one. It is one movement, though not everything in it arrives at the same time.
struct PoseSprings {
    private var stand, open, lift, pitch, yaw, width, height, aim, fog: Spring

    init(_ pose: Pose, pitch: Double, yaw: Double) {
        (stand, open, lift) = (Spring(pose.stand), Spring(pose.open), Spring(pose.lift))
        (self.pitch, self.yaw) = (Spring(pitch), Spring(yaw))
        (width, height, aim, fog) = (Spring(pose.width), Spring(pose.height), Spring(pose.aim), Spring(pose.fog))
    }

    var value: Pose {
        Pose(
            stand: stand.value, open: open.value, lift: lift.value, pitch: pitch.value, yaw: yaw.value,
            width: width.value, height: height.value, aim: aim.value, fog: fog.value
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
        lift.move(to: goal.lift, speed: 4.4, over: seconds)
        pitch.move(to: goal.pitch, speed: turning, over: seconds)
        yaw.move(to: goal.yaw, speed: turning, over: seconds)
        width.move(to: goal.width, speed: 3.8, over: seconds)
        height.move(to: goal.height, speed: 3.8, over: seconds)
        aim.move(to: goal.aim, speed: 3.8, over: seconds)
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
        head = (head + seconds * 0.82).truncatingRemainder(dividingBy: 1)
        level.move(to: goal.level, speed: 24, over: seconds)
        glow.move(to: goal.glow, speed: 5, over: seconds)
        if isCalm {
            (radius.value, comet.value) = (goal.radius, goal.comet)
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
