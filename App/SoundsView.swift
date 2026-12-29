import HeliumSong
import HeliumStage
import SwiftUI

/// The playground for sounds. One of them is large, and the stage draws it as light. Everything that can be done with it is right below, and
/// everything that is done to it is heard at once.
struct SoundsView: View {
    let studio: Studio
    let lab: Lab
    /// How much room the panel on the right takes.
    let panel: CGFloat
    /// Hands something to the agent, as if somebody had said it.
    let say: (String) -> Void

    private nonisolated static let space = "Sounds"

    var body: some View {
        GeometryReader { window in
            let isLow = window.size.height < 700, ideas = studio.bench.sounds.ideas
            VStack(spacing: isLow ? 8 : 14) {
                if ideas.count > 1 {
                    HStack(spacing: 10) { ForEach(ideas) { idea in Idea(lab: lab, sound: idea) } }
                        .frame(height: isLow ? 50 : 62)
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel("Ideas")
                }
                Color.clear
                    .contentShape(.rect)
                    .overlay { if lab.sound == nil { FirstWords(say: say) } }
                    .onTapGesture { lab.hear() }
                    .help(lab.sound == nil ? "" : "Click to hear it")
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(lab.sound.map { "Play \($0.name)" } ?? "")
                    .accessibilityAddTraits(.isButton)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { lab.frame = $0 }
                    .frame(minHeight: 90)
                if let sound = lab.sound {
                    SoundKeys(lab: lab, sound: sound).frame(height: isLow ? 34 : 44)
                    About(studio: studio, lab: lab, sound: sound)
                    Dials(lab: lab, sound: sound)
                }
            }
            .padding(EdgeInsets(top: 76, leading: 32, bottom: 104, trailing: panel > 0 ? panel : 32))
            .animation(.smooth(duration: 0.35), value: ideas.map(\.id))
            .frame(width: window.size.width, height: window.size.height)
        }
        .coordinateSpace(.named(Self.space))
        .onChange(of: studio.bench.sounds, initial: true) { lab.catchUp() }
    }
}

/// Before there is any sound, all there is to do is to ask for one.
private struct FirstWords: View {
    let say: (String) -> Void

    private static let examples = ["Epic trumpets, like in a film trailer", "One hit that shakes the room", "Glass that sings"]

    var body: some View {
        // The light of a sound that nobody has made yet goes through between the question and the answers.
        VStack(spacing: 72) {
            Text("What should it sound like?").font(.system(size: 26, weight: .semibold)).frame(height: 104, alignment: .bottom)
            VStack(spacing: 18) {
                Text("Hold Space and say it in your own words, or start with one of these.").font(.system(size: 14)).foregroundStyle(.secondary)
                Flow(spacing: 8) { ForEach(Self.examples, id: \.self) { example in Chip(text: "“\(example)”", isOn: false, widest: 320) { say("Make me a sound: \(example)") } } }
                    .frame(maxWidth: 720)
            }
            .frame(height: 104, alignment: .top)
        }
        .multilineTextAlignment(.center)
    }
}

// MARK: - Ideas

/// One of the last three that came back. A click makes it the large one.
private struct Idea: View {
    let lab: Lab
    let sound: OwnSound

    @State private var isHovered = false

