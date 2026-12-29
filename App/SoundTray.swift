import HeliumSong
import SwiftUI

/// The versions of a sound that an agent has just played. They keep their names and their places next to the pill until somebody has decided,
/// because nobody can remember three names while the song goes on. A click plays one again.
struct SoundTray: View {
    let studio: Studio
    let lab: Lab
    let width: CGFloat

    @State private var isChoosing = false
    @Namespace private var space

    var body: some View {
        let versions = lab.versions, last = lab.version, room = (width - 130) / CGFloat(max(versions.count, 1))
        HStack(spacing: 2) {
            ForEach(Array(versions.enumerated()), id: \.element.id) { index, sound in
                Version(lab: lab, sound: sound, number: versions.count > 1 ? index + 1 : nil, isOn: sound.id == last?.id, widest: max(min(room, 260), 70), space: space) { lab.choose(sound.id) }
            }
            if last != nil { use }
            Button(action: lab.settle) { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).frame(width: 32, height: 30).contentShape(.circle) }
                .buttonStyle(.plain)
                .opacity(0.8)
                .help("None of them")
                .accessibilityLabel("None of them")
        }
        .padding(3)
        .glassEffect(.regular, in: .capsule)
        .animation(.smooth(duration: 0.35), value: last?.id)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Versions of a sound")
    }

    /// Where one of them plays already, another one takes its place. Otherwise somebody has to say where.
    private var use: some View {
        Button {
            if let home = lab.home { return lab.pick(on: home) }
            lab.pickUp()
            isChoosing = true
        } label: {
            Text("Use It").font(.system(size: 13, weight: .semibold)).foregroundStyle(.black).fixedSize().padding(.horizontal, 13).frame(height: 30).background(.white, in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .help("Puts this one into the song")
        .popover(isPresented: $isChoosing, arrowEdge: .top) {
            Places(studio: studio, lab: lab) { lane in
                isChoosing = false
                lab.pick(on: lane)
            }
        }
    }

    private struct Version: View {
        let lab: Lab
        let sound: OwnSound
        /// People say “the second one”.
        let number: Int?
        let isOn: Bool
        let widest: CGFloat
        let space: Namespace.ID
        let play: () -> Void

        @State private var isHovered = false

        var body: some View {
            Button(action: play) {
                HStack(spacing: 7) {
                    Glyph(lab: lab, sound: sound).frame(width: 26, height: 20)
                    if let number { Text("\(number)").foregroundStyle(.secondary) }
                    Text(sound.name).lineLimit(1).foregroundStyle(isOn || isHovered ? .primary : .secondary)
                }
                .font(.system(size: 13, weight: .medium))
                .padding(.leading, 9)
                .padding(.trailing, 12)
                .frame(width: CGFloat(sound.name.count) * 7.6 + 70 > widest ? widest : nil, height: 30)
                .fixedSize()
                .background { if isOn { Capsule().fill(.white.opacity(0.17)).matchedGeometryEffect(id: "version", in: space) } }
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .help("Hear it again")
            .accessibilityLabel(number.map { "\($0), \(sound.name)" } ?? sound.name)
            .accessibilityAddTraits(isOn ? .isSelected : [])
        }
    }
}
