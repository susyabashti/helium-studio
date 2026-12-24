import AppKit
import HeliumSong
import SwiftUI

/// What the open track plays of a sound file: which part of it, how fast and how high.
struct ClipPanel: View {
    let studio: Studio
    let editor: NoteEditor
    let lane: Lane
    /// How much room there is. Asking SwiftUI what fits would take longer than a picture may.
    let width: CGFloat

    @State private var isAskingForTempo = false
    @State private var tempo = ""

    var body: some View {
        if let clip = editor.clip, let file = editor.file, let track = studio.song.tracks[lane] {
            HStack(spacing: 0) {
                if width > 430 {
                    Overview(editor: editor, file: file, clip: clip, tint: lane.tint)
                        .frame(width: min(width - 290, 420), height: 30)
                        .padding(.horizontal, 10)
                }
                speed(clip, file)
                pitch(clip)
                more(clip, file, track)
            }
            .font(.system(size: 13, weight: .medium))
            .padding(3)
            .glassEffect(.regular, in: .capsule)
            .alert("How fast is the file?", isPresented: $isAskingForTempo) {
                TextField("Beats per minute", text: $tempo)
                Button("Done") { if let tempo = Double(tempo.replacing(",", with: ".")), Song.tempos.contains(tempo) { change { $0 = $0.counted(at: tempo) } } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("In beats per minute. Helium plays it at the speed of the song.")
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Sound file of \(track.name)")
        }
    }

    private func change(_ change: (inout Clip) -> Void) {
        guard var clip = editor.clip else { return }
        change(&clip)
        editor.change(to: clip)
    }

    private func speed(_ clip: Clip, _ file: Audio) -> some View {
        Menu {
            Toggle("As Fast as the Song", isOn: Binding { clip.tempo != nil } set: { isOn in
                if !isOn { change { $0.tempo = nil } } else if let tempo = file.tempo { change { $0.tempo = tempo } } else { ask(clip, file) }
            })
            Button("Tempo of the File…") { ask(clip, file) }
            if let tempo = clip.tempo {
                Divider()
                Button("Twice as Fast") { change { $0 = $0.counted(at: tempo / 2) } }
                Button("Half as Fast") { change { $0 = $0.counted(at: tempo * 2) } }
            }
        } label: {
            Text(clip.tempo.map { "\(Self.text($0)) BPM" } ?? "Own speed").monospacedDigit().padding(.horizontal, 10).frame(height: 30).contentShape(.capsule)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize()
        .help("How fast the file is, and whether it follows the song")
    }

    private func ask(_ clip: Clip, _ file: Audio) {
        tempo = (clip.tempo ?? file.tempo).map(Self.text) ?? ""
        isAskingForTempo = true
    }

    private static func text(_ tempo: Double) -> String { tempo.formatted(.number.precision(.fractionLength(0...1)).grouping(.never)) }

    private func pitch(_ clip: Clip) -> some View {
        HStack(spacing: 0) {
            step("minus", "One semitone lower", clip.shift > Clip.shifts.lowerBound) { $0.shift = max($0.shift - 1, Clip.shifts.lowerBound) }
            Text(clip.shift == 0 ? "Pitch" : Self.signed(clip.shift)).monospacedDigit().contentTransition(.numericText()).frame(width: 40)
            step("plus", "One semitone higher", clip.shift < Clip.shifts.upperBound) { $0.shift = min($0.shift + 1, Clip.shifts.upperBound) }
        }
        .animation(.smooth(duration: 0.2), value: clip.shift)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Pitch, \(Self.signed(clip.shift)) semitones")
    }

    private func step(_ symbol: String, _ name: LocalizedStringKey, _ isPossible: Bool, _ change: @escaping (inout Clip) -> Void) -> some View {
        Button { self.change(change) } label: { Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).frame(width: 28, height: 30).contentShape(.rect) }
            .buttonStyle(.plain)
            .disabled(!isPossible)
            .help(name)
            .accessibilityLabel(name)
    }

    private static func signed(_ shift: Double) -> String { shift == 0 ? "0" : shift.formatted(.number.precision(.fractionLength(0...1)).sign(strategy: .always())).replacing("-", with: "−") }

    private func more(_ clip: Clip, _ file: Audio, _ track: Track) -> some View {
        let rounds = Set([4, 8, 16, 32] + [clip.every].compactMap(\.self)).sorted()
        return Menu {
            Toggle("Runs On Through the Song", isOn: Binding { clip.runsOn } set: { runsOn in change { $0.runsOn = runsOn } })
            Picker("Starts Again", selection: Binding { clip.every } set: { every in change { $0.every = every } }) {
                Text("When It Is Over").tag(Double?.none)
                ForEach(rounds, id: \.self) { Text(Self.name(ofRound: $0)).tag(Double?.some($0)) }
            }
            .pickerStyle(.menu)
            if let shift = file.shift(toKeyOf: studio.song).map(Double.init), shift != clip.shift {
                Button("Fit It to the Key (\(Self.signed(shift)))") { change { $0.shift = shift } }
            }
            if let link = file.source.flatMap({ URL(string: $0) }), link.scheme == "https" {
                Divider()
                Link("Show Where It Is From", destination: link)
            }
            if let credit = file.credit { Text(credit) }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 13, weight: .medium)).frame(width: 32, height: 30).contentShape(.capsule)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize()
        .help("How often it plays, and where it is from")
        .accessibilityLabel("More for \(track.name)")
    }

    private static func name(ofRound beats: Double) -> String {
        beats == 4 ? "Every Bar" : beats.truncatingRemainder(dividingBy: 4) == 0 ? "Every \(Int(beats / 4)) Bars" : "Every \(beats.formatted()) Beats"
    }
}

/// All of the file, and the part of it that plays. A hand can move the part, or one of its ends.
private struct Overview: View {
    let editor: NoteEditor
    let file: Audio
    let clip: Clip
    let tint: Color

