import HeliumSong
import HeliumStage
import SwiftUI

/// Everything that lies on top of the timeline: the sections, the names of the tracks, the ruler, and the lines and rows to edit on.
/// The glass and the notes under it are drawn by the stage, which uses the same layout.
struct TimelineOverlay: View {
    let studio: Studio
    let editor: NoteEditor
    let sight: Sight
    let plugIns: PlugInWindows
    /// The track that takes up most of the room.
    let open: Lane?
    /// Records a voice anew.
    let sing: (_ track: String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { window in
            let layout = TimelineLayout(in: window.size, shares: TimelineLayout.shares(of: studio.lanes, open: open))
            ZStack(alignment: .topLeading) {
                SectionStrip(studio: studio, size: layout.strip.size).place(layout.strip)
                if !studio.form.isLoop {
                    LoopButton(studio: studio, set: studio.setLooping)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .place(CGRect(x: 20, y: layout.strip.minY, width: layout.frame.minX - 40, height: layout.strip.height))
                        .transition(.opacity)
                }
                Paged(sight: sight) { BarLines(window: $0).place(layout.frame.insetBy(dx: -1, dy: -6)) }
                Paged(sight: sight) { Ruler(chords: studio.song.chords, length: studio.song.length, window: $0) { studio.jump(to: $0) }.place(layout.ruler) }
                if sight.isPaged { PageButtons(sight: sight).place(layout.ruler).transition(.opacity) }
                NoteSurface(editor: editor, sight: sight, layout: layout, lanes: studio.here)
                    .place(layout.frame.insetBy(dx: -NoteSurface.margin, dy: 0))
                if let lane = editor.lane, lane == open, let rows = editor.rows {
                    Paged(sight: sight) { window in
                        OpenLane(editor: editor, rows: rows, span: rows.span, window: window).place(layout.lane(lane).insetBy(dx: -OpenLane.margin, dy: 0))
                    }
                    .transition(.opacity)
                }
                if let lane = editor.shown, lane == open, let track = studio.song.tracks[lane], editor.rows == nil, studio.hasArrived || editor.isDragging {
                    let rect = layout.lane(lane), foot = CGRect(x: rect.minX, y: rect.maxY - TimelineLayout.foot + 6, width: rect.width, height: 40)
                    if !track.isResting, editor.clip != nil {
                        ClipPanel(studio: studio, editor: editor, lane: lane, width: rect.width).place(foot).transition(.opacity)
                    } else if track.isPlaying {
                        VoicePicker(studio: studio, lane: lane, width: rect.width, sing: sing).place(foot).transition(.opacity)
                    } else {
                        QuietTrack(studio: studio, lane: lane, track: track, sing: sing).place(rect).transition(.opacity)
                    }
                }
                if let frame = editor.frame {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(.white.opacity(0.08))
                        .strokeBorder(.white.opacity(0.5), lineWidth: 1)
                        .allowsHitTesting(false)
                        .place(frame)
                }
                ForEach(Lane.allCases, id: \.self) { lane in
                    let singer = studio.room == lane, track = studio.song.tracks[lane], rect = layout.lane(lane)
                    let head = CGRect(x: 20, y: rect.minY, width: layout.frame.minX - 40, height: rect.height)
                    if studio.here.contains(lane) || singer {
                        TrackHead(studio: studio, editor: editor, plugIns: plugIns, lane: lane, track: track, isOpen: lane == open && editor.lane == lane, size: head.size)
                            .place(head)
                            .transition(.opacity.animation(.smooth(duration: 0.6)))
                    }
                }
            }
            .animation(reduceMotion ? nil : Self.opening, value: open)
            .animation(reduceMotion ? nil : Self.opening, value: studio.lanes)
            .animation(.smooth, value: studio.here)
            .animation(.smooth, value: studio.hasArrived)
            .animation(.smooth, value: studio.form.isLoop)
        }
        .onChange(of: studio.song) { editor.catchUp() }
        .onChange(of: studio.section.id) { editor.catchUp() }
    }

