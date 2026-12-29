import AppKit
import HeliumSong
import HeliumStage
import SwiftUI

/// Everything that lies on top of the whole song: its parts, the ruler, the names of the tracks, and what there is to do with
/// whatever is chosen. The blocks under it are drawn by the stage.
struct SongView: View {
    let studio: Studio
    let songs: SongEditor
    let editor: NoteEditor
    let plugIns: PlugInWindows
    /// Somebody is talking, or an agent is at work.
    let isBusy: Bool

    @State private var tools = CGSize(width: 320, height: 42)

    var body: some View {
        GeometryReader { place in
            let layout = TimelineLayout(in: place.size, shares: TimelineLayout.shares(of: studio.lanes)), glide = songs.sight.glide
            ZStack(alignment: .topLeading) {
                HStack(spacing: 10) {
                    if !studio.form.isLoop { LoopButton(studio: studio) { songs.setLooping($0) }.transition(.opacity) }
                    if place.size.width > 660 { SongTime(studio: studio) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .place(CGRect(x: 20, y: layout.strip.minY, width: layout.frame.minX - 40, height: layout.strip.height))

                TimelineView(.animation(paused: !songs.sight.isGliding)) { _ in
                    let window = glide.window(at: Sight.now)
                    ZStack(alignment: .topLeading) {
                        SongLines(sheet: songs.idea ?? songs.sheet, window: window).place(layout.frame.insetBy(dx: 0, dy: -6))
                        SongRuler(sheet: songs.sheet, form: studio.form, window: window, round: songs.round).place(layout.ruler)
                        Parts(studio: studio, songs: songs, window: window).place(layout.strip)
                        if let gap = songs.gap, layout.frame.height > 0 { Stretch(beats: gap.beats, window: window).place(layout.lane(gap.lane)) }
                    }
                }
                .allowsHitTesting(false)

                SongSurface(songs: songs, layout: layout, lanes: studio.lanes)
                    .place(CGRect(x: layout.frame.minX, y: layout.strip.minY, width: layout.frame.width, height: layout.frame.maxY - layout.strip.minY))

                if songs.idea == nil, !songs.isDragging { AddPart(songs: songs, height: layout.strip.height).position(x: plus(in: layout), y: layout.strip.midY).transition(.opacity) }

                ForEach(studio.lanes, id: \.self) { lane in
                    let rect = layout.lane(lane)
                    if let track = studio.song.tracks[lane] {
                        TrackHead(studio: studio, editor: editor, plugIns: plugIns, lane: lane, track: track, isOpen: false, size: CGSize(width: layout.frame.minX - 40, height: rect.height)) { songs.choose(track: lane) }
                            .place(CGRect(x: 20, y: rect.minY, width: layout.frame.minX - 40, height: rect.height))
                    }
                }

                if songs.idea != nil, !isBusy, studio.back == nil {
                    MakeSong { songs.makeSong() }
                        .position(x: layout.frame.minX + layout.frame.width * 0.525, y: layout.frame.midY)
                        .transition(.scale(scale: 0.94).combined(with: .opacity))
                }

                if let choice = songs.choice, !songs.isDragging, !isBusy {
                    SongTools(studio: studio, songs: songs, choice: choice)
                        .id(identity(of: choice))
                        .fixedSize()
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { tools = $0 }
                        .position(toolPlace(for: choice, in: layout))
                        .transition(.opacity.animation(.smooth(duration: 0.15)))
                }

                if place.size.width >= 760 {
                    ZoomPill(songs: songs).position(x: 20 + ZoomPill.width / 2, y: place.size.height - 28 - 25)
                }
            }
            .animation(.smooth(duration: 0.3), value: songs.idea == nil)
            .animation(.smooth(duration: 0.3), value: isBusy)
            .animation(.smooth(duration: 0.3), value: studio.form.isLoop)
            .onChange(of: layout.frame.width, initial: true) { songs.sight.fit(layout.frame.width) }
        }
    }

    /// The tools of one part and the next are not the same ones, or its name would be that of the last one.
    private func identity(of choice: SongEditor.Choice) -> Int {
        switch choice {
        case .blocks: -1
        case .gap: -2
        case .part(let turn): turn
        }
    }

    private func plus(in layout: TimelineLayout) -> CGFloat { min(max(songs.window.x(of: songs.sheet.length, in: layout.frame) + 20, layout.frame.minX + 18), layout.frame.maxX - 18) }

    /// Over what it is about, or under it if there is no room.
    private func toolPlace(for choice: SongEditor.Choice, in layout: TimelineLayout) -> CGPoint {
        let window = songs.window, rect: CGRect
        func across(_ beats: Range<Double>, _ y: CGRect) -> CGRect {
            let from = max(window.x(of: beats.lowerBound, in: layout.frame), layout.frame.minX), to = min(window.x(of: beats.upperBound, in: layout.frame), layout.frame.maxX)
            return CGRect(x: min(from, layout.frame.maxX), y: y.minY, width: max(to - from, 0), height: y.height)
        }
        switch choice {
        case .blocks(let spots):
            guard let spot = spots.first, let block = songs.sheet[spot] else { return .zero }
            rect = across(block.start..<block.end, layout.lane(spot.lane))
        case .gap(let lane, let beats): rect = across(beats, layout.lane(lane))
        case .part(let turn):
            guard songs.sheet.parts.indices.contains(turn) else { return .zero }
            rect = across(songs.sheet.parts[turn].start..<songs.sheet.parts[turn].end, layout.strip)
        }
        let half = tools.width / 2, x = min(max(rect.midX, layout.frame.minX + half), max(layout.frame.maxX - half, layout.frame.minX + half)), above = rect.minY - tools.height - 7
        let top = above > layout.ruler.maxY ? above : min(rect.maxY + 7, layout.frame.maxY - tools.height)
        return CGPoint(x: x, y: top + tools.height / 2)
    }
}

// MARK: - Parts

/// Every part as wide as it is long, right over its blocks.
private struct Parts: View {
    let studio: Studio
    let songs: SongEditor
    let window: SongSheet.Window

    var body: some View {
        GeometryReader { place in
            let frame = CGRect(origin: .zero, size: place.size), sheet = songs.sheet, chosen = songs.choice, held = songs.heldPart, here = studio.turn
            ZStack(alignment: .topLeading) {
                if let idea = songs.idea {
                    // The loop, and what could follow.
                    ForEach(idea.parts.indices, id: \.self) { index in
                        let part = idea.parts[index], x = window.x(of: part.start, in: frame)
                        PartBlock(name: "", length: "", state: .idea, size: CGSize(width: max(window.x(of: part.end, in: frame) - x - 3, 2), height: place.size.height), edge: 0).offset(x: x)
                    }
                    PartBlock(name: "", length: "", state: .here, size: CGSize(width: max(window.x(of: sheet.length, in: frame) - 3, 2), height: place.size.height), edge: 0)
                } else {
                    ForEach(sheet.parts.indices, id: \.self) { index in
                        let part = sheet.parts[index], x = window.x(of: part.start, in: frame), end = window.x(of: part.end, in: frame)
                        if end > 0, x < place.size.width {
                            let isChosen = held == index || held == nil && chosen == .part(index)
                            PartBlock(name: part.name, length: SongEditor.length(part.length), state: isChosen ? .chosen : here == index ? .here : .usual, size: CGSize(width: max(end - x - 3, 2), height: place.size.height), edge: max(-x, 0))
                                .offset(x: x)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("\(part.name), \(SongEditor.length(part.length)), \(index + 1) of \(sheet.parts.count)")
                                .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
                                .accessibilityAction { songs.choose(.part(index)) }
                                .accessibilityAction(named: "Open in the Studio") { songs.openPart(index) }
                        }
                    }
                }
            }
        }
        .clipped()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Parts of the song")
    }
}

private struct PartBlock: View {
    enum State { case usual, here, chosen, idea }

    let name: String
    let length: String
    let state: State
    let size: CGSize
    /// How much of it is hidden on the left. The name stays where it can be read.
    let edge: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(name).font(.system(size: 13, weight: .semibold)).minimumScaleFactor(0.75)
            if size.width > 116 { Text(length).font(.system(size: 13)).opacity(0.7) }
        }
        .lineLimit(1)
        .foregroundStyle(state == .chosen ? .black : .white)
        .padding(.leading, (size.width < 44 ? 4 : size.width < 90 ? 6 : 9) + (size.width - edge > 70 ? edge : 0))
        .padding(.trailing, size.width < 44 ? 4 : size.width < 90 ? 6 : 9)
        .frame(width: size.width, height: size.height, alignment: .leading)
        .background(.white.opacity(state == .chosen ? 1 : state == .here ? 0.17 : state == .usual ? 0.075 : 0.035), in: .rect(cornerRadius: min(9, size.width / 3)))
        .clipShape(.rect(cornerRadius: min(9, size.width / 3)))
        .animation(.smooth(duration: 0.2), value: state)
    }
}

