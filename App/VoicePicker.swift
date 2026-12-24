import HeliumSong
import SwiftUI

/// Everybody that a recorded voice can be. One click, and the same words come from somebody else.
struct VoicePicker: View {
    let studio: Studio
    let lane: Lane
    /// How much room there is. Asking SwiftUI what fits would take longer than a picture may.
    let width: CGFloat
    /// Records it anew.
    let sing: (_ track: String) -> Void

    @Namespace private var space

    var body: some View {
        if let track = studio.song.tracks[lane], let vocal = track.vocal {
            HStack(spacing: 0) {
                if width > 590 {
                    ForEach(Voice.allCases, id: \.self) { voice in
                        VoiceButton(voice: voice, isOn: voice == vocal.voice, padding: width > 680 ? 12 : 7, space: space) { change(vocal) { $0.voice = voice } }
                    }
                } else {
                    Picker("Voice", selection: Binding { vocal.voice } set: { voice in change(vocal) { $0.voice = voice } }) {
                        ForEach(Voice.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .padding(.leading, 6)
                }
                more(track, vocal)
            }
            .padding(3)
            .glassEffect(.regular, in: .capsule)
            .animation(.smooth(duration: 0.35), value: vocal.voice)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Voice of \(track.name)")
        }
    }

    private func more(_ track: Track, _ vocal: Vocal) -> some View {
        Menu {
            Button("Sing It Again") { sing(track.name) }
            Divider()
            Toggle("Only the Voice", isOn: Binding { vocal.isClean } set: { isClean in change(vocal) { $0.isClean = isClean } })
            Divider()
            // Some microphones, most of all wireless ones, are late.
            Button("10 ms Earlier") { change(vocal) { $0.delay -= 10 } }
            Button("10 ms Later") { change(vocal) { $0.delay += 10 } }
            if vocal.delay != 0 { Button("On Time, as Sung") { change(vocal) { $0.delay = 0 } } }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 13, weight: .medium)).frame(width: 32, height: 30).contentShape(.capsule)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize()
        .help("Sing it again, or move it")
        .accessibilityLabel("More for \(track.name)")
    }

    private func change(_ vocal: Vocal, _ change: (inout Vocal) -> Void) {
        var vocal = vocal
        change(&vocal)
        studio.edit(studio.form.changes(on: lane, to: vocal, in: studio.section.id))
    }
}

private struct VoiceButton: View {
    let voice: Voice
    let isOn: Bool
    let padding: CGFloat
    let space: Namespace.ID
    let choose: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: choose) {
            Text(voice.title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isOn || isHovered ? .primary : .secondary)
                .fixedSize()
                .padding(.horizontal, padding)
                .frame(height: 30)
                .background { if isOn { Capsule().fill(.white.opacity(0.17)).matchedGeometryEffect(id: "voice", in: space) } }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(voice.about.firstUppercased)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

extension Voice {
    var title: String { rawValue.firstUppercased }
}

extension String {
    var firstUppercased: String { prefix(1).uppercased() + dropFirst() }
}
