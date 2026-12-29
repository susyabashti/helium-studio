import HeliumSong
import SwiftUI

/// How the song came to be, and every way it goes. A click goes back to how it was then. Nothing is lost by that: whoever changes
/// something there gets another version, and this one stays as it is.
struct HistoryList: View {
    let studio: Studio

    /// The entry that shows what can be done with it.
    @State private var chosen: Step.ID?
    @State private var position = ScrollPosition(edge: .bottom)

    var body: some View {
        let session = studio.session, steps = session.steps, heard = studio.back ?? steps.count
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("History").font(.system(size: 17, weight: .semibold))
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

            if steps.isEmpty, session.versions.count == 1 {
                Text("What you ask for is kept here. You can go back to any of it.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.horizontal, 12)
            } else {
                Versions(studio: studio)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        let entries = session.byRequest, forks = forks(in: session)
                        ForEach(entries, id: \.first?.id) { entry in
                            Entry(studio: studio, steps: entry, count: (steps.firstIndex { $0.id == entry[0].id } ?? 0), heard: heard, ends: [entry[0].id == steps.first?.id, entry.last?.id == steps.last?.id], chosen: $chosen)
                            ForEach(forks[entry.last?.id ?? 0] ?? []) { version in Fork(name: version.name) { studio.openVersion(version.id) } }
                        }
                    }
                    .padding(.bottom, 6)
                }
                .scrollPosition($position)
                .defaultScrollAnchor(.bottom)
                .defaultScrollAnchor(.top, for: .alignment)
                .scrollIndicators(.never)
                .onChange(of: steps.last?.id) { withAnimation(.smooth) { position.scrollTo(edge: .bottom) } }
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 8)
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 12)
                    }
                }
            }
        }
        .padding(.top, 12)
        .padding([.horizontal, .bottom], 8)
        .animation(.smooth(duration: 0.3), value: chosen)
        .animation(.smooth(duration: 0.3), value: studio.back)
        .animation(.smooth(duration: 0.3), value: session.versions)
        .onChange(of: session.version) { chosen = nil }
        .onChange(of: studio.back) { if studio.back == nil { chosen = nil } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("History")
    }

    /// The other versions, by the last step that they have in common with this one.
    private func forks(in session: Session) -> [Step.ID: [Version]] {
        guard session.versions.count > 1 else { return [:] }
        return Dictionary(grouping: session.versions.filter { $0.id != session.version }) { version in
            let count = session.shared(with: version.id)
            guard count > 0 else { return 0 }
            // Several steps that belong together are a single entry.
            let last = session.steps[count - 1]
            return session.byRequest.first { $0.contains { $0.id == last.id } }?.last?.id ?? last.id
        }
    }
}

// MARK: - Versions

/// Every way the song goes, next to each other. A click on another one plays that at the same place, and one on this one renames it.
private struct Versions: View {
    let studio: Studio

    var body: some View {
        let session = studio.session
        Flow(spacing: 6) {
            ForEach(session.versions) { version in
                let isOpen = version.id == session.version
                NameChip(name: version.name, isOn: isOpen, about: "Hear this one, at the same place in the song", choose: { studio.openVersion(version.id) }, rename: { studio.renameVersion(version.id, to: $0) }) {
                    if !isOpen { Button("Remove “\(version.name)”", role: .destructive) { studio.removeVersion(version.id) } }
                }
            }
            Chip(symbol: "plus", isOn: false, action: { studio.startVersion() })
                .help("New version from here. This one stays as it is")
                .accessibilityLabel("New version from here")
        }
        .padding(.horizontal, 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Versions")
    }
}

/// A choice that somebody has given a name. A click on the one that is chosen already gives it another one.
struct NameChip<Items: View>: View {
    let name: String
    let isOn: Bool
    /// What a click on it does as long as it isn't chosen.
    let about: LocalizedStringKey
    let choose: () -> Void
    let rename: (String) -> Void
    /// What else can be done with it.
    @ViewBuilder let items: () -> Items