/// One more part at the end, in which nothing plays yet.
private struct AddPart: View {
    let songs: SongEditor
    let height: CGFloat

    @State private var isHovered = false

    var body: some View {
        Button(action: songs.addPart) {
            Image(systemName: "plus")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isHovered ? .primary : .secondary)
                .frame(width: 36, height: height)
                .background(.white.opacity(isHovered ? 0.16 : 0.075), in: .rect(cornerRadius: 9))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("Add a part")
        .accessibilityLabel("Add a part")
    }
}

// MARK: - Bars

/// Where the parts begin, and the bars if there is room for them.
private struct SongLines: View {
    let sheet: Sheet
    let window: SongSheet.Window

    var body: some View {
        Canvas { context, size in
            let frame = CGRect(origin: .zero, size: size), shading = GraphicsContext.Shading.linearGradient(Gradient(colors: [.white.opacity(0.13), .white.opacity(0.04)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height))
            func line(_ beat: Double) {
                let x = window.x(of: beat, in: frame).rounded()
                if x > 1, x < size.width { context.fill(Path(CGRect(x: x - 1, y: 0, width: 1, height: size.height)), with: shading) }
            }
            for part in sheet.parts { line(part.start) }
            guard size.width / window.span > 12 else { return }
            for bar in Int(window.start / Song.beatsPerBar)...Int(window.end / Song.beatsPerBar) { line(Double(bar) * Song.beatsPerBar) }
        }
        .accessibilityHidden(true)
    }
}

/// The numbers of the bars, the chords, and where the song goes round.
private struct SongRuler: View {
    let sheet: Sheet
    let form: SongForm
    let window: SongSheet.Window
    let round: Range<Double>?

