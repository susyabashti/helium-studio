import HeliumStage
import SwiftUI

/// What goes on the wall: the stage and the words in it, and the corners while somebody moves them.
struct WallView: View {
    let studio: Studio
    let conversation: Conversation
    let projector: Projector

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isCovering = projector.screen?.isStudio == true
        Stage(studio: studio, input: input)
            .overlay { Words(conversation: conversation, isShown: conversation.isListening, look: studio.look, wall: projector.corners) }
            .overlay {
                GeometryReader { wall in CornerHandles(projector: projector, light: CGRect(origin: .zero, size: wall.size), view: wall.size) }
                    .opacity(projector.showsCorners ? 1 : 0)
            }
            .overlay(alignment: .bottom) {
                if isCovering {
                    Text("Press Esc to go back")
                        .font(.system(size: 15, weight: .medium))
                        .padding(.horizontal, 20)
                        .frame(height: 50)
                        .glassEffect(.regular, in: .capsule)
                        .padding(.bottom, 28)
                        .opacity(projector.showsCorners ? 1 : 0)
                }
            }
            .animation(.smooth(duration: projector.showsCorners ? 0.25 : 0.9), value: projector.showsCorners)
            .background(.black)
            .ignoresSafeArea()
            .preferredColorScheme(.dark)
    }

    private var input: StageInput {
        var input = projector.input(studio, conversation)
        input.wall = projector.corners
        input.isCalm = reduceMotion
        return input
    }
}

extension Projector {
    /// The stage as the wall shows it.
    func input(_ studio: Studio, _ conversation: Conversation) -> StageInput {
        var input = studio.stage
        input.view = .ring
        (input.brightness, input.motion) = (brightness, motion)
        input.attention = conversation.attention
        input.voice = { [level = conversation.ear.level] in level.value }
        return input
    }
}

// MARK: - The room

/// A room to look at while you fit the picture. The stage draws its wall and the light on it, and this puts the furniture in front.
struct Room: View {
    private static let size = CGSize(width: 1600, height: 900)
    /// The part of the wall between the furniture, the middle of which is where a projector points.
    private static let clear = CGRect(x: 416, y: 104, width: 768, height: 432)

    var body: some View {
        GeometryReader { window in
            let scale = Self.scale(in: window.size)
            Image("Room")
                .resizable()
                .frame(width: Self.size.width * scale, height: Self.size.height * scale)
                .position(x: window.size.width / 2, y: window.size.height / 2)
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static func scale(in window: CGSize) -> CGFloat { max(window.width / size.width, window.height / size.height) }

    /// Where the light of the projector falls. It is as wide for its height as the projector's own picture.
    static func light(of screen: CGSize, in window: CGSize) -> CGRect {
        let scale = scale(in: window), panel: CGFloat = StageLayout.hasRoomForSteps(in: window) ? ProjectorPanel.width + 48 : 24
        let ceiling = (window.height - size.height * scale) / 2, top = max(ceiling + clear.minY * scale, 60), bottom = max(ceiling + clear.maxY * scale, top + 60)
        let fit = min(clear.width * scale / screen.width, (window.width - 2 * panel) / screen.width, (bottom - top) / screen.height)
        return CGRect(x: (window.width - screen.width * fit) / 2, y: (top + bottom - screen.height * fit) / 2, width: screen.width * fit, height: screen.height * fit)
    }
}

// MARK: - The panel

/// Where the picture goes, and how it looks there.
struct ProjectorPanel: View {
    @Bindable var projector: Projector

    static let width: CGFloat = 236

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                target
                if projector.screens.count < 2 {
                    Text("Connect a projector with a cable or AirPlay, or fill this display.")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Button(action: projector.toggle) {
                Text(projector.isOn ? "Stop" : projector.screen?.isStudio == false ? "Project" : "Fill This Display").frame(maxWidth: .infinity)
            }
            .buttonStyle(WideButton(isStrong: !projector.isOn))
            .disabled(projector.screen == nil)

            slider("Brightness", $projector.brightness, in: Projector.brightness)
            slider("Motion", $projector.motion, in: Projector.motion)

            Button { projector.corners = .full } label: { Text("Reset Corners").frame(maxWidth: .infinity) }
                .buttonStyle(WideButton(isStrong: false))
                .disabled(projector.corners == .full)
        }
        .font(.system(size: 14))
        .padding(18)
        .frame(width: Self.width)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Projector")
    }

    /// The name of the screen. With more than one, it is a menu.
    @ViewBuilder
    private var target: some View {
        let name = Text(projector.screen?.name ?? "No screen").font(.system(size: 17, weight: .semibold)).lineLimit(1)
        if projector.screens.count > 1 {
            Menu {
                ForEach(projector.screens) { screen in
                    Toggle(screen.name, isOn: Binding { projector.screen == screen } set: { _ in projector.pick(screen) })
                }
            } label: {
                HStack(spacing: 5) {
                    name
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Screen")
            .accessibilityValue(projector.screen?.name ?? "")
        } else {
            name
        }
    }

    private func slider(_ name: LocalizedStringKey, _ value: Binding<Double>, in range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).foregroundStyle(.secondary)
            Slider(value: value.holdingOn, in: range) { Text(name) }
                .labelsHidden()
                .controlSize(.small)
                .tint(.white)
        }
    }
}

private extension Double {
    /// It holds on for a moment at 1, where the picture is as designed.
    ///
    /// SwiftUI may ask a slider for its value from another thread while something moves. A `Binding` made of closures belongs to
    /// the main thread and ends the app then, and a path to a property doesn't.
    nonisolated var holdingOn: Double {
        get { self }
        set { self = abs(newValue - 1) < 0.04 ? 1 : newValue }
    }
}

private struct WideButton: ButtonStyle {
    let isStrong: Bool

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.medium)
            .foregroundStyle(isStrong ? .black : .white)
            .frame(height: 38)
            .background(.white.opacity(isStrong ? configuration.isPressed ? 0.8 : 0.95 : configuration.isPressed ? 0.2 : 0.11), in: .capsule)
            .contentShape(.capsule)
            .opacity(isEnabled ? 1 : 0.4)
    }
}
