import HeliumSong
import SwiftUI

/// Everything that was asked for, in order. Any of it can be left out again.
struct StepList: View {
    let studio: Studio

    @State private var position = ScrollPosition(edge: .bottom)

    var body: some View {
        let steps = studio.session.steps
        VStack(spacing: 0) {
            HStack {
                Text("Steps").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button("Replay", action: studio.replay)
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(.white.opacity(0.09), in: .capsule)
                    .disabled(steps.isEmpty)
                    .help("Hear how the song came to be, one step at a time")
            }
            .padding(.leading, 12)
            .padding(.trailing, 6)

            if steps.isEmpty {
                Text("What you ask for is kept here, step by step.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(12)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(studio.session.byRequest, id: \.first?.id) { steps in
                            if steps.count == 1 { row(steps, steps[0].said ?? steps[0].did, detail: steps[0].said.map { _ in steps[0].did }) } else { request(steps) }
                        }
                    }
                    .padding(.vertical, 6)
                }
                .scrollPosition($position)
                .defaultScrollAnchor(.bottom)
                .defaultScrollAnchor(.top, for: .alignment)
                .scrollIndicators(.never)
                .onChange(of: steps.last?.id) { withAnimation(.smooth) { position.scrollTo(edge: .bottom) } }
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 12)
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 12)
                    }
                }
            }
        }
        .padding(.top, 12)
        .padding([.horizontal, .bottom], 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Steps")
    }

    /// What somebody said, and below it everything that came of it. The sentence stands for all of it, and each line for itself.
    /// If they said it somewhere else, only the lines are there, and stand close to each other.
    private func request(_ steps: [Step]) -> some View {
        let said = steps[0].said
        return VStack(spacing: 0) {
            if let said { row(steps, said, place: .top) }
            ForEach(steps) { step in
                let place: Row.Place = step.id == steps.last?.id ? .bottom : said == nil && step.id == steps[0].id ? .top : .middle
                if said == nil { row([step], step.did, place: place) } else { row([step], nil, detail: step.did, place: place) }
            }
        }
    }

    private func row(_ steps: [Step], _ title: String?, detail: String? = nil, place: Row.Place = .alone) -> some View {
        let isOn = steps.contains(where: \.isOn)
        return Row(title: title, detail: detail, place: place, isForAll: steps.count > 1, isOn: isOn, isWaiting: steps.allSatisfy { studio.waiting.contains($0.id) }) { studio.setSteps(steps.map(\.id), isOn: !isOn) }
    }

    private struct Row: View {
        enum Place { case alone, top, middle, bottom }

        let title: String?
        let detail: String?
        let place: Place
        let isForAll: Bool
        let isOn: Bool
        let isWaiting: Bool
        let toggle: () -> Void

        @State private var isHovered = false

        private var help: String {
            let what = isForAll ? "all of this" : "this step"
            return isOn ? "Leave \(what) out" : "Put \(what) back"
        }

        /// Pale lines are all the same, or the small ones would be too hard to read.
        private var isPale: Bool { !isOn || isWaiting }

        /// The lines of one request stand as close as the two lines of a single step.
        private var margins: EdgeInsets {
            let isFirst = place == .alone || place == .top, isLast = place == .alone || place == .bottom
            return EdgeInsets(top: isFirst ? 9 : 2, leading: 12, bottom: isLast ? 10 : 1, trailing: 10)
        }

        var body: some View {
            Button(action: toggle) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        if let title { Text(title).font(.system(size: 14, weight: .medium)) }
                        if let detail { Text(detail).font(.system(size: 13)).foregroundStyle(isPale ? .primary : .secondary) }
                    }
                    .strikethrough(!isOn, color: .white.opacity(0.5))
                    .opacity(isPale ? 0.5 : 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: isOn ? "arrow.uturn.backward" : "arrow.uturn.forward")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .opacity(isHovered || !isOn ? 1 : 0)
                        .padding(.top, title == nil ? 1 : 2)
                }
                .multilineTextAlignment(.leading)
                .padding(margins)
                .background(.white.opacity(isHovered ? 0.08 : 0), in: .rect(cornerRadius: 14))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .animation(.smooth(duration: 0.25), value: isOn)
            .animation(.smooth(duration: 0.5), value: isWaiting)
            .help(help)
            .accessibilityValue(isOn ? "On" : "Off")
        }
    }
}