    var body: some View {
        Canvas { context, size in
            let frame = CGRect(origin: .zero, size: size), pace = size.width / window.span, bar = Song.beatsPerBar
            if let round {
                let x = window.x(of: round.lowerBound, in: frame)
                context.fill(Path(roundedRect: CGRect(x: x + 1, y: 0, width: window.x(of: round.upperBound, in: frame) - x - 3, height: 3), cornerRadius: 1.5), with: .color(.white.opacity(0.9)))
            }
            let step = [1, 2, 4, 8, 16, 32].first { Double($0) * bar * pace > 46 } ?? 64
            for number in stride(from: Int(window.start / bar) / step * step, through: Int(window.end / bar), by: step) {
                context.draw(Text("\(number + 1)").font(.system(size: 13).monospacedDigit()).foregroundStyle(.tertiary), at: CGPoint(x: window.x(of: Double(number) * bar, in: frame) + 7, y: 0), anchor: .topLeading)
            }
            guard pace > 14 else { return }
            for (turn, part) in sheet.parts.enumerated() where part.end > window.start && part.start < window.end && form.order.indices.contains(turn) {
                for change in form.section(in: turn).loop.chords.named(in: part.length) where part.start + change.beat >= window.start {
                    let beat = part.start + change.beat, isFirst = beat.truncatingRemainder(dividingBy: bar) == 0
                    context.draw(Text(change.name).font(.system(size: 13, weight: .semibold)), at: CGPoint(x: window.x(of: beat, in: frame) + (isFirst ? 28 : 7), y: 0), anchor: .topLeading)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Where the needle is, and how long the song takes.
private struct SongTime: View {
    let studio: Studio

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.25, paused: !studio.isPlaying || studio.view != .song)) { _ in
            let tempo = studio.form.tempo
            Text("\(Text(time(studio.place / tempo * 60)).fontWeight(.semibold).foregroundStyle(.primary)) / \(time(studio.form.beats / tempo * 60))")
                .foregroundStyle(.secondary)
                .font(.system(size: 13).monospacedDigit())
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Time")
    }

    private func time(_ seconds: Double) -> String { Duration.seconds(seconds.rounded(.down)).formatted(.time(pattern: .minuteSecond)) }
}

/// An empty stretch that somebody has chosen.
private struct Stretch: View {
    let beats: Range<Double>
    let window: SongSheet.Window

    var body: some View {
        GeometryReader { place in
            let frame = CGRect(origin: .zero, size: place.size), x = window.x(of: beats.lowerBound, in: frame), end = window.x(of: beats.upperBound, in: frame)
            RoundedRectangle(cornerRadius: 8)
                .fill(.white.opacity(0.06))
                .strokeBorder(.white.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .frame(width: max(end - x - 2, 4), height: place.size.height * 0.8)
                .offset(x: x, y: place.size.height * 0.1)
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

// MARK: - Buttons

private struct MakeSong: View {
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "rectangle.3.group.fill").font(.system(size: 18))
                Text("Make it a song").font(.system(size: 18, weight: .semibold))
            }
            .foregroundStyle(.black)
            .padding(.leading, 22)
            .padding(.trailing, 28)
            .frame(height: 56)
            .background(.white, in: .capsule)
            .shadow(color: .white.opacity(0.3), radius: 30)
            .contentShape(.capsule)
            .scaleEffect(isHovered ? 1.03 : 1)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.smooth(duration: 0.2), value: isHovered)
        .help("Lays your loop out as a whole song, which you can change as you like")
        .accessibilityLabel("Make it a song")
    }
}

private struct ZoomPill: View {
    let songs: SongEditor

    static let width: CGFloat = 172

    var body: some View {
        HStack(spacing: 0) {
            part("Zoom out", 32) { songs.sight.zoom(by: 1 / 1.8) } label: { Image(systemName: "minus") }
            part("See the whole song", Self.width - 70, action: songs.sight.showAll) { Text("Whole song") }
            part("Zoom in", 32) { songs.sight.zoom(by: 1.8) } label: { Image(systemName: "plus") }
        }
        .font(.system(size: 13, weight: .medium))
        .padding(3)
        .frame(width: Self.width, height: 38)
        .glassEffect(.regular, in: .capsule)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Zoom")
    }

    private func part(_ name: String, _ width: CGFloat, action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button(action: action) { label().frame(width: width, height: 32).contentShape(.capsule) }
            .buttonStyle(Hovered())
            .help(name)
            .accessibilityLabel(name)
    }

    private struct Hovered: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

        private struct Face: View {
            let configuration: Configuration
            @State private var isHovered = false

            var body: some View {
                configuration.label
                    .background(.white.opacity(configuration.isPressed ? 0.2 : isHovered ? 0.13 : 0), in: .capsule)
                    .onHover { isHovered = $0 }
            }
        }
    }
}

// MARK: - Tools

/// What there is to do with whatever is chosen, right next to it.
private struct SongTools: View {
    let studio: Studio
    let songs: SongEditor
    let choice: SongEditor.Choice

    var body: some View {
        HStack(spacing: 2) {
            switch choice {
            case .blocks(let spots): blocks(spots)
            case .part(let turn): if songs.sheet.parts.indices.contains(turn) { part(songs.sheet.parts[turn]) }
            case .gap(let lane, let beats): gap(lane, beats)
            }
        }
        .buttonStyle(ToolButton())
        .font(.system(size: 13, weight: .medium))
        .padding(5)
        .glassEffect(.regular.tint(.black.opacity(0.45)), in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("What is chosen")
    }

    @ViewBuilder
    private func blocks(_ spots: [Sheet.Spot]) -> some View {
        if let first = spots.first, let block = songs.sheet[first] {
            title(spots.count > 1 ? "\(spots.count) blocks" : songs.name(of: first.lane), spots.count > 1 ? "" : SongEditor.length(block.length))
            if spots.count == 1 { Button(block.notes.isEmpty ? "Open" : "Notes") { songs.open(first) }.help(block.notes.isEmpty ? "Open it in the Studio" : "See its notes in the Studio, and change them") }
            Button("Copy", action: songs.copy).help("The same again right behind it, ⌘D")
            // The needle moves on, and nothing else tells this view.
            TimelineView(.animation(minimumInterval: 0.2, paused: !studio.isPlaying)) { _ in
                if songs.canCut { Button("Cut here", action: songs.cut).help("Cut at the needle, S") }
            }
            if songs.alike.count > 1 { Button("All \(songs.alike.count) like this", action: songs.chooseAlike).help("Choose every place where the same is played") }
            Button("Delete", action: songs.remove).help("Delete")
        }
    }

    @ViewBuilder
    private func part(_ part: Sheet.Part) -> some View {
        let bars = part.length / Song.beatsPerBar
        PartName(name: part.name, rename: songs.rename)
        if bars > 1 { Button { songs.lengthen(by: -(bars > 4 ? 4 : 1) * Song.beatsPerBar) } label: { Image(systemName: "minus") }.accessibilityLabel("Shorter").help("Shorter") }
        title(SongEditor.length(part.length), "")
        Button { songs.lengthen(by: (bars >= 4 ? 4 : 1) * Song.beatsPerBar) } label: { Image(systemName: "plus") }.accessibilityLabel("Longer").help("Longer")
        Button("Copy", action: songs.copy).help("The same again right behind it, ⌘D")
        if let other = songs.other { Button("Take it from “\(other.version)”", action: songs.takeFromOther).help("This part as it is in the other version") }
        if songs.sheet.parts.count > 1 { Button("Delete", action: songs.remove).help("Delete") }
    }

    @ViewBuilder
    private func gap(_ lane: Lane, _ beats: Range<Double>) -> some View {
        title(songs.name(of: lane), SongEditor.bars(beats))
        ForEach(songs.phrases) { phrase in Button(phrase.name) { songs.fill(with: phrase) }.help("Play this here too") }
        if songs.phrases.isEmpty { Text("Say what should play here").foregroundStyle(.secondary).padding(.trailing, 10) }
    }

    private func title(_ name: String, _ detail: String) -> some View {
        HStack(spacing: 6) {
            Text(name)
            if !detail.isEmpty { Text(detail).foregroundStyle(.secondary).fontWeight(.regular) }
        }
        .lineLimit(1)
        .padding(.horizontal, 9)
    }
}

private struct PartName: View {
    let name: String
    let rename: (String) -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("Name of the part", text: $text)
            .textFieldStyle(.plain)
            .focused($isFocused)
            .padding(.horizontal, 10)
            .frame(width: 116, height: 32)
            .background(.white.opacity(isFocused ? 0.22 : 0.14), in: .rect(cornerRadius: 11))
            .onAppear { text = name }
            .onChange(of: name) { text = name }
            .onSubmit { isFocused = false }
            .onChange(of: isFocused) { if !isFocused { done() } }
            .onExitCommand {
                text = name
                isFocused = false
            }
    }

    private func done() {
        let new = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if new.isEmpty || new == name { text = name } else { rename(new) }
    }
}

private struct ToolButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        let configuration: Configuration
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .lineLimit(1)
                .padding(.horizontal, 11)
                .frame(minWidth: 32)
                .frame(height: 32)
                .background(.white.opacity(configuration.isPressed ? 0.28 : isHovered ? 0.2 : 0.09), in: .rect(cornerRadius: 11))
                .contentShape(.rect(cornerRadius: 11))
                .onHover { isHovered = $0 }
        }
    }
}

