import AppKit
import HeliumSong
import HeliumStage
import SwiftUI

/// Where the hand meets the notes, and the sound files. It lies over all of the lanes, and draws nothing.
struct NoteSurface: NSViewRepresentable {
    let editor: NoteEditor
    let sight: Sight
    let layout: TimelineLayout
    /// The lanes that can be opened.
    let lanes: Set<Lane>

    /// The first and the last note can be taken hold of from a little outside of the lanes.
    static let margin: CGFloat = 8

    func makeNSView(context: Context) -> Surface { Surface(self) }
    func updateNSView(_ view: Surface, context: Context) { view.surface = self }

    final class Surface: NSView {
        var surface: NoteSurface
        /// What the hand is doing.
        private var hand: Hand?
        /// The last click opened a lane. A second one that follows quickly means nothing else.
        private var hasOpened = false

        private enum Hand {
            case dragging(from: CGPoint)
            /// Moves what plays of a sound file.
            case sliding(from: CGPoint)
            /// Selects everything between two corners, and what was selected before.
            case framing(from: CGPoint, with: Set<Int>)
        }

        init(_ surface: NoteSurface) {
            self.surface = surface
            super.init(frame: .zero)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeInKeyWindow, .mouseMoved, .cursorUpdate, .inVisibleRect], owner: self))
            setAccessibilityElement(false)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override var isFlipped: Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        private var editor: NoteEditor { surface.editor }
        private var layout: TimelineLayout { surface.layout.showing(surface.sight.page(at: Sight.now)) }

        /// In the coordinates of the window's content, like the layout.
        private func place(_ event: NSEvent) -> CGPoint {
            let point = convert(event.locationInWindow, from: nil)
            return CGPoint(x: point.x + layout.frame.minX - NoteSurface.margin, y: point.y + layout.frame.minY)
        }

        // MARK: - What is where

        private func lane(at point: CGPoint) -> Lane? { surface.lanes.first { layout.lane($0).minY <= point.y && point.y < layout.lane($0).maxY } }

        private func note(at point: CGPoint) -> (index: Int, grip: NoteEditor.Grip)? {
            guard let lane = editor.lane, let rows = editor.rows else { return nil }
            let height = layout.rowHeight(rows.span, in: lane)
            for index in editor.notes.indices.reversed() {
                let note = editor.notes[index], y = layout.y(ofRow: Double(rows.row(of: note)), rows.span, in: lane)
                guard abs(point.y - y) <= max(height / 2, 5) else { continue }
                // A note that goes past the end is at the start as well.
                for start in [layout.x(of: note.beat), layout.x(of: note.beat - editor.beats)] {
                    let width = max(layout.width(of: note.length), 8), end = start + width
                    guard point.x >= start - 2, point.x <= end + 4 else { continue }
                    return (index, rows.hasLengths && point.x > end - min(7, width * 0.35) ? .stretch : .move)
                }
            }
            return nil
        }

        private func notes(from a: CGPoint, to b: CGPoint) -> Set<Int> {
            guard let lane = editor.lane, let rows = editor.rows else { return [] }
            let frame = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)), height = layout.rowHeight(rows.span, in: lane)
            return Set(editor.notes.indices.filter { index in
                let note = editor.notes[index], y = layout.y(ofRow: Double(rows.row(of: note)), rows.span, in: lane)
                return frame.intersects(CGRect(x: layout.x(of: note.beat), y: y - height / 2, width: layout.width(of: note.length), height: height))
            })
        }

        // MARK: - The mouse

        override func mouseDown(with event: NSEvent) {
            let point = place(event), adding = event.modifierFlags.contains(.shift)
            if event.clickCount == 1 { hasOpened = false }
            guard !hasOpened, let lane = lane(at: point) else { return }
            guard lane == editor.lane, let rows = editor.rows else {
                if lane == editor.lane, editor.clip != nil {
                    hand = .sliding(from: point)
                    return NSCursor.closedHand.set()
                }
                hasOpened = true
                return editor.open(lane)
            }
            if let (index, grip) = note(at: point) {
                if event.clickCount == 2 { return editor.remove([index]) }
                editor.grab(index, grip, adding: adding)
                hand = .dragging(from: point)
            } else if event.clickCount == 2 {
                // Keep the button down to say how long the note is.
                editor.add(at: layout.beat(at: point.x), row: Int(layout.row(at: point.y, rows.span, in: lane).rounded()))
                if rows.hasLengths, let new = editor.selection.first {
                    editor.grab(new, .stretch)
                    hand = .dragging(from: point)
                }
            } else {
                if !adding { editor.select([]) }
                hand = .framing(from: point, with: editor.selection)
            }
        }

        override func mouseDragged(with event: NSEvent) {
            let point = place(event)
            if case .sliding(let start) = hand { return editor.slide(beats: layout.beats(in: point.x - start.x), isFree: event.modifierFlags.contains(.command)) }
            guard let lane = editor.lane, let rows = editor.rows else { return }
            switch hand {
            case .dragging(let start):
                editor.pull(
                    beats: layout.beats(in: point.x - start.x), rows: Int(((point.y - start.y) / layout.rowHeight(rows.span, in: lane)).rounded()),
                    isFree: event.modifierFlags.contains(.command), copies: event.modifierFlags.contains(.option)
                )
            case .framing(let start, let before):
                editor.frame = CGRect(x: min(start.x, point.x), y: min(start.y, point.y), width: abs(start.x - point.x), height: abs(start.y - point.y))
                editor.select(before.union(notes(from: start, to: point)))
            case .sliding, nil: break
            }
        }

        override func mouseUp(with event: NSEvent) {
            switch hand {
            case .dragging: editor.letGo(adding: event.modifierFlags.contains(.shift))
            case .sliding: editor.letGoOfClip()
            case .framing, nil: break
            }
            (hand, editor.frame) = (nil, nil)
            point(event)
        }

        /// A long section has more beats than there is room for.
        override func scrollWheel(with event: NSEvent) {
            guard surface.sight.isPaged, hand == nil else { return super.scrollWheel(with: event) }
            surface.sight.scroll(by: -(abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY) * (event.hasPreciseScrollingDeltas ? 1 : 12))
        }

        // MARK: - The pointer

        override func mouseMoved(with event: NSEvent) { point(event) }
        override func cursorUpdate(with event: NSEvent) { point(event) }

        private func point(_ event: NSEvent) {
            let point = place(event), isEnd = note(at: point)?.grip == .stretch, isClip = editor.clip != nil && lane(at: point) == editor.lane
            (isEnd ? NSCursor.resizeLeftRight : isClip ? .openHand : .arrow).set()
        }
    }
}