    /// The stage opens its lanes with the very same spring.
    private static let opening = Animation.interpolatingSpring(mass: 1, stiffness: TimelineLayout.speed * TimelineLayout.speed, damping: 2 * TimelineLayout.speed)
}

extension View {
    func place(_ rect: CGRect) -> some View {
        frame(width: rect.width, height: rect.height).position(x: rect.midX, y: rect.midY)
    }
}

extension Lane {
    var tint: Color {
        guard let space = CGColorSpace(name: CGColorSpace.linearDisplayP3), let color = CGColor(colorSpace: space, components: [CGFloat(light.x), CGFloat(light.y), CGFloat(light.z), 1]) else { return .white }
        return Color(cgColor: color)
    }
}

// MARK: - Bars

/// Has something keep up with the page, while that turns.
private struct Paged<Content: View>: View {
    let sight: Sight
    @ViewBuilder let content: (SongSheet.Window) -> Content

    var body: some View { TimelineView(.animation(paused: !sight.isGliding)) { _ in content(sight.page(at: Sight.now)) } }
}

/// A long section has more bars than there is room for. A click shows the ones before or after these.
private struct PageButtons: View {
    let sight: Sight

    var body: some View {
        HStack {
            button("chevron.left", "Earlier bars", isOn: sight.hasMore.before) { sight.turnPage(by: -1) }
            Spacer()
            button("chevron.right", "Later bars", isOn: sight.hasMore.after) { sight.turnPage(by: 1) }
        }
        .padding(.horizontal, -26)
        .offset(y: -7)
    }

    private func button(_ symbol: String, _ name: LocalizedStringKey, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).frame(width: 24, height: 30).contentShape(.rect) }
            .buttonStyle(.plain)
            .opacity(isOn ? 1 : 0)
            .disabled(!isOn)
            .animation(.smooth(duration: 0.25), value: isOn)
            .help(name)
            .accessibilityLabel(name)
    }
}

private struct BarLines: View {
    let window: SongSheet.Window

