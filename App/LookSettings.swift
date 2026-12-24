import HeliumSong
import SwiftUI

/// The settings: what the stage looks like. A click changes it at once, in the window behind this one and on the wall.
struct LookSettings: View {
    let studio: Studio

    /// The one under the pointer tells what it is. Otherwise the chosen one does.
    @State private var pointed: Look?
    @FocusState private var isFocused: Bool

    private var told: Look { pointed ?? studio.look }

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 14) {
                ForEach(Look.allCases) { look in
                    LookCard(look: look, isChosen: look == studio.look) { studio.show(look) }
                        .onHover { isOver in
                            if isOver { pointed = look } else if pointed == look { pointed = nil }
                        }
                }
            }
            Text(told.about)
                .foregroundStyle(.secondary)
                .contentTransition(.opacity)
                .animation(.smooth(duration: 0.25), value: told)
                .accessibilityHidden(true)
        }
        .padding(EdgeInsets(top: 20, leading: 28, bottom: 24, trailing: 28))
        .fixedSize()
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onMoveCommand { way in
            switch way {
            case .left: studio.show(studio.look.next(-1))
            case .right: studio.show(studio.look.next())
            default: break
            }
        }
        .onAppear { isFocused = true }
        .onChange(of: studio.look) { pointed = nil }                           // what was just chosen is what matters now
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .containerBackground(.thickMaterial, for: .window)
        .preferredColorScheme(.dark)
    }
}

/// A look at one of its best moments. `helium-lab covers` draws these pictures.
private struct LookCard: View {
    let look: Look
    let isChosen: Bool
    let choose: () -> Void

    @State private var isHovered = false

    private static let corner: CGFloat = 16, gap: CGFloat = 5

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 12) {
                Image("Looks/\(look.rawValue)")
                    .clipShape(.rect(cornerRadius: Self.corner))
                    .overlay { RoundedRectangle(cornerRadius: Self.corner).strokeBorder(.white.opacity(isHovered ? 0.35 : 0.1)) }
                    .overlay {
                        RoundedRectangle(cornerRadius: Self.corner + Self.gap)
                            .strokeBorder(.white, lineWidth: 2.5)
                            .padding(-Self.gap)
                            .scaleEffect(isChosen ? 1 : 0.95)
                            .opacity(isChosen ? 1 : 0)
                    }
                Text(look.name)
                    .fontWeight(isChosen ? .semibold : .regular)
                    .foregroundStyle(isChosen ? .primary : .secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.smooth(duration: 0.2), value: isHovered)
        .animation(.smooth(duration: 0.3), value: isChosen)
        .accessibilityLabel(look.name)
        .accessibilityHint(look.about)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

extension NSWindow {
    /// This is what SwiftUI calls the window with the settings.
    var isSettings: Bool { identifier?.rawValue == "com_apple_SwiftUI_Settings_window" }

    /// The window that Helium is about. All others are panels, or the settings.
    var isStudio: Bool { canBecomeMain && !isSettings }
}