/// The rows of the open track, and which of its notes are selected.
@Animatable
struct OpenLane: View {
    @AnimatableIgnored let editor: NoteEditor
    @AnimatableIgnored let rows: NoteRows
    /// The beats that can be seen.
    @AnimatableIgnored let window: SongSheet.Window
    var middle: Double
    var count: Double

    /// Room for the names of the rows, on both sides so that the middle stays where it is.
    static let margin: CGFloat = 72

    init(editor: NoteEditor, rows: NoteRows, span: NoteRows.Span, window: SongSheet.Window) {
        (self.editor, self.rows, self.window, middle, count) = (editor, rows, window, span.middle, span.count)
    }

    var body: some View {
        let notes = editor.notes, selection = editor.selection
        Canvas { context, size in
            let lane = CGRect(x: Self.margin, y: 0, width: size.width - 2 * Self.margin, height: size.height)
            let height = TimelineLayout.rowHeight(NoteRows.Span(middle: middle, count: count), in: size.height)
            func y(_ row: Int) -> CGFloat { lane.midY - (Double(row) + 0.5 - middle) * height }

            for row in rows.range where abs(y(row) - lane.midY) < lane.height / 2 - height * 0.4 {
                if !rows.isDark(row) { context.fill(Path(CGRect(x: lane.minX, y: y(row) - height / 2 + 0.5, width: lane.width, height: height - 1)), with: .color(.white.opacity(0.028))) }
                guard let name = rows.name(of: row) else { continue }
                context.draw(Text(name).font(.system(size: 11)).foregroundStyle(.secondary), at: CGPoint(x: lane.minX - 10, y: y(row)), anchor: .trailing)
            }
            // The bars have lines of their own. The finest ones are only there where there is room between them.
            let pace = lane.width / window.span
            for step in Int((window.start / NoteEditor.grid).rounded(.up))...Int(window.end / NoteEditor.grid) where !step.isMultiple(of: 16) && (step.isMultiple(of: 4) || pace > 24) {
                let beat = Double(step) * NoteEditor.grid, x = window.x(of: beat, in: lane)
                guard beat > 0, beat < editor.beats else { continue }
                context.fill(Path(CGRect(x: x - 0.5, y: lane.midY - count * height / 2, width: 1, height: count * height)), with: .color(.white.opacity(step.isMultiple(of: 4) ? 0.07 : 0.025)))
            }
            if editor.beats > window.span + 0.01 { context.clip(to: Path(lane.insetBy(dx: -4, dy: 0))) }
            for index in selection where notes.indices.contains(index) {
                let note = notes[index], tall = min(height * 0.96, 17)
                let outline = CGRect(x: window.x(of: note.beat, in: lane), y: y(rows.row(of: note)) - tall / 2, width: note.length * pace, height: tall).insetBy(dx: -2.5, dy: 0)
                context.stroke(Path(roundedRect: outline, cornerRadius: tall / 2), with: .color(.white), lineWidth: 1.5)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