    var body: some View {
        let isChosen = lab.sound?.id == sound.id
        Button { lab.choose(sound.id) } label: {
            HStack(spacing: 10) {
                Glyph(lab: lab, sound: sound).frame(width: 84, height: 46)
                Text(sound.name).font(.system(size: 14, weight: .medium)).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white.opacity(isChosen ? 0.13 : isHovered ? 0.11 : 0.055), in: .rect(cornerRadius: 16))
            .overlay { if isChosen { RoundedRectangle(cornerRadius: 16).strokeBorder(.white, lineWidth: 2) } }
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(sound.about)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// A small picture of a sound, in the same colours as the large one.
struct Glyph: View {
    let lab: Lab
    let sound: OwnSound

    var body: some View {
        let portrait = lab.portrait(of: sound)
        Canvas { context, size in
            guard let portrait else { return }
            let count = Portrait.moments, places = stride(from: 0, to: count, by: 4).map { min($0, count - 1) } + [count - 1], middle = size.height / 2
            let heights = places.map { CGFloat(pow(Double(max(portrait.shape[$0], 0)), 0.62)) }
            func point(_ index: Int, _ way: Double) -> CGPoint { CGPoint(x: CGFloat(places[index]) / CGFloat(count - 1) * size.width, y: middle + heights[index] * size.height * 0.46 * way) }
            let stops = stride(from: 0, to: count, by: 16).map { Gradient.Stop(color: Color(light: SoundSketch.color(of: Double(portrait.brightness[$0]))), location: Double($0) / Double(count - 1)) }
            let light = GraphicsContext.Shading.linearGradient(Gradient(stops: stops), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0))
            var body = Path()
            body.addLines(places.indices.map { point($0, -1) } + places.indices.reversed().map { point($0, 1) })
            context.blendMode = .plusLighter
            context.opacity = 0.25
            context.fill(body, with: light)
            context.opacity = 0.85
            for (start, turns) in [(0.3, 9.0), (2.1, 13), (3.6, 7), (5.0, 17)] {
                var strand = Path()
                strand.addLines(places.indices.map { point($0, sin(start + Double(places[$0]) / Double(count - 1) * turns) * 0.8) })
                context.stroke(strand, with: light, style: StrokeStyle(lineWidth: 1.2, lineJoin: .round))
            }
        }
        .opacity(portrait == nil ? 0 : 1)
        .animation(.smooth(duration: 0.3), value: portrait == nil)
        .task(id: sound.id) { await lab.portray(sound) }
        .accessibilityHidden(true)
    }
}

extension Color {
    /// Linear light, in Display P3.
    init(light: SIMD3<Float>) {
        guard let space = CGColorSpace(name: CGColorSpace.linearDisplayP3), let color = CGColor(colorSpace: space, components: [CGFloat(light.x), CGFloat(light.y), CGFloat(light.z), 1]) else { self = .white; return }
        self = Color(cgColor: color)
    }
}

// MARK: - The large one

/// Lower and higher, or the drums of a kit.
private struct SoundKeys: View {
    let lab: Lab
    let sound: OwnSound

    var body: some View {
        HStack(spacing: 5) {
            if sound.kind == .kit {
                ForEach(Array(sound.hits.enumerated()), id: \.offset) { _, hit in
                    let name = hit.name.isEmpty ? hit.drum?.name ?? "" : hit.name
                    Key(name: name.firstUppercased) { lab.hear(hit) }.accessibilityLabel(name)
                }
            } else {
                Text("Lower").padding(.trailing, 8)
                ForEach(Lab.keys, id: \.self) { steps in
                    Key { lab.hear(steps) }
                        .frame(maxWidth: 62)
                        .accessibilityLabel(steps == 0 ? "As it is" : "\(abs(steps)) steps \(steps < 0 ? "lower" : "higher")")
                }
                Text("Higher").padding(.leading, 8)
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(sound.kind == .kit ? "Drums" : "Lower and higher")
    }

    private struct Key: View {
        var name = ""
        let press: () -> Void

        @State private var isDown = false
        @State private var isHovered = false

        var body: some View {
            RoundedRectangle(cornerRadius: 11)
                .fill(.white.opacity(isDown ? 1 : isHovered ? 0.17 : 0.085))
                .overlay { if !name.isEmpty { Text(name).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 6).foregroundStyle(isDown ? .black : .primary) } }
                .contentShape(.rect)
                .onHover { isHovered = $0 }
                // It is heard when the finger comes down, not when it goes up again.
                .gesture(DragGesture(minimumDistance: 0).onChanged { _ in
                    guard !isDown else { return }
                    isDown = true
                    press()
                }.onEnded { _ in isDown = false })
                .animation(.smooth(duration: isDown ? 0.02 : 0.25), value: isDown)
                .animation(.smooth(duration: 0.15), value: isHovered)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default, press)
        }
    }
}

/// What it is called, and where it can go.
private struct About: View {
    let studio: Studio
    let lab: Lab
    let sound: OwnSound

    @State private var name = ""
    @State private var isChoosing = false
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                TextField("Name", text: $name)
                    .textFieldStyle(.plain)
                    .font(.system(size: 26, weight: .semibold))
                    .focused($isFocused)
                    .onSubmit { isFocused = false }
                    .onExitCommand { (name, isFocused) = (sound.name, false) }
                    .onChange(of: isFocused) { if !isFocused { lab.rename(to: name) } }
                    .onChange(of: sound.name, initial: true) { name = sound.name }
                    .help("Click to rename it")
                Text(sound.about.isEmpty ? " " : sound.about).font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(1)
            }
            if lab.isKept { kept } else {
                Button("Keep It", action: lab.keep).buttonStyle(Large(isBright: true)).help("Puts it into your pack")
            }
            Button("Use in the Song") { isChoosing = true }
                .buttonStyle(Large(isBright: false))
                .popover(isPresented: $isChoosing, arrowEdge: .top) {
                    Places(studio: studio, lab: lab) { lane in
                        isChoosing = false
                        lab.use(on: lane)
                    }
                }
        }
    }

    /// It is in a pack already, and can go to another one.
    private var kept: some View {
        let packs = studio.bench.sounds.packs, here = studio.bench.sounds.pack(of: sound.id)
        return Menu {
            if packs.count > 1 {
                Section("Move it to") { ForEach(packs.filter { $0.id != here?.id }) { pack in Button(pack.name) { lab.tidy { $0.keep(sound.id, in: pack.id) } } } }
            }
            Button("Remove from “\(here?.name ?? "")”", role: .destructive) { lab.tidy { $0.remove(sound.id) } }
        } label: {
            Text("In “\(here?.name ?? "")”").lineLimit(1)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(Large(isBright: false))
        .fixedSize()
    }

    private struct Large: ButtonStyle {
        let isBright: Bool

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isBright ? .black : .primary)
                .padding(.horizontal, 20)
                .frame(height: 44)
                .background(.white.opacity(isBright ? configuration.isPressed ? 0.8 : 1 : configuration.isPressed ? 0.26 : 0.13), in: .capsule)
                .contentShape(.capsule)
        }
    }
}

