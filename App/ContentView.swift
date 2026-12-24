import HeliumSong
import HeliumSound
import HeliumStage
import HeliumTalk
import SwiftUI

struct ContentView: View {
    let studio: Studio
    @Bindable var conversation: Conversation

    @AppStorage("hasMetAgent", store: Studio.settings) private var hasMetAgent = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The controls step aside when the pointer rests and nothing has changed for a while.
    @State private var isResting = false
    @State private var activity = 0

    var body: some View {
        Stage(clock: studio.clock, input: input)
            .overlay { Words(conversation: conversation) }
            .ignoresSafeArea()
            .overlay(alignment: .bottom) {
                GlassEffectContainer {
                    HStack(spacing: 10) {
                        Pill(studio: studio, conversation: conversation)
                        if !hasMetAgent { ConnectButton { conversation.isChoosing = true } }
                    }
                }
                .padding(.bottom, 28)
                .opacity(isResting ? 0 : 1)
                .animation(.smooth(duration: isResting ? 0.9 : 0.25), value: isResting)
            }
            .background(.black)
            .sheet(isPresented: $conversation.isChoosing, onDismiss: conversation.doneChoosing) { ConnectView(conversation: conversation) }
            .onContinuousHover { _ in activity += 1 }
            .onChange(of: studio.caption) { activity += 1 }
            .onChange(of: studio.isPlaying) { activity += 1 }
            .onChange(of: conversation.isQuiet) { activity += 1 }
            .task(id: activity) {
                isResting = false
                try? await Task.sleep(for: .seconds(3.5))
                guard !Task.isCancelled, studio.isPlaying, conversation.isQuiet, !conversation.isChoosing, !conversation.isTyping else { return }
                isResting = true
                NSCursor.setHiddenUntilMouseMoves(true)
            }
    }

    private var input: StageInput {
        var input = studio.stage
        input.isCalm = reduceMotion
        input.attention = conversation.attention
        input.voice = { [level = conversation.ear.level] in level.value }
        return input
    }
}

// MARK: - The pill

/// The only control there is: play or pause, talk, and what just happened.
private struct Pill: View {
    let studio: Studio
    @Bindable var conversation: Conversation

    var body: some View {
        HStack(spacing: 2) {
            Button(action: studio.togglePlaying) {
                Image(systemName: studio.isPlaying ? "pause.fill" : "play.fill")
                    .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityLabel(studio.isPlaying ? "Pause" : "Play")

            Button(action: talk) {
                Image(systemName: "microphone.fill")
                    .foregroundStyle(conversation.isListening ? .black : .primary)
                    .background { VoiceLight(level: conversation.ear.level, isOn: conversation.isListening) }
            }
            .help("Talk, or hold Space")
            .accessibilityLabel(conversation.isListening ? "Stop listening" : "Talk")

            Button(action: hum) {
                Image(systemName: "waveform")
                    .foregroundStyle(conversation.humming.isOn ? .black : .primary)
                    .background { VoiceLight(level: conversation.ear.level, isOn: conversation.humming.isOn) }
            }
            .help("Hum a melody")
            .accessibilityLabel(conversation.humming.isOn ? "Stop humming" : "Hum a melody")

            if conversation.isTyping {
                TypeField(conversation: conversation)
            } else {
                Text(line)
                    .contentTransition(.opacity)
                    .fixedSize()
                    .padding(.leading, 6)
                    .padding(.trailing, conversation.isWorking ? 4 : 16)
            }

            if conversation.isWorking {
                Button(action: conversation.stopWorking) { Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)) }
                    .help("Never mind")
                    .accessibilityLabel("Never mind")
            }
        }
        .font(.system(size: 15, weight: .medium))
        .buttonStyle(PillButton())
        .padding(.horizontal, 5)
        .frame(height: 50)
        .glassEffect(.regular, in: .capsule)
        .animation(.smooth(duration: 0.35), value: line)
        .animation(.smooth(duration: 0.35), value: conversation.isTyping)
        .accessibilityElement(children: .contain)
    }

    private var line: String { conversation.isListening ? "Listening" : conversation.humming.caption ?? conversation.notice ?? studio.caption }

    private func talk() {
        conversation.isListening ? conversation.stopTalking() : conversation.talk(untilQuiet: true)
    }

    private func hum() {
        conversation.humming.isOn ? conversation.humming.finish() : conversation.hum()
    }
}

private struct PillButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(label: configuration.label, isPressed: configuration.isPressed) }

    private struct Face<Label: View>: View {
        let label: Label
        let isPressed: Bool

        @State private var isHovered = false

        var body: some View {
            label
                .frame(width: 40, height: 40)
                .background(.white.opacity(isPressed ? 0.2 : isHovered ? 0.12 : 0), in: .circle)
                .contentShape(.circle)
                .onHover { isHovered = $0 }
        }
    }
}

/// The white disc behind a button that listens. It grows with the voice.
private struct VoiceLight: View {
    let level: Level
    let isOn: Bool

    var body: some View {
        TimelineView(.animation(paused: !isOn)) { _ in
            Circle()
                .fill(.white)
                .frame(width: 34, height: 34)
                .scaleEffect(isOn ? 0.9 + level.value * 0.25 : 0.6)
                .opacity(isOn ? 1 : 0)
        }
        .animation(.smooth(duration: 0.2), value: isOn)
    }
}

/// For a loud room, or a quiet one.
private struct TypeField: View {
    let conversation: Conversation

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("Say it in writing", text: $text, prompt: Text("Mute the drums"))
            .textFieldStyle(.plain)
            .focused($isFocused)
            .frame(width: 280)
            .padding(.leading, 6)
            .padding(.trailing, 16)
            .onAppear { isFocused = true }
            .onSubmit {
                conversation.isTyping = false
                conversation.say(text)
            }
            .onExitCommand { conversation.isTyping = false }
    }
}

/// Leads to the agents, until there is one.
private struct ConnectButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "sparkles")
                .font(.system(size: 15, weight: .medium))
                .frame(width: 50, height: 50)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .help("Choose an agent")
        .accessibilityLabel("Choose an agent")
    }
}

// MARK: - The words in the ring

private struct Words: View {
    let conversation: Conversation

    private struct Word: Hashable {
        var index: Int
        var text: Substring
    }

    var body: some View {
        let isShown = conversation.isListening
        GeometryReader { window in
            let room = StageLayout.words(in: window.size), size = letterSize(in: room)
            Lines(gap: size * 0.26, height: size * 1.16) {
                ForEach(words, id: \.self) { word in
                    Text(word.text)
                        .transition(.blurReplace.combined(with: .offset(y: size * 0.18)))
                }
            }
            .font(.system(size: size, weight: .semibold))
            .tracking(-0.022 * size)
            .frame(width: room.width, height: room.height)
            .position(x: room.midX, y: room.midY)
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
        conversation.words.split(separator: " ").enumerated().map { Word(index: $0, text: $1) }
    }

    /// As large as the ring allows. It changes in steps, so the words don't shrink with every new one.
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

// MARK: - The stage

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
