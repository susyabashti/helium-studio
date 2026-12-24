import HeliumSong
import SwiftUI

/// Everything that was asked for, in order. Any of it can be left out again.
struct StepList: View {
    let studio: Studio

    var body: some View {
        let steps = studio.session.steps
        VStack(spacing: 0) {
            HStack {
                Text("Steps").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button("Replay", action: studio.startOver)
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
                ScrollViewReader { list in
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(steps) { step in
                                Row(step: step, isWaiting: studio.waiting.contains(step.id)) { studio.setStep(step.id, isOn: !step.isOn) }
                            }
                        }
                        .padding(.vertical, 6)
                    }
                    .defaultScrollAnchor(.bottom)
                    .defaultScrollAnchor(.top, for: .alignment)
                    .scrollIndicators(.never)
                    .onChange(of: steps.last?.id) { withAnimation(.smooth) { list.scrollTo(steps.last?.id, anchor: .bottom) } }
                }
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

    private struct Row: View {
        let step: Step
        let isWaiting: Bool
        let toggle: () -> Void

        @State private var isHovered = false

        var body: some View {
            Button(action: toggle) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(step.said ?? step.did).font(.system(size: 14, weight: .medium))
                        if step.said != nil { Text(step.did).font(.system(size: 13)).foregroundStyle(.secondary) }
                    }
                    .strikethrough(!step.isOn, color: .white.opacity(0.5))
                    .opacity(step.isOn ? isWaiting ? 0.5 : 1 : 0.42)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: step.isOn ? "arrow.uturn.backward" : "arrow.uturn.forward")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .opacity(isHovered || !step.isOn ? 1 : 0)
                        .padding(.top, 2)
                }
                .multilineTextAlignment(.leading)
                .padding(EdgeInsets(top: 9, leading: 12, bottom: 10, trailing: 10))
                .background(.white.opacity(isHovered ? 0.08 : 0), in: .rect(cornerRadius: 14))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .animation(.smooth(duration: 0.25), value: step.isOn)
            .animation(.smooth(duration: 0.5), value: isWaiting)
            .help(step.isOn ? "Leave this step out" : "Put this step back")
            .accessibilityValue(step.isOn ? "On" : "Off")
        }
    }
}