// MARK: - The hand

/// Where the hand meets the parts, the ruler and the blocks. It draws nothing.
private struct SongSurface: NSViewRepresentable {
    let songs: SongEditor
    let layout: TimelineLayout
    let lanes: [Lane]

    func makeNSView(context: Context) -> Surface { Surface(self) }
    func updateNSView(_ view: Surface, context: Context) { view.surface = self }

    final class Surface: NSView {
        var surface: SongSurface
        private var hand = Hand.none

        private enum Hand { case none, holding, seeking }
        private enum Spot { case part(Int, isEnd: Bool), ruler, lane(Lane), nothing }

        init(_ surface: SongSurface) {
            self.surface = surface
            super.init(frame: .zero)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .inVisibleRect], owner: self))
            setAccessibilityElement(false)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override var isFlipped: Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        private var songs: SongEditor { surface.songs }
        private var layout: TimelineLayout { surface.layout }

        /// In the coordinates of the window's content, like the layout.
        private func place(_ event: NSEvent) -> CGPoint {
            let point = convert(event.locationInWindow, from: nil)
            return CGPoint(x: point.x + layout.frame.minX, y: point.y + layout.strip.minY)
        }

        private func beat(at point: CGPoint) -> Double { songs.window.beat(at: point.x, in: layout.frame) }

        /// The lane at a height. Above and below them all, it is the one that is closest.
        private func lane(at y: CGFloat) -> Lane? {
            surface.lanes.first { layout.lane($0).minY <= y && y < layout.lane($0).maxY } ?? surface.lanes.min { abs(layout.lane($0).midY - y) < abs(layout.lane($1).midY - y) }
        }

        private func spot(at point: CGPoint) -> Spot {
            let beat = beat(at: point)
            if point.y < layout.strip.maxY {
                let parts = songs.sheet.parts
                guard songs.idea == nil, let turn = parts.indices.last(where: { parts[$0].start <= beat }), beat < parts[turn].end else { return .nothing }
                return .part(turn, isEnd: parts[turn].length * songs.pace > 24 && (parts[turn].end - beat) * songs.pace < 12)
            }
            if point.y < layout.frame.minY - 8 { return .ruler }
            return lane(at: point.y).map(Spot.lane) ?? .nothing
        }

        // MARK: - The mouse

        override func mouseDown(with event: NSEvent) {
            window?.makeFirstResponder(nil)                                   // a name that somebody has typed is done
            let point = place(event), beat = beat(at: point)
            switch spot(at: point) {
            case .part(let turn, let isEnd):
                if event.clickCount == 2 { return songs.openPart(turn) }
                songs.press(part: turn, at: beat, isEnd: isEnd)
                hand = .holding
            case .ruler:
                songs.seek(to: beat)
                hand = .seeking
            case .lane(let lane):
                if event.clickCount == 2, let (spot, _) = songs.find(beat, on: lane) { return songs.open(spot) }
                songs.press(at: beat, on: lane)
                hand = .holding
            case .nothing: songs.choose(nil)
            }
        }

        override func mouseDragged(with event: NSEvent) {
            let point = place(event)
            switch hand {
            case .holding:
                songs.pull(to: beat(at: point), on: lane(at: point.y), copying: event.modifierFlags.contains(.option))
                if songs.isDragging { NSCursor.closedHand.set() }
            case .seeking: songs.scrub(to: beat(at: point))
            case .none: break
            }
        }

        override func mouseUp(with event: NSEvent) {
            if case .holding = hand { songs.letGo(adding: event.modifierFlags.contains(.shift)) }
            hand = .none
            point(event)
        }

        /// The other button only chooses what is under it.
        override func rightMouseDown(with event: NSEvent) {
            let point = place(event), beat = beat(at: point)
            switch spot(at: point) {
            case .part(let turn, _): songs.choose(.part(turn))
            case .lane(let lane): if let (spot, _) = songs.find(beat, on: lane) { songs.choose(spot) }
            case .ruler, .nothing: break
            }
        }

        override func scrollWheel(with event: NSEvent) {
            let step = event.hasPreciseScrollingDeltas ? 1 : 12.0
            if event.modifierFlags.contains(.command) {
                songs.sight.zoom(by: exp(event.scrollingDeltaY * step * 0.01), at: place(event).x - layout.frame.minX, isNow: true)
            } else {
                songs.sight.scroll(by: -(abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY) * step)
            }
        }

        override func magnify(with event: NSEvent) { songs.sight.zoom(by: 1 + event.magnification, at: place(event).x - layout.frame.minX, isNow: true) }

        override func smartMagnify(with event: NSEvent) {
            if songs.sight.isZoomed { songs.sight.showAll() } else { songs.sight.zoom(by: 6, at: place(event).x - layout.frame.minX) }
        }

        // MARK: - The pointer

        override func mouseMoved(with event: NSEvent) { point(event) }
        override func cursorUpdate(with event: NSEvent) { point(event) }
        override func mouseExited(with event: NSEvent) { songs.point(at: nil, on: nil) }

        private func point(_ event: NSEvent) {
            let point = place(event), beat = beat(at: point)
            switch spot(at: point) {
            case .part(_, let isEnd):
                songs.point(at: nil, on: nil)
                (isEnd ? NSCursor.resizeLeftRight : .arrow).set()
            case .lane(let lane):
                songs.point(at: beat, on: lane)
                switch songs.find(beat, on: lane)?.grip {
                case .move: NSCursor.openHand.set()
                case .start, .end: NSCursor.resizeLeftRight.set()
                case nil: NSCursor.arrow.set()
                }
            case .ruler, .nothing:
                songs.point(at: nil, on: nil)
                NSCursor.arrow.set()
            }
        }
    }
}
