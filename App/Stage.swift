import HeliumSong
import HeliumSound
import HeliumStage
import SwiftUI
import simd

/// The 3D stage, or the reason there isn't one.
struct Stage: View {
    let studio: Studio
    let input: StageInput

    @State private var failure: String?

    var body: some View {
        if let failure {
            ContentUnavailableView("The stage can’t be drawn", systemImage: "circle.slash", description: Text(failure))
        } else {
            StageHost(clock: studio.clock, hand: studio.hand, input: input) { failure = $0 }
        }
    }
}

private struct StageHost: NSViewRepresentable {
    let clock: SongClock
    let hand: StageHand
    let input: StageInput
    let onFailure: @MainActor (String) -> Void

    func makeNSView(context: Context) -> NSView {
        do {
            let view = try StageView(hand: hand) { [clock] in clock.read(at: $0) }
            view.input = input
            return view
        } catch {
            Task { onFailure(error.localizedDescription) }
            return NSView()
        }
    }

    func updateNSView(_ view: NSView, context: Context) {
        (view as? StageView)?.input = input
    }
}

// MARK: - The words on the stage

/// What somebody says, in the middle of the standing ring, or wherever another look makes room for it.
struct Words: View {
    let conversation: Conversation
    let isShown: Bool
    /// Every look has its own place for them.
    let look: Look
    /// Where the picture hangs, if it is on a wall. The words hang there with it.
    var wall: Corners?

    /// The same word stays the same when another one goes or is put right, so it only moves over.
    private struct Word: Identifiable {
        struct ID: Hashable { var letters: String, count: Int }
        var id: ID
        var text: Substring
    }

    var body: some View {
        GeometryReader { view in
            let picture = (wall ?? .full).size(on: view.size), room = StageLayout.words(in: picture, onWall: wall != nil, look: look), size = letterSize(in: room)
            Lines(gap: size * 0.26, height: size * 1.16) {
                ForEach(words) { word in
                    Text(word.text)
                        .transition(.blurReplace.combined(with: .offset(y: size * 0.18)))
                }
            }
            .font(.system(size: size, weight: .semibold))
            .tracking(-0.022 * size)
            .frame(width: room.width, height: room.height)
            .position(x: room.midX, y: room.midY)
            .frame(width: picture.width, height: picture.height)
            .projectionEffect(wall.map { ProjectionTransform($0, of: picture, on: view.size) } ?? ProjectionTransform())
            .animation(.smooth(duration: 0.4), value: conversation.words)
        }
        .foregroundStyle(.white)
        .opacity(isShown ? 1 : 0)
        .blur(radius: isShown ? 0 : 14)
        .scaleEffect(isShown ? 1 : 0.9)
        .animation(.smooth(duration: 0.45), value: isShown)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(conversation.words)
        .accessibilityHidden(!isShown)
    }

    private var words: [Word] {
        var counts: [String: Int] = [:]
        return conversation.words.split(separator: " ").map { word in
            let letters = word.lowercased().filter { $0.isLetter || $0.isNumber }
            counts[letters, default: 0] += 1
            return Word(id: .init(letters: letters, count: counts[letters]!), text: word)
        }
    }

    /// As large as there is room for. It changes in steps, so the words don't shrink with every new one.
    private func letterSize(in room: CGRect) -> CGFloat {
        let letters = CGFloat((conversation.words.count / 24 + 1) * 24)
        return max(min(sqrt(room.width * room.height * 0.62 / (letters * 0.62)), room.height * 0.17), 15)
    }
}

/// Words in centred lines, in the middle of the room there is.
private struct Lines: Layout {
    var gap: CGFloat
    var height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var lines: [(words: [(LayoutSubview, CGFloat)], width: CGFloat)] = []
        for word in subviews {
            let width = word.sizeThatFits(.unspecified).width
            if let line = lines.last, line.width + gap + width <= bounds.width {
                lines[lines.count - 1].words.append((word, width))
                lines[lines.count - 1].width += gap + width
            } else {
                lines.append(([(word, width)], width))
            }
        }
        var y = bounds.midY - CGFloat(lines.count - 1) * height / 2
        for line in lines {
            var x = bounds.midX - line.width / 2
            for (word, width) in line.words {
                word.place(at: CGPoint(x: x, y: y), anchor: .leading, proposal: .unspecified)
                x += width + gap
            }
            y += height
        }
    }
}

private extension ProjectionTransform {
    /// Takes something as large as the picture to its place on the wall.
    init(_ corners: Corners, of picture: CGSize, on view: CGSize) {
        let all = simd_double3x3(diagonal: [view.width, view.height, 1]) * corners.toView * simd_double3x3(diagonal: [1 / picture.width, 1 / picture.height, 1])
        self.init()
        (m11, m12, m13) = (all.columns.0.x, all.columns.0.y, all.columns.0.z)
        (m21, m22, m23) = (all.columns.1.x, all.columns.1.y, all.columns.1.z)
        (m31, m32, m33) = (all.columns.2.x, all.columns.2.y, all.columns.2.z)
    }
}