    private enum Grip { case from, to, both }

    /// What the hand has taken hold of, and what the clip was like then.
    @State private var held: (grip: Grip, clip: Clip)?

    private static let shortest = 0.1

    var body: some View {
        GeometryReader { view in
            let width = view.size.width, scale = width / max(file.seconds, 0.001), part = CGRect(x: clip.from * scale, y: 0, width: max((clip.to - clip.from) * scale, 2), height: view.size.height)
            Canvas { context, size in
                context.fill(Path(roundedRect: part, cornerRadius: 4), with: .color(.white.opacity(0.1)))
                for x in stride(from: 0, to: size.width, by: 2) {
                    let isPart = part.minX...part.maxX ~= x, height = max(strength(from: x / scale, to: (x + 2) / scale) * (size.height - 8), 1)
                    context.fill(Path(CGRect(x: x, y: (size.height - height) / 2, width: 1.2, height: height)), with: .color(isPart ? tint : .white.opacity(0.28)))
                }
                for x in [part.minX, part.maxX] {
                    context.fill(Path(roundedRect: CGRect(x: min(max(x - 1, 0), size.width - 2), y: 3, width: 2, height: size.height - 6), cornerRadius: 1), with: .color(.white.opacity(0.9)))
                }
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 1).onChanged { pull($0, scale: scale) }.onEnded { _ in
                held = nil
                editor.letGoOfClip()
            })
        }
        .help("Drag the part that plays, or one of its ends")
        .accessibilityElement()
        .accessibilityLabel("Part of the file")
        .accessibilityValue("From \(Self.time(clip.from)) to \(Self.time(clip.to)) of \(Self.time(file.seconds))")
    }

    /// The loudest moment, on a scale on which quiet ones can still be seen.
    private func strength(from: Double, to: Double) -> Double {
        let loudest = stride(from: from, to: to, by: 1 / Audio.loudnessRate).reduce(0) { max($0, file.loudness(at: $1)) }
        return loudest > Audio.silence ? pow(10, 1.6 * (loudest - 1)) : 0
    }

    private func pull(_ hand: DragGesture.Value, scale: CGFloat) {
        let start = held ?? (grip(at: hand.startLocation.x, scale: scale), clip), way = hand.translation.width / scale, old = start.clip
        held = start
        var new = old
        switch start.grip {
        case .from: new = old.starting(at: min(max(line(near: old.from + way), 0), old.to - Self.shortest))
        case .to: new.to = max(min(line(near: old.to + way), file.seconds), old.from + Self.shortest)
        case .both:
            let length = old.to - old.from
            new = old.starting(at: max(min(line(near: old.from + way), file.seconds - length), 0))
            new.to = new.from + length
        }
        editor.show(new)
    }

    /// An end, if it is close. Somewhere else in the file, that is the end which is closer.
    private func grip(at x: CGFloat, scale: CGFloat) -> Grip {
        let from = clip.from * scale, to = clip.to * scale, near = min(8, (to - from) / 3)
        return x < from + near ? .from : x > to - near ? .to : .both
    }

    /// The closest beat of the file, if anybody knows where they are. With ⌘ it goes anywhere, like the notes.
    private func line(near second: Double) -> Double {
        guard let tempo = clip.tempo, !NSEvent.modifierFlags.contains(.command) else { return second }
        let beat = 60 / tempo, first = file.bar ?? 0
        return first + ((second - first) / beat).rounded() * beat
    }

    private static func time(_ seconds: Double) -> String { Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond)) }
}

/// An open track with nothing to play in this section, and how it could have something.
struct QuietTrack: View {
    let studio: Studio
    let lane: Lane
    let track: Track
    /// Records a voice.
    let sing: (_ track: String) -> Void

    var body: some View {
        let section = studio.section, other = studio.form.sections.first { $0.id != section.id && $0.loop.tracks[lane]?.hasContent == true }
        HStack(spacing: 6) {
            Text(track.isResting ? "Rests in “\(section.name)”" : "Nothing in “\(section.name)” yet").foregroundStyle(.secondary).padding(.leading, 12).padding(.trailing, 6)
            if track.isResting {
                button("Let It Play") { studio.setResting(false, lane, in: section.id) }
            } else {
                if let other { button("As in “\(other.name)”") { studio.copy(lane, from: other.id) } }
                if track.instrument == .vocals { button("Sing") { sing(track.name) } }
            }
        }
        .font(.system(size: 13, weight: .medium))
        .lineLimit(1)
        .padding(3)
        .frame(minHeight: 36)
        .glassEffect(.regular, in: .capsule)
        .fixedSize()
    }

    private func button(_ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(name).padding(.horizontal, 12).frame(height: 30).background(.white.opacity(0.14), in: .capsule).contentShape(.capsule) }
            .buttonStyle(.plain)
    }
}