    var body: some View {
        Canvas { context, size in
            let lanes = CGRect(x: 0.5, y: 0, width: size.width - 2, height: size.height)
            for bar in Int((window.start / Song.beatsPerBar - 0.001).rounded(.up))...Int((window.end / Song.beatsPerBar + 0.001).rounded(.down)) {
                let line = CGRect(x: window.x(of: Double(bar) * Song.beatsPerBar, in: lanes), y: 0, width: 1, height: size.height)
                context.fill(Path(line), with: .linearGradient(Gradient(colors: [.white.opacity(0.13), .white.opacity(0.04)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The number of each bar, and the chords. A click moves the needle there.
private struct Ruler: View {
    let chords: [Chord]
    /// How many beats the section has, and which of them can be seen.
    let length: Double
    let window: SongSheet.Window
    let jump: (Double) -> Void

    @State private var width: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(bars, id: \.self) { bar in
                Text("\(bar + 1)").foregroundStyle(.tertiary).offset(x: x(of: Double(bar) * Song.beatsPerBar) + 7)
            }
            ForEach(chords.named(in: length).filter { $0.beat > window.start - 0.01 && $0.beat < window.end - 0.01 }, id: \.beat) { change in
                Text(change.name).fontWeight(.semibold).offset(x: x(of: change.beat) + (change.beat.truncatingRemainder(dividingBy: Song.beatsPerBar) == 0 ? 22 : 7))
            }
        }
        .font(.system(size: 13).monospacedDigit())
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(.rect)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // The needle only plays what begins after it. So it goes to the start of the beat, or the first notes would be missing.
        .onTapGesture { place in jump(min(max(window.start + place.x / width * window.span, 0), length - 0.01).rounded(.down)) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Chords")
    }

    private func x(of beat: Double) -> CGFloat { (beat - window.start) / window.span * width }
    /// The bars whose numbers there is room for.
    private var bars: [Int] {
        let first = max(Int((window.start / Song.beatsPerBar - 0.01).rounded(.up)), 0), end = Int((min(window.end, length) / Song.beatsPerBar - 0.01).rounded(.up))
        return first < end ? Array(first..<end) : []
    }
}

// MARK: - Tracks

/// The name of a track, and its place in the mix.
struct TrackHead: View {
    let studio: Studio
    let editor: NoteEditor
    let plugIns: PlugInWindows
    let lane: Lane
    let track: Track?
    let isOpen: Bool
    let size: CGSize
    /// Next to the whole song, a click on the name does something else, and it doesn't matter what the track does in a single section.
    var choose: (() -> Void)?

    /// The level while it is being moved.
    @State private var level: Double?

    var body: some View {
        let isSmall = size.height < 44, isAlone = studio.alone.contains(lane)
        // In a small window, a closed lane only has room for its name. With many tracks there may not even be room for that.
        let hasButtons = isOpen || size.height >= 28 && size.width >= 120, letters = min(size.height * 0.72, 15)
        let row = isOpen ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 8))
        VStack(alignment: .leading, spacing: isOpen ? 12 : 5) {
            row {
                Button { if let choose { choose() } else { editor.toggle(lane) } } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name).font(.system(size: max(letters, 9.5), weight: .semibold))
                        if !isSmall { Text(about).font(.system(size: 13)).foregroundStyle(.secondary).contentTransition(.numericText()) }
                    }
                    .lineLimit(1)
                    .opacity(letters < 8.5 ? 0 : isSilent || isQuiet || isLost ? 0.4 : 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(hint)
                .accessibilityLabel([name, kind, trouble?.lowercased() ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
                .accessibilityHint(choose != nil ? "Chooses everything on it" : isOpen ? "Closes the track" : "Opens the track")

                if let track, hasButtons {
                    HStack(spacing: 6) {
                        MixButton(letter: "M", name: "Mute \(track.name)", isOn: isMuted) { toggleMute(track) }
                        MixButton(letter: "S", name: "Play only \(track.name)", isOn: isAlone) { studio.setAlone(!isAlone, lane) }
                    }
                }
            }
            if let track, size.height >= 64 {
                LevelSlider(level: level ?? track.mix.level, tint: lane.tint, name: track.name) {
                    level = $0
                    studio.rehearse(.level(lane, $0))
                } onEnd: {
                    if let level, level != track.mix.level { studio.edit(.level(lane, level)) } else { studio.stopRehearsing() }
                    level = nil
                }
                .frame(maxWidth: isOpen ? size.width - 42 : .infinity)              // next to the names of the rows
                .opacity(isSilent ? 0.4 : 1)
            }
            if let track, isOpen, size.height >= 180 { PlugInMenu(studio: studio, windows: plugIns, lane: lane, track: track) }
        }
        .frame(maxWidth: isOpen ? 124 : .infinity)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(.rect)
        .contextMenu { if let track { menu(track, isAlone: isAlone) } }
    }

    /// Everything that there may be no room for.
    @ViewBuilder
    private func menu(_ track: Track, isAlone: Bool) -> some View {
        Toggle("Mute", isOn: Binding { isMuted } set: { _ in toggleMute(track) })
        Toggle("Play Only This", isOn: Binding { isAlone } set: { studio.setAlone($0, lane) })
        let section = studio.section, others = studio.form.sections.filter { $0.id != section.id && $0.loop.tracks[lane]?.hasContent == true }
        if studio.form.sections.count > 1, choose == nil {
            Divider()
            Button(track.isResting ? "Let It Play in “\(section.name)”" : "Rest in “\(section.name)”") { studio.setResting(!track.isResting, lane, in: section.id) }
            if !others.isEmpty { Menu("Play the Same as in") { ForEach(others) { other in Button(other.name) { studio.copy(lane, from: other.id) } } } }
        }
        Divider()
        Button("Remove Track", role: .destructive) { studio.removeTrack(lane) }
    }

    private var name: String { track?.name ?? (lane.family == .vocals ? "Vocals" : "Lead") }
    /// The instrument, or the voice that a recording has.
    private var kind: String { (track?.vocal?.voice.rawValue ?? track?.instrumentName ?? "").firstUppercased }
    private var isMuted: Bool { !studio.isHeard(lane) || track?.mix.isMuted == true }
    private var isSilent: Bool { studio.silenced.contains(lane) || track?.mix.isMuted == true }
    /// It has nothing to play in this section.
    private var isQuiet: Bool { choose == nil && track != nil && !studio.form.lanes(in: studio.turn).contains(lane) }
    /// Its sound file is not on this Mac.
    private var isLost: Bool { track?.clip.map { studio.lost.contains($0.audio) } == true }
    /// Why nobody hears it here, if there is something to say about that.
    private var trouble: String? { choose == nil && track?.isResting == true ? "Rests here" : isQuiet ? "Silent here" : isLost ? "File missing" : nil }

    private var hint: LocalizedStringKey {
        if isLost { return "The sound file is missing. Drop it on the window to bring it back" }
        if choose != nil { return "Choose everything on this track" }
        if isOpen { return "Close the track" }
        return switch track?.instrument {
        case .vocals: "Open the track to change the voice"
        case .audio: "Open the track to change the sound file"
        default: "Open the track to edit its notes"
        }
    }

    private var about: String {
        if track == nil { return "Listening" }
        return level.map { $0 == 0 ? "0 dB" : String(format: "%+.1f dB", $0).replacing("-", with: "−") } ?? trouble ?? kind
    }

    /// A track that is muted in the song itself is brought back there.
    private func toggleMute(_ track: Track) {
        if track.mix.isMuted { studio.edit(.mute(lane, false)) } else { studio.setHeard(!studio.isHeard(lane), lane) }
    }
}

private struct MixButton: View {
    let letter: String
    let name: String
    let isOn: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(letter)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isOn ? .black : .secondary)
                .frame(width: 26, height: 26)
                .background(.white.opacity(isOn ? 1 : isHovered ? 0.2 : 0.1), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.smooth(duration: 0.2), value: isOn)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// How loud a track is. A double click puts it back in the middle.
private struct LevelSlider: View {
    let level: Double
    let tint: Color
    let name: String
    let onChange: (Double) -> Void
    let onEnd: () -> Void

    var body: some View {
        GeometryReader { track in
            let width = track.size.width - 14, x = Self.place(of: level) * width
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.16)).frame(height: 3)
                Capsule().fill(tint).frame(width: x + 7, height: 3)
                Circle().fill(.white).shadow(color: .black.opacity(0.5), radius: 2.5, y: 1).frame(width: 14, height: 14).offset(x: x)
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 1).onChanged { onChange(Self.level(at: ($0.location.x - 7) / width)) }.onEnded { _ in onEnd() })
            .onTapGesture(count: 2) {
                onChange(0)
                onEnd()
            }
        }
        .frame(height: 20)
        .accessibilityElement()
        .accessibilityLabel("Level of \(name)")
        .accessibilityValue("\(level.formatted(.number.precision(.fractionLength(0...1)))) decibels")
        .accessibilityAdjustableAction { direction in
            onChange(min(max(level + (direction == .increment ? 1 : -1), -40), 12))
            onEnd()
        }
    }

    // From -40 to 12 dB, with most of the way for the levels that are used the most.
    private static func place(of level: Double) -> Double { 1 - pow((12 - min(max(level, -40), 12)) / 52, 1 / 1.6) }

    private static func level(at place: Double) -> Double {
        let level = 12 - 52 * pow(1 - min(max(place, 0), 1), 1.6)
        return abs(level) < 0.8 ? 0 : (level * 2).rounded() / 2
    }
}
