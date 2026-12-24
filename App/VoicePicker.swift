import HeliumSong
import SwiftUI

/// Everybody that a recorded voice can be. One click, and the same words come from somebody else.
struct VoicePicker: View {
    let studio: Studio
    let lane: Lane
    /// Records it anew.
    let sing: (_ track: String) -> Void

    @Namespace private var space

    var body: some View {
        if let track = studio.song.tracks[lane], let vocal = track.vocal {
            HStack(spacing: 0) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) { ForEach(Voice.allCases, id: \.self) { button($0, vocal, padding: 12) } }
                    HStack(spacing: 0) { ForEach(Voice.allCases, id: \.self) { button($0, vocal, padding: 7) } }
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

    private func button(_ voice: Voice, _ vocal: Vocal, padding: CGFloat) -> some View {
        let isOn = voice == vocal.voice
        return Button { change(vocal) { $0.voice = voice } } label: {
            Text(voice.title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isOn ? .primary : .secondary)
                .fixedSize()
                .padding(.horizontal, padding)
                .frame(height: 30)
                .background { if isOn { Capsule().fill(.white.opacity(0.17)).matchedGeometryEffect(id: "voice", in: space) } }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .help(voice.about.firstUppercased)
        .accessibilityAddTraits(isOn ? .isSelected : [])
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
        .accessibilityLabel("More for \(track.name)")
    }

    private func change(_ vocal: Vocal, _ change: (inout Vocal) -> Void) {
        var vocal = vocal
        change(&vocal)
        studio.edit(.vocal(lane, vocal))
    }
}

extension Voice {
    var title: String { rawValue.firstUppercased }
}

extension String {
    var firstUppercased: String { prefix(1).uppercased() + dropFirst() }
}