/// A track of its own, or the place of a sound that a track has now.
struct Places: View {
    let studio: Studio
    let lab: Lab
    let use: (Lane?) -> Void

    var body: some View {
        let places = lab.places, old = places.filter(\.isOld), others = places.filter { !$0.isOld }
        VStack(alignment: .leading, spacing: 2) {
            ForEach(old, id: \.lane) { place in Row(text: "Renew it on \(place.name)", tint: place.lane.tint) { use(place.lane) } }
            Row(text: "On a new track", tint: .white) { use(nil) }
            if !others.isEmpty {
                Text("Instead of the sound of").font(.system(size: 12)).foregroundStyle(.secondary).padding(EdgeInsets(top: 8, leading: 12, bottom: 2, trailing: 12))
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) { ForEach(others, id: \.lane) { place in Row(text: place.name, tint: place.lane.tint) { use(place.lane) } } }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 280)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(8)
        .frame(width: 250)
    }

    private struct Row: View {
        let text: String
        let tint: Color
        let action: () -> Void

        @State private var isHovered = false

        var body: some View {
            Button(action: action) {
                HStack(spacing: 10) {
                    Circle().fill(tint).frame(width: 10, height: 10)
                    Text(text).font(.system(size: 14, weight: .medium)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(.white.opacity(isHovered ? 0.13 : 0), in: .rect(cornerRadius: 11))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
        }
    }
}

// MARK: - Dials

/// Six of them, in everyday words. In the middle is the sound as it was made.
private struct Dials: View {
    let lab: Lab
    let sound: OwnSound

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 40), count: 3), spacing: 6) {
            ForEach(Dial.allCases, id: \.self) { dial in Slider(dial: dial, value: lab.value(of: dial), turn: { lab.turn(dial, to: $0) }, letGo: lab.letGo) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Dials")
    }

    private struct Slider: View {
        let dial: Dial
        let value: Double
        let turn: (Double) -> Void
        let letGo: () -> Void

        private static let knob: CGFloat = 20

        var body: some View {
            VStack(spacing: 0) {
                HStack {
                    Text(dial.ends.low.firstUppercased)
                    Spacer()
                    Text(dial.ends.high.firstUppercased)
                }
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                GeometryReader { track in
                    let width = track.size.width - Self.knob, x = (value + 1) / 2 * width, middle = width / 2
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.16)).frame(height: 4)
                        Rectangle().fill(.white.opacity(0.35)).frame(width: 1.5, height: 9).offset(x: middle + Self.knob / 2 - 0.75)
                        Capsule().fill(.white).frame(width: abs(x - middle), height: 4).offset(x: min(x, middle) + Self.knob / 2)
                        Circle().fill(.white).shadow(color: .black.opacity(0.5), radius: 3, y: 1).frame(width: Self.knob, height: Self.knob).offset(x: x)
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 0).onChanged { turn(($0.location.x - Self.knob / 2) / max(width, 1) * 2 - 1) }.onEnded { _ in letGo() })
                    .simultaneousGesture(TapGesture(count: 2).onEnded {
                        turn(0)
                        letGo()
                    })
                }
                .frame(height: 28)
            }
            .help("Double-click to put it back in the middle")
            .accessibilityElement()
            .accessibilityLabel("\(dial.ends.low) to \(dial.ends.high)")
            .accessibilityValue(value == 0 ? "as it was made" : "\(Int(abs(value) * 100)) percent \(value < 0 ? dial.ends.low : dial.ends.high)")
            .accessibilityAdjustableAction { direction in
                turn(value + (direction == .increment ? 0.1 : -0.1))
                letGo()
            }
        }
    }
}

