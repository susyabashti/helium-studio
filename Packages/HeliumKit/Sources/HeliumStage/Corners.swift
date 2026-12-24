import CoreGraphics
import simd

/// Where the four corners of the picture are, as fractions of what it is shown on, from the top left.
///
/// A projector that doesn't face the wall throws a crooked picture. With its corners in the right places it is straight again.
public struct Corners: Hashable, Codable, Sendable {
    public var topLeft, topRight, bottomRight, bottomLeft: SIMD2<Double>

    /// All of it.
    public static let full = Corners(CGRect(x: 0, y: 0, width: 1, height: 1))

    public init(_ frame: CGRect) {
        topLeft = [frame.minX, frame.minY]
        topRight = [frame.maxX, frame.minY]
        bottomRight = [frame.maxX, frame.maxY]
        bottomLeft = [frame.minX, frame.maxY]
    }

    /// Once around, like the hands of a clock.
    public enum Name: Int, CaseIterable, Sendable { case topLeft, topRight, bottomRight, bottomLeft }

    public subscript(name: Name) -> SIMD2<Double> {
        get {
            switch name { case .topLeft: topLeft; case .topRight: topRight; case .bottomRight: bottomRight; case .bottomLeft: bottomLeft }
        }
        set {
            switch name { case .topLeft: topLeft = newValue; case .topRight: topRight = newValue; case .bottomRight: bottomRight = newValue; case .bottomLeft: bottomLeft = newValue }
        }
    }

    private func map(_ change: (SIMD2<Double>, Name) -> SIMD2<Double>) -> Corners {
        var corners = self
        for name in Name.allCases { corners[name] = change(self[name], name) }
        return corners
    }

    /// The same corners on something that takes up only this part of the view.
    public func within(_ frame: CGRect) -> Corners { map { point, _ in SIMD2(frame.minX, frame.minY) + point * SIMD2(frame.width, frame.height) } }

    /// Part of the way to other corners.
    func moved(toward other: Corners, by way: Double) -> Corners { map { point, name in point + (other[name] - point) * way } }

    /// Moves a corner as far as it can go. It stays where there is light, and the picture never folds over.
    public func moving(_ name: Name, to point: SIMD2<Double>) -> Corners {
        let goal = point.clamped(lowerBound: .zero, upperBound: .one)
        func moved(by way: Double) -> Corners {
            var corners = self
            corners[name] += (goal - self[name]) * way
            return corners
        }
        if moved(by: 1).isSound { return moved(by: 1) }
        var way = 0.0..<1.0
        for _ in 0..<16 {
            let middle = (way.lowerBound + way.upperBound) / 2
            way = moved(by: middle).isSound ? middle..<way.upperBound : way.lowerBound..<middle
        }
        return moved(by: way.lowerBound)
    }

    /// No corner points inward, and none of them is nearly flat.
    var isSound: Bool {
        let points = Name.allCases.map { self[$0] }
        return points.indices.allSatisfy { index in
            let point = points[index], next = points[(index + 1) % 4], one = next - point, other = points[(index + 2) % 4] - next
            return one.x * other.y - one.y * other.x > 0.02
        }
    }

    /// How large the picture is on a view of this size. Where it is crooked, opposite sides differ, and this is the middle.
    public func size(on view: CGSize) -> CGSize {
        func length(_ from: Name, _ to: Name) -> CGFloat { hypot((self[to].x - self[from].x) * view.width, (self[to].y - self[from].y) * view.height) }
        return CGSize(width: (length(.topLeft, .topRight) + length(.bottomLeft, .bottomRight)) / 2, height: (length(.topLeft, .bottomLeft) + length(.topRight, .bottomRight)) / 2)
    }

    /// Takes a point of the picture to its place in the view. Both go from 0 to 1, and the third number is what to divide by.
    public var toView: simd_double3x3 {
        let (a, b, c, d) = (topLeft, topRight, bottomRight, bottomLeft), one = b - c, other = d - c, twist = a - b + c - d
        let scale = one.x * other.y - other.x * one.y
        let g = (twist.x * other.y - other.x * twist.y) / scale, h = (one.x * twist.y - twist.x * one.y) / scale
        return simd_double3x3(SIMD3(b - a + g * b, g), SIMD3(d - a + h * d, h), SIMD3(a, 1))
    }
}

extension CGSize {
    /// How wide it is for its height.
    var aspect: CGFloat { width / height }
}
