import AppKit
import HeliumStage
import SwiftUI

/// The four corners of the picture, to be dragged to where the wall is. They are on the wall itself, and in the room the studio draws.
struct CornerHandles: View {
    let projector: Projector
    /// Where the light of the projector falls in this view.
    let light: CGRect
    /// How large the view is.
    let view: CGSize

    @State private var hovered: Corners.Name?

    /// Large enough to be seen on a wall.
    private var size: CGFloat { max(light.width / 90, 16) }

    var body: some View {
        let corners = projector.corners, isWorking = hovered != nil || projector.held != nil
        ZStack(alignment: .topLeading) {
            outline(of: corners.within(light))
                .stroke(.white.opacity(isWorking ? 0.7 : 0.3), style: StrokeStyle(lineWidth: size / 16, lineCap: .round, dash: [size * 0.3, size * 0.4]))
                .animation(.smooth(duration: 0.3), value: isWorking)
                .allowsHitTesting(false)
            ForEach(Corners.Name.allCases, id: \.self) { name in
                let isHeld = projector.held == name
                Circle()
                    .fill(.white.opacity(isHeld ? 1 : 0.16))
                    .strokeBorder(.white, lineWidth: size / 11)
                    .frame(width: size, height: size)
                    .scaleEffect(hovered == name || isHeld ? 1.3 : 1)
                    .animation(.smooth(duration: 0.2), value: hovered)
                    .animation(.smooth(duration: 0.2), value: isHeld)
                    .frame(width: size * 2.75, height: size * 2.75)
                    .overlay { Grip(projector: projector, name: name, light: light.size) { hovered = $0 ? name : hovered == name ? nil : hovered } }
                    .position(place(corners.within(light)[name]))
                    .accessibilityElement()
                    .accessibilityLabel(name.title)
                    .accessibilityValue("\(Int((corners[name].x * 100).rounded())) percent across, \(Int((corners[name].y * 100).rounded())) percent down")
                    .accessibilityActions {
                        ForEach(Direction.allCases, id: \.self) { way in
                            Button(way.title) { projector.corners = corners.moving(name, to: corners[name] + way.step * 0.01) }
                        }
                    }
            }
        }
    }

    /// On the wall the corners start where the light ends, and a handle has to stay in sight.
    private func place(_ point: SIMD2<Double>) -> CGPoint {
        let edge = size * 0.8
        return CGPoint(x: min(max(point.x, edge), view.width - edge), y: min(max(point.y, edge), view.height - edge))
    }

    private func outline(of corners: Corners) -> Path {
        Path { path in
            path.addLines(Corners.Name.allCases.map { CGPoint(x: corners[$0].x, y: corners[$0].y) })
            path.closeSubpath()
        }
    }

    private enum Direction: CaseIterable {
        case left, right, up, down

        var title: LocalizedStringKey {
            switch self { case .left: "Move Left"; case .right: "Move Right"; case .up: "Move Up"; case .down: "Move Down" }
        }

        var step: SIMD2<Double> {
            switch self { case .left: [-1, 0]; case .right: [1, 0]; case .up: [0, -1]; case .down: [0, 1] }
        }
    }
}

private extension Corners.Name {
    var title: LocalizedStringKey {
        switch self { case .topLeft: "Top left corner"; case .topRight: "Top right corner"; case .bottomRight: "Bottom right corner"; case .bottomLeft: "Bottom left corner" }
    }
}

/// Takes hold of one corner. The projector's window never has the keyboard, so this listens to the mouse by itself.
private struct Grip: NSViewRepresentable {
    let projector: Projector
    let name: Corners.Name
    let light: CGSize
    let onHover: (Bool) -> Void

    func makeNSView(context: Context) -> Surface { Surface(self) }
    func updateNSView(_ view: Surface, context: Context) { view.grip = self }

    final class Surface: NSView {
        var grip: Grip
        /// Where the pointer and the corners were when the button went down.
        private var start: (pointer: CGPoint, corners: Corners)?

        init(_ grip: Grip) {
            self.grip = grip
            super.init(frame: .zero)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .cursorUpdate, .inVisibleRect], owner: self))
            setAccessibilityElement(false)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            start = (event.locationInWindow, grip.projector.corners)
            grip.projector.held = grip.name
            grip.projector.touch()
            NSCursor.closedHand.set()
        }

        override func mouseDragged(with event: NSEvent) {
            guard let start else { return }
            let point = event.locationInWindow, way = SIMD2((point.x - start.pointer.x) / grip.light.width, (start.pointer.y - point.y) / grip.light.height)
            grip.projector.corners = start.corners.moving(grip.name, to: start.corners[grip.name] + way)
        }

        override func mouseUp(with event: NSEvent) {
            start = nil
            grip.projector.touch()
            NSCursor.openHand.set()
        }

        override func mouseEntered(with event: NSEvent) { grip.onHover(true) }
        override func mouseExited(with event: NSEvent) { grip.onHover(false) }
        override func cursorUpdate(with event: NSEvent) { (start == nil ? NSCursor.openHand : .closedHand).set() }
    }
}
