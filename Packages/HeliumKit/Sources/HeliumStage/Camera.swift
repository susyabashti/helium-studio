import CoreGraphics
import simd

/// Looks at the ring from a distance and an angle, and always leaves room for all of it.
struct Camera {
    /// Radians.
    var pitch: Double
    var yaw: Double
    /// The height the camera looks at.
    var aim: Double
    /// How much of the world has to fit, across and down.
    var width: Double
    var height: Double
    /// Slides the picture up without turning the camera, as a fraction of its height.
    var rise: Double
    /// Slides it to the right, as a fraction of its width.
    var slide = 0.0

    /// On a wall there is nothing else to leave room for but the soft edges of the picture, so the ring fills more of it.
    mutating func hang(by way: Double) {
        height *= 1 - 0.14 * way
        width *= 1 + 0.19 * way
        rise *= 1 - way
    }

    private static let fieldOfView = 24 * Double.pi / 180

    /// It looks at a point a little in front of the middle of the ring.
    private static let nearer = 0.04

    /// How much is seen at a distance of 1, from top to bottom.
    static let opening = 2 * tan(fieldOfView / 2)

    /// How much of an upright plane through the middle of the ring is seen from straight ahead, from top to bottom.
    static func seen(height: Double) -> Double { height + nearer * opening }

    struct View {
        var viewProjection: simd_float4x4
        var eye: SIMD3<Float>
        var distance: Float
    }

    func view(aspect: Double) -> View {
        let zoom = 1 / tan(Self.fieldOfView / 2), distance = max(height, width / aspect) / 2 * zoom
        let (sp, cp, sy, cy) = (sin(pitch), cos(pitch), sin(yaw), cos(yaw))
        let back = SIMD3(cp * sy, sp, cp * cy), right = SIMD3(cy, 0, -sy), up = SIMD3(-sp * sy, cp, -sp * cy)
        let eye = SIMD3(0, aim, Self.nearer) + distance * back
        let view = simd_double4x4(rows: [
            SIMD4(right, -dot(right, eye)), SIMD4(up, -dot(up, eye)), SIMD4(back, -dot(back, eye)), SIMD4(0, 0, 0, 1),
        ])
        let near = 0.1, far = 60.0
        let projection = simd_double4x4(rows: [
            SIMD4(zoom / aspect, 0, -2 * slide, 0), SIMD4(0, zoom, -2 * rise, 0),
            SIMD4(0, 0, far / (near - far), near * far / (near - far)), SIMD4(0, 0, -1, 0),
        ])
        let both = projection * view
        return View(
            viewProjection: simd_float4x4(SIMD4<Float>(both.columns.0), SIMD4<Float>(both.columns.1), SIMD4<Float>(both.columns.2), SIMD4<Float>(both.columns.3)),
            eye: SIMD3<Float>(eye), distance: Float(distance)
        )
    }
}

/// Moves toward a goal the way a weight on a damped spring does.
struct Spring {
    var value: Double
    var velocity = 0.0

    init(_ value: Double) { self.value = value }

    mutating func move(to goal: Double, speed: Double, damping: Double = 1, over seconds: Double) {
        let steps = max(1, (seconds / 0.008).rounded(.up)), h = seconds / steps
        for _ in 0..<Int(steps) {
            velocity += (speed * speed * (goal - value) - 2 * damping * speed * velocity) * h
            value += velocity * h
        }
    }
}