    @State private var isRenaming = false
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        if isOn, isRenaming {
            TextField("Name", text: $text)
                .textFieldStyle(.plain)
                .focused($isFocused)
                .padding(.horizontal, 13)
                .frame(width: 140, height: 30)
                .background(.white.opacity(0.2), in: .capsule)
                .onAppear { DispatchQueue.main.async { isFocused = true } }
                .onSubmit { isFocused = false }
                .onExitCommand { (text, isFocused) = (name, false) }
                .onChange(of: isFocused) {
                    guard !isFocused else { return }
                    isRenaming = false
                    let new = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !new.isEmpty, new != name { rename(new) }
                }
        } else {
            Chip(text: name, isOn: isOn) { if isOn { begin() } else { choose() } }
                .help(isOn ? "Click to rename it" : about)
                .contextMenu {
                    if isOn { Button("Rename…", action: begin) }
                    items()
                }
                .accessibilityAddTraits(isOn ? .isSelected : [])
        }
    }

    private func begin() { (text, isRenaming) = (name, true) }
}

/// A small choice among others.
struct Chip: View {
    var text = ""
    var symbol: String?
    let isOn: Bool
    var widest: CGFloat = 170
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Group { if let symbol { Image(systemName: symbol).font(.system(size: 12, weight: .semibold)) } else { Text(text).lineLimit(1).truncationMode(.tail) } }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isOn ? .black : isHovered ? .primary : .secondary)
                .padding(.horizontal, symbol == nil ? 13 : 9)
                .frame(height: 30)
                .frame(maxWidth: widest)
                .fixedSize(horizontal: text.count < 20, vertical: true)
                .background(.white.opacity(isOn ? 1 : isHovered ? 0.17 : 0.09), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.smooth(duration: 0.2), value: isOn)
    }
}

/// One next to the other, and in another line where there is no more room.
struct Flow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let places = places(of: subviews, in: proposal.width ?? .infinity)
        return CGSize(width: places.map(\.maxX).max() ?? 0, height: places.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, place) in zip(subviews, places(of: subviews, in: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY), proposal: ProposedViewSize(place.size))
        }
    }

    private func places(of subviews: Subviews, in width: CGFloat) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, tallest: CGFloat = 0
        return subviews.map { view in
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0, x + size.width > width { (x, y, tallest) = (0, y + tallest + spacing, 0) }
            defer { (x, tallest) = (x + size.width + spacing, max(tallest, size.height)) }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }
}

// MARK: - Steps

/// What somebody said, and below it everything that came of it.
private struct Entry: View {
    let studio: Studio
    let steps: [Step]
    /// How many steps there are before it.
    let count: Int
    /// How many are heard.
    let heard: Int
    /// It is the first one, or the last one.
    let ends: [Bool]
    @Binding var chosen: Step.ID?

    var body: some View {
        let last = steps.last!, isNow = heard > count && heard <= count + steps.count, isOn = steps.contains(where: \.isOn)
        let isLater = heard <= count || steps.allSatisfy { studio.waiting.contains($0.id) }
        VStack(alignment: .leading, spacing: 0) {
            Row(title: steps[0].said, details: details(all: chosen == last.id), isNow: isNow, isOn: isOn) {
                let isHere = chosen == last.id && isNow
                studio.lookBack(at: last.id)
                chosen = isHere && studio.back == nil ? nil : last.id
            }
            if chosen == last.id {
                Flow(spacing: 6) {
                    if studio.back != nil { Action("Go on from here") { studio.startVersion() }.help("Starts another version. This one stays as it is") }
                    Action(isOn ? "Leave out only this" : "Put it back") {
                        chosen = nil
                        studio.setSteps(steps.map(\.id), isOn: !isOn)
                    }
                    .help(isOn ? "The song without this step, and with everything after it" : "Everything as it was with this step")
                }
                .padding(EdgeInsets(top: 6, leading: 34, bottom: 8, trailing: 8))
                .transition(.opacity)
            }
        }
        .opacity(isLater ? 0.38 : 1)
        .background(alignment: .topLeading) {
            // The way from one step to the next.
            Rectangle().fill(.white.opacity(0.2)).frame(width: 1.5)
                .padding(.top, ends[0] ? 18 : 0)
                .frame(height: ends[1] ? 18 : nil, alignment: .top)
                .offset(x: 16.75)
        }
    }