// MARK: - Packs

/// The sounds that somebody keeps. A click makes one the large one, and plays it.
struct PackPanel: View {
    let studio: Studio
    let lab: Lab
    /// Lets somebody type what the next sound should be like.
    let ask: () -> Void

    @State private var search = ""

    var body: some View {
        let sounds = studio.bench.sounds, pads = lab.pads(matching: search), playing = sounds.kept.isEmpty ? [] : played
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(sounds.packs.count > 1 ? "My sample packs" : "My sample pack").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button("Add…", action: openPack)
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(.white.opacity(0.09), in: .capsule)
                    .help("Take in a sample pack: a folder, a zip file or a SoundFont")
            }
            .padding(.leading, 12)
            .padding(.trailing, 6)
            Flow(spacing: 6) {
                ForEach(sounds.packs) { pack in
                    NameChip(name: pack.name, isOn: pack.id == lab.openPack?.id && search.isEmpty, about: "Open it", choose: { (lab.pack, search) = (pack.id, "") }, rename: { name in lab.tidy { $0.renamePack(pack.id, name) } }) {
                        Button("Give It to Somebody…") { export(pack) }.disabled(pack.sounds.isEmpty)
                        Button("Remove “\(pack.name)”", role: .destructive) { lab.tidy { $0.removePack(pack.id) } }
                    }
                }
                Chip(symbol: "plus", isOn: false, action: lab.addPack).help("New pack").accessibilityLabel("New pack")
            }
            .padding(.horizontal, 6)
            // Nobody has to look for one of a dozen sounds, but a pack from elsewhere can have hundreds.
            if sounds.kept.count > 24 {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Find a sound", text: $search).textFieldStyle(.plain)
                }
                .font(.system(size: 13))
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(.white.opacity(0.07), in: .capsule)
                .padding(.horizontal, 6)
            }
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(pads) { sound in Pad(studio: studio, lab: lab, sound: sound, isPlaying: playing.contains(sound.id)) }
                    if search.isEmpty { NewPad(ask: ask) }
                }
                .padding(4)
            }
            .scrollIndicators(.never)
            .overlay { if pads.isEmpty, !search.isEmpty { Text("No sound is called that").foregroundStyle(.secondary) } }
        }
        .padding(.top, 12)
        .padding([.horizontal, .bottom], 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("My sample packs")
    }

    /// The sounds that the open song plays.
    private var played: Set<OwnSound.ID> {
        var played = Set<OwnSound.ID>()
        for section in studio.form.sections { for track in section.loop.tracks.values { if let sound = track.sound { played.insert(sound.id) } } }
        return played
    }

    private func openPack() {
        let panel = NSOpenPanel()
        (panel.canChooseDirectories, panel.allowsMultipleSelection) = (true, true)
        panel.message = "A folder with sounds, a zip file, a SoundFont, or a pack from another Mac."
        if panel.runModal() == .OK { studio.addPacks(panel.urls) }
    }

    private func export(_ pack: Pack) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(pack.name).\(Soundbook.kind)"
        panel.message = "The pack has all of its sound files with it."
        guard panel.runModal() == .OK, let file = panel.url else { return }
        Task {
            do {
                try await studio.bench.export(pack, to: file)
                studio.tell("“\(pack.name)” is written")
            } catch { studio.tell(error.localizedDescription) }
        }
    }
}

