import HeliumSong
import HeliumSound
import HeliumStage
import SwiftUI

struct ContentView: View {
    let studio: Studio
    @Binding var isConnecting: Bool

    @AppStorage("hasMetAgent", store: Studio.settings) private var hasMetAgent = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The controls step aside when the pointer rests and nothing has changed for a while.
    @State private var isResting = false
    @State private var activity = 0

    var body: some View {
        Stage(clock: studio.clock, input: input)
            .ignoresSafeArea()
            .overlay(alignment: .bottom) {
                GlassEffectContainer {
                    HStack(spacing: 10) {
                        Pill(studio: studio)
                        if !hasMetAgent { ConnectButton { isConnecting = true } }
                    }
                }
                .padding(.bottom, 28)
                .opacity(isResting ? 0 : 1)
                .animation(.smooth(duration: isResting ? 0.9 : 0.25), value: isResting)
            }
            .background(.black)
            .sheet(isPresented: $isConnecting) { ConnectView(studio: studio) }
            .onContinuousHover { _ in activity += 1 }
            .onChange(of: studio.caption) { activity += 1 }
            .onChange(of: studio.isPlaying) { activity += 1 }
            .task(id: activity) {
                isResting = false
                try? await Task.sleep(for: .seconds(3.5))
                guard !Task.isCancelled, studio.isPlaying, !isConnecting else { return }
                isResting = true
                NSCursor.setHiddenUntilMouseMoves(true)
            }
    }

    private var input: StageInput {
        var input = studio.stage
        input.isCalm = reduceMotion
        return input
    }
}

/// The only control there is: play or pause, and what just happened.
private struct Pill: View {
    let studio: Studio

    var body: some View {
        Button(action: studio.togglePlaying) {
            HStack(spacing: 12) {
                Image(systemName: studio.isPlaying ? "pause.fill" : "play.fill")
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 18)
                Text(studio.caption)
                    .contentTransition(.opacity)
                    .fixedSize()
            }
            .font(.system(size: 15, weight: .medium))
            .padding(.leading, 18)
            .padding(.trailing, 22)
            .frame(height: 46)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .animation(.smooth(duration: 0.35), value: studio.caption)
        .accessibilityLabel(studio.isPlaying ? "Pause" : "Play")
        .accessibilityValue(studio.caption)
    }
}

/// Leads to the agents, until the first one has played.
private struct ConnectButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "sparkles")
                .font(.system(size: 15, weight: .medium))
                .frame(width: 46, height: 46)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .help("Connect an agent")
        .accessibilityLabel("Connect an agent")
    }
}

/// The 3D stage, or the reason there isn't one.
private struct Stage: View {
    let clock: SongClock
    let input: StageInput

    @State private var failure: String?

    var body: some View {
        if let failure {
            ContentUnavailableView("The stage can’t be drawn", systemImage: "circle.slash", description: Text(failure))
        } else {
            StageHost(clock: clock, input: input) { failure = $0 }
        }
    }
}

private struct StageHost: NSViewRepresentable {
    let clock: SongClock
    let input: StageInput
    let onFailure: @MainActor (String) -> Void

    func makeNSView(context: Context) -> NSView {
        do {
            let view = try StageView { [clock] in clock.read(at: $0) }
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