    /// What came of it, each thing once. If there is a lot of it, a click shows the rest.
    private func details(all: Bool) -> [(text: String, isOn: Bool)] {
        let isOn = steps.contains(where: \.isOn)
        var details: [(text: String, isOn: Bool)] = []
        for step in steps where !details.contains(where: { $0.text == step.did && $0.isOn == (step.isOn || !isOn) }) { details.append((step.did, step.isOn || !isOn)) }
        return all || details.count < 5 ? details : Array(details.prefix(3)) + [(text: "and \(details.count - 3) more", isOn: true)]
    }

    private struct Row: View {
        let title: String?
        let details: [(text: String, isOn: Bool)]
        let isNow: Bool
        let isOn: Bool
        let action: () -> Void

        @State private var isHovered = false

        var body: some View {
            Button(action: action) {
                VStack(alignment: .leading, spacing: 2) {
                    if let title { Text(title).font(.system(size: 14, weight: .medium)) }
                    ForEach(details.indices, id: \.self) { index in
                        Text(details[index].text).font(.system(size: 13)).foregroundStyle(title == nil && index == 0 ? .primary : .secondary).opacity(details[index].isOn ? 1 : 0.5)
                    }
                    if !isOn { Text("Left out").font(.system(size: 13, weight: .medium)) }
                }
                .opacity(isOn ? 1 : 0.6)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(EdgeInsets(top: 8, leading: 34, bottom: 9, trailing: 10))
                .background(.white.opacity(isNow ? 0.10 : isHovered ? 0.08 : 0), in: .rect(cornerRadius: 14))
                .overlay(alignment: .topLeading) { dot.offset(x: 13, y: 13) }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .help("Hear the song as it was then")
            .accessibilityAddTraits(isNow ? .isSelected : [])
            .accessibilityValue(isOn ? "" : "Left out")
        }

        private var dot: some View {
            Circle()
                .fill(isOn ? .white.opacity(isNow ? 1 : 0.5) : .clear)
                .strokeBorder(.white.opacity(isOn ? 0 : 0.5), lineWidth: 1.5)
                .frame(width: 9, height: 9)
                .background { Circle().fill(Color(white: 0.11)).padding(-3) }
                .shadow(color: .white.opacity(isNow ? 0.7 : 0), radius: 7)
        }
    }

    private struct Action: View {
        let name: String
        let action: () -> Void

        @State private var isHovered = false

        init(_ name: String, action: @escaping () -> Void) { (self.name, self.action) = (name, action) }

        var body: some View {
            Button(action: action) {
                Text(name)
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(.white.opacity(isHovered ? 0.22 : 0.13), in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
        }
    }
}

/// Another version parts from this one here.
private struct Fork: View {
    let name: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text("“\(name)” goes another way")
                .font(.system(size: 13))
                .foregroundStyle(isHovered ? .primary : .secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(EdgeInsets(top: 3, leading: 48, bottom: 7, trailing: 10))
                .background(alignment: .topLeading) {
                    Path { path in
                        path.move(to: CGPoint(x: 17.5, y: -4))
                        path.addLine(to: CGPoint(x: 17.5, y: 4))
                        path.addQuadCurve(to: CGPoint(x: 26.5, y: 13), control: CGPoint(x: 17.5, y: 13))
                        path.addLine(to: CGPoint(x: 40, y: 13))
                    }
                    .stroke(.white.opacity(0.3), lineWidth: 1.5)
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("Go to this version")
    }
}
