import HeliumSong
import HeliumStage
import SwiftUI

/// The song from start to end: its sections, one after the other, each as wide as it is long. A click goes there, and a hand
/// can put them in another order. As long as there is only a loop, all there is to see is how to make a song of it.
struct SectionStrip: View {
    let studio: Studio
    /// How much room there is.
    let size: CGSize

    @State private var renamed: SongForm.Section?
    @State private var name = ""
    /// The one that is being moved, and how far it is from its place.
    @State private var held: (turn: Int, way: CGFloat)?

    private static let gap: CGFloat = 4, narrowest: CGFloat = 64, widest: CGFloat = 150, plus: CGFloat = 38

    var body: some View {
        let form = studio.form, widths = widths(of: form.order)
        ScrollViewReader { strip in
            ScrollView(.horizontal) {
                HStack(spacing: Self.gap) {
                    if !form.isLoop {
                        ForEach(form.order.indices, id: \.self) { turn in
                            block(turn, of: form, width: widths[turn])
                                .offset(x: shift(of: turn, widths))
                                .animation(.smooth(duration: 0.25), value: held?.turn == turn ? 0 : shift(of: turn, widths))
                                .zIndex(held?.turn == turn ? 1 : 0)
                                .gesture(drag(turn, widths))
                        }
                    }
                    more(form)
                }
                .frame(height: size.height)
            }
            .scrollIndicators(.never)
            .scrollDisabled(widths.reduce(Self.plus) { $0 + $1 + Self.gap } <= size.width)
            .onChange(of: studio.turn) { withAnimation(.smooth) { strip.scrollTo(studio.turn) } }
        }
        .animation(.smooth(duration: 0.35), value: form.isLoop)
        .alert("Rename Section", isPresented: Binding { renamed != nil } set: { if !$0 { renamed = nil } }, presenting: renamed) { section in
            TextField("Name", text: $name)
            Button("Rename") { studio.renameSection(section.id, to: name) }
            Button("Cancel", role: .cancel) {}
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sections")
    }

    private func widths(of order: [SongForm.Turn]) -> [CGFloat] {
        let room = size.width - Self.plus - CGFloat(order.count) * Self.gap, one = min(room / CGFloat(order.reduce(0) { $0 + $1.times }), Self.widest)
        return order.map { max(CGFloat($0.times) * one, Self.narrowest) }
    }

    // MARK: - A section

    private func block(_ turn: Int, of form: SongForm, width: CGFloat) -> some View {
        let section = form.section(in: turn), times = form.order[turn].times, heard = form.lanes(in: turn), isHere = turn == studio.turn
        return SectionBlock(studio: studio, name: section.name, times: times, tints: Lane.allCases.filter(heard.contains).map(\.tint), isHere: isHere, isAside: studio.isLooping && !isHere, size: CGSize(width: width, height: size.height))
            .onTapGesture { studio.go(to: turn) }
            .contextMenu {
                Button("Rename…") { (name, renamed) = (section.name, section) }
                Picker("Repeat", selection: Binding { times } set: { studio.setTimes($0, of: turn) }) {
                    ForEach(Set([1, 2, 3, 4, 6, 8, times]).sorted(), id: \.self) { Text($0 == 1 ? "Once" : "\($0) Times").tag($0) }
                }
                .pickerStyle(.menu)
                Menu("Tracks") {
                    ForEach(Lane.allCases.reversed().filter { section.loop.tracks[$0] != nil }, id: \.self) { lane in
                        Toggle(section.loop.tracks[lane]?.name ?? "", isOn: Binding { section.loop.tracks[lane]?.isResting == false } set: { studio.setResting(!$0, lane, in: section.id) })
                    }
                }
                Divider()
                Button("Play It Again") { studio.playAgain(section.id, after: turn) }
                Button("Copy to a New Section") { studio.addSection(section.name, after: turn) }
                Divider()
                Button("Remove", role: .destructive) { studio.removeTurn(turn) }
                    .disabled(form.order.count == 1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(section.name)\(times == 1 ? "" : ", \(times) times"), \(turn + 1) of \(form.order.count)")
            .accessibilityAddTraits(isHere ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { studio.go(to: turn) }
    }

    /// New sections start as a copy of the one that plays, because the verses and the choruses of a song have a lot in common.
    private func more(_ form: SongForm) -> some View {
        Menu {
            ForEach(SongForm.names, id: \.self) { name in Button(form.freeName(like: name)) { studio.addSection(name) } }
            if !form.isLoop {
                Divider()
                Menu("Play Again") { ForEach(form.sections) { section in Button(section.name) { studio.playAgain(section.id) } } }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus").font(.system(size: 12, weight: .semibold))
                if form.isLoop { Text("Section").font(.system(size: 13, weight: .medium)) }
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 11)
            .frame(height: size.height)
            .background(.white.opacity(0.065), in: .rect(cornerRadius: SectionBlock.corner))
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize()
        .help("Add a section. It starts as a copy of the one that plays")
        .accessibilityLabel("Add a section")
    }

    // MARK: - Another order

    private func drag(_ turn: Int, _ widths: [CGFloat]) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { held = (turn, $0.translation.width) }
            .onEnded { _ in
                let place = place(widths), before = widths.enumerated().filter { $0.offset != turn }.prefix(place).reduce(0) { $0 + $1.element + Self.gap }
                withAnimation(.smooth(duration: 0.2)) {
                    held?.way = before - start(of: turn, widths)
                } completion: {
                    // Everything is where it belongs already, so nothing has to move any more.
                    var still = Transaction()
                    still.disablesAnimations = true
                    withTransaction(still) {
                        held = nil
                        studio.move(turn, to: place)
                    }
                }
            }
    }

    private func start(of turn: Int, _ widths: [CGFloat]) -> CGFloat { widths.prefix(turn).reduce(0) { $0 + $1 + Self.gap } }

    /// Where the one in the hand would go: behind all of those whose middle it has passed.
    private func place(_ widths: [CGFloat]) -> Int {
        guard let held, widths.indices.contains(held.turn) else { return 0 }
        let middle = start(of: held.turn, widths) + widths[held.turn] / 2 + held.way
        return widths.indices.count { $0 != held.turn && start(of: $0, widths) + widths[$0] / 2 < middle }
    }

    /// The others make room for it.
    private func shift(of turn: Int, _ widths: [CGFloat]) -> CGFloat {
        guard let held, widths.indices.contains(held.turn) else { return 0 }
        if turn == held.turn { return held.way }
        let place = place(widths), room = widths[held.turn] + Self.gap
        return turn > held.turn && turn <= place ? -room : turn < held.turn && turn >= place ? room : 0
    }
}

/// The name of a section, how often it goes round, and a line of light for every track that is heard in it.
private struct SectionBlock: View {
    let studio: Studio
    let name: String
    let times: Int
    /// The drums first, which are at the bottom.
    let tints: [Color]
    let isHere: Bool
    /// The song doesn't get here, because it stays with another section.
    let isAside: Bool
    let size: CGSize

    @State private var isHovered = false

    static let corner: CGFloat = 9

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(.white.opacity(isHere ? 0.14 : isHovered ? 0.11 : 0.065))
            if isHere { SectionNeedle(studio: studio) }
            Canvas { context, size in
                let step = min(size.height * 0.34 / CGFloat(max(tints.count, 1)), 3), thick = max(step * 0.6, 0.6)
                for (index, tint) in tints.enumerated() {
                    context.fill(Path(CGRect(x: 9, y: size.height - 5 - CGFloat(index) * step - thick, width: max(size.width - 18, 0), height: thick)), with: .color(tint.opacity(0.85)))
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(name).font(.system(size: 13, weight: .semibold))
                if times > 1 { Text("×\(times)").font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.top, size.height < 34 ? 1 : 4)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(.rect(cornerRadius: Self.corner))
        .contentShape(.rect(cornerRadius: Self.corner))
        .opacity(isAside ? isHovered ? 0.8 : 0.5 : 1)
        .onHover { isHovered = $0 }
        .animation(.smooth(duration: 0.2), value: isHovered)
        .animation(.smooth(duration: 0.3), value: isAside)
        .help(isHere ? "" : "Go to \(name)")
    }
}

/// How far the section that plays has come.
private struct SectionNeedle: View {
    let studio: Studio

    var body: some View {
        // Nobody sees it anywhere but in the timeline.
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !studio.isPlaying || studio.view != .studio)) { _ in
            Canvas { context, size in
                let x = size.width * studio.progress(at: studio.moment.beat)
                context.fill(Path(CGRect(x: 0, y: 0, width: x, height: size.height)), with: .color(.white.opacity(0.1)))
                if x > 0 { context.fill(Path(CGRect(x: x - 1, y: 0, width: 1.5, height: size.height)), with: .color(.white.opacity(0.75))) }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Stays with the section that plays, or lets the song go on to the next one.
struct LoopButton: View {
    let studio: Studio

    @State private var isHovered = false

    var body: some View {
        let isOn = studio.isLooping
        Button { studio.setLooping(!isOn) } label: {
            HStack(spacing: 5) {
                Image(systemName: "repeat").font(.system(size: 11, weight: .semibold))
                Text("Loop").font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(isOn ? .black : .secondary)
            .padding(.horizontal, 11)
            .frame(height: 26)
            .background(.white.opacity(isOn ? 1 : isHovered ? 0.2 : 0.1), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.smooth(duration: 0.2), value: isOn)
        .help(isOn ? "Play the song to its end" : "Stay with this section")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