private struct Pad: View {
    let studio: Studio
    let lab: Lab
    let sound: OwnSound
    /// The song that is open plays it.
    let isPlaying: Bool

    @State private var isHovered = false

    var body: some View {
        let isChosen = lab.sound?.id == sound.id, packs = studio.bench.sounds.packs, here = studio.bench.sounds.pack(of: sound.id)
        Button { lab.choose(sound.id) } label: {
            VStack(spacing: 2) {
                Glyph(lab: lab, sound: sound).frame(height: 40).padding(.horizontal, 2)
                Text(sound.name).font(.system(size: 12, weight: .medium)).lineLimit(2).multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 30)
            }
            .padding(5)
            .background(.white.opacity(isHovered ? 0.13 : 0.07), in: .rect(cornerRadius: 15))
            .overlay(alignment: .topTrailing) { if isPlaying { Circle().fill(.white).frame(width: 7, height: 7).padding(7).help("The song plays it") } }
            .overlay { if isChosen { RoundedRectangle(cornerRadius: 15).strokeBorder(.white, lineWidth: 2) } }
            .contentShape(.rect(cornerRadius: 15))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(sound.about)
        .contextMenu {
            if packs.count > 1 { Menu("Move to") { ForEach(packs.filter { $0.id != here?.id }) { pack in Button(pack.name) { lab.tidy { $0.keep(sound.id, in: pack.id) } } } } }
            Button("Remove “\(sound.name)”", role: .destructive) { lab.tidy { $0.remove(sound.id) } }
        }
        .accessibilityLabel(sound.name + (isPlaying ? ", the song plays it" : ""))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

private struct NewPad: View {
    let ask: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: ask) {
            VStack(spacing: 6) {
                Image(systemName: "plus").font(.system(size: 16, weight: .medium))
                Text("New sound").font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(isHovered ? .primary : .secondary)
            .frame(maxWidth: .infinity, minHeight: 82)
            .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(.white.opacity(isHovered ? 0.5 : 0.28), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4])) }
            .contentShape(.rect(cornerRadius: 15))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("Say or type what it should sound like")
    }
}
