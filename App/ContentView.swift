import HeliumSong
import HeliumSound
import HeliumStage
import HeliumTalk
import SwiftUI

struct ContentView: View {
    @Bindable var studio: Studio
    @Bindable var conversation: Conversation
    let editor: NoteEditor
    let songs: SongEditor
    let lab: Lab
    let plugIns: PlugInWindows

    @AppStorage("hasMetAgent", store: Studio.settings) private var hasMetAgent = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The controls step aside when the pointer rests and nothing has changed for a while.
    @State private var isResting = false
    @State private var activity = 0
    @State private var isShowingPanel = false
    @State private var size = CGSize(width: 1280, height: 800)
    /// There is little room in the toolbar.
    @State private var isSmall = false
    @State private var title = ""
    /// Somebody has just sung, and may want to be somebody else.
    @State private var newVoice: Lane?
    /// Somebody holds a file over the window, or over the controls.
    @State private var isOffered = false
    @State private var isOfferedToAgent = false

    private var projector: Projector { studio.projector }
    private var isTimeline: Bool { studio.view == .studio }
    private var isSong: Bool { studio.view == .song }
    private var isSounds: Bool { studio.view == .sounds }
    /// Tracks can be seen, and what plays on them.
    private var hasLanes: Bool { isTimeline || isSong }
    /// There is something next to the picture: the history of the song, or somebody's sample packs.
    private var hasPanel: Bool { hasLanes || isSounds }
    private var isRoom: Bool { studio.view == .projector }
    /// Wide windows show the list of steps, or the settings of the projector, next to the picture. Others have a button for them.
    private var hasRoomForPanel: Bool { StageLayout.hasRoomForSteps(in: size) }
    /// Where the light of the projector falls in the room, and where the picture hangs in it.
    private var light: CGRect { Room.light(of: projector.size, in: size) }
    private var wall: Corners { projector.corners.within(CGRect(x: light.minX / size.width, y: light.minY / size.height, width: light.width / size.width, height: light.height / size.height)) }

    var body: some View {
        picture
            .overlay(alignment: .bottom) { controls }
            .overlay(alignment: .bottom) {
                if hasLanes, conversation.isListening, !conversation.words.isEmpty { Bubble(words: conversation.words) }
            }
            .animation(.smooth(duration: 0.3), value: conversation.isListening)
            .overlay {
                if isOffered { RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.7), lineWidth: 2).padding(8).ignoresSafeArea().allowsHitTesting(false).transition(.opacity) }
            }
            .animation(.smooth(duration: 0.2), value: isOffered)
            .dropDestination(for: URL.self) { files, _ in take(files, forAgent: !hasLanes) } isTargeted: { isOffered = $0 }
            .background(.black)
            .toolbar { toolbar }
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            .windowToolbarFullScreenVisibility(.onHover)
            .onOpenURL { studio.openSong($0) }
            .alert("Rename Song", isPresented: $studio.isRenaming) {
                TextField("Name", text: $title)
                Button("Rename") { studio.rename(to: title) }
                Button("Cancel", role: .cancel) {}
            }
            .onChange(of: studio.isRenaming) { title = studio.session.title }
            .sheet(isPresented: $conversation.isChoosing, onDismiss: conversation.doneChoosing) { ConnectView(conversation: conversation) }
            .onContinuousHover { _ in activity += 1 }
            .onChange(of: happening) { activity += 1 }
            .onChange(of: studio.form) {
                songs.catchUp()
                lab.follow()
            }
            .onChange(of: studio.view) { songs.sight.look() }
            .onChange(of: [studio.turn, editor.lane?.rawValue ?? -1]) { songs.sight.follow() }
            .onChange(of: conversation.singalong.kind) { before, now in offerVoices(after: before, now) }
            .task(id: newVoice.map { studio.song.tracks[$0]?.vocal }) {
                try? await Task.sleep(for: .seconds(15))
                if !Task.isCancelled { newVoice = nil }
            }
            .task(id: activity) {
                isResting = false
                try? await Task.sleep(for: .seconds(3.5))
                guard !Task.isCancelled, studio.view == .stage || isRoom, !isShowingPanel, newVoice == nil, lab.versions.isEmpty, studio.isPlaying, studio.errand == nil, conversation.isQuiet, !conversation.isChoosing, !conversation.isTyping else { return }
                isResting = true
                NSCursor.setHiddenUntilMouseMoves(true)
            }
    }

    /// A song is opened. A sound file becomes a track where the tracks are. Anywhere else it waits for somebody to say what to make of it.
    private func take(_ files: [URL], forAgent: Bool) -> Bool {
        if let song = files.first(where: { $0.pathExtension == "helium" }) {
            studio.openSong(song)
        } else if files.contains(where: PackFolder.isOne) {
            studio.addPacks(files.filter(PackFolder.isOne))
        } else if forAgent, files.count == 1 {
            conversation.attach(files[0])
        } else {
            studio.addAudio(files)
        }
        return !files.isEmpty
    }

    /// What becomes of the file that somebody holds.
    private var offer: String? { isOfferedToAgent || isOffered && !hasLanes ? "Drop it, and say what to make of it" : isOffered ? "Drop it to add a track" : nil }

    /// Whoever sang can turn into somebody else right away. In the timeline, that is a part of the open track.
    private func offerVoices(after kind: Singalong.Kind?, _ now: Singalong.Kind?) {
        newVoice = nil
        guard kind == .sing, now == nil, let lane = studio.lastVoice, studio.session.steps.last?.changes.contains(where: { $0.lane == lane }) == true else { return }
        if isTimeline { editor.open(lane) } else { newVoice = lane }
    }

    /// What brings the controls back when it changes.
    private var happening: Happening {
        Happening(
            caption: studio.isNews ? studio.caption : "", isPlaying: studio.isPlaying, view: studio.view, isQuiet: conversation.isQuiet && studio.errand == nil,
            isProjecting: projector.isOn, screen: projector.screen, fit: projector.fit, held: projector.held, versions: lab.versions.map(\.id)
        )
    }

    private struct Happening: Equatable {
        var caption: String, isPlaying: Bool, view: Studio.View, isQuiet: Bool
        var isProjecting: Bool, screen: Projector.Screen?, fit: Projector.Fit, held: Corners.Name?, versions: [OwnSound.ID]
    }

    /// The stage, and what lies right on top of it. It takes up the whole window, with what is behind the toolbar.
    private var picture: some View {
        Stage(studio: studio, input: input)
            .overlay { room }
            .overlay { Words(conversation: conversation, isShown: conversation.isListening && !hasLanes, look: studio.look, wall: isRoom ? wall : nil) }
            .overlay { timeline }
            .overlay { song }
            .overlay { sounds }
            .overlay(alignment: .topTrailing) { history }
            .overlay(alignment: .topTrailing) { packs }
            .onGeometryChange(for: CGSize.self) { $0.size } action: {
                size = $0
                // The toolbar doesn't measure its parts again if they change while it is being laid out itself.
                Task { isSmall = size.width < 760 }
            }
            .ignoresSafeArea()
            .onChange(of: studio.view) { projector.held = nil }
    }

    /// How much room there is on both sides of the pill.
    private var margin: CGFloat { hasPanel && hasRoomForPanel ? 318 : 16 }

    private var controls: some View {
        GlassEffectContainer {
            VStack(spacing: 8) {
                if let newVoice, !isTimeline { VoicePicker(studio: studio, lane: newVoice, width: size.width - 32) { conversation.sing(on: $0) }.transition(.blurReplace) }
                if !isSounds, !lab.versions.isEmpty { SoundTray(studio: studio, lab: lab, width: size.width - margin * 2).transition(.blurReplace) }
                if let attachment = conversation.attachment { AttachmentChip(attachment: attachment, remove: conversation.detach).transition(.blurReplace) }
                HStack(spacing: 10) {
                    Pill(studio: studio, conversation: conversation, offer: offer)
                    if !hasMetAgent { ConnectButton { conversation.isChoosing = true } }
                }
            }
        }
        .dropDestination(for: URL.self) { files, _ in take(files, forAgent: true) } isTargeted: { isOfferedToAgent = $0 }
        .animation(.smooth(duration: 0.4), value: newVoice)
        .animation(.smooth(duration: 0.4), value: conversation.attachment?.id)
        .animation(.smooth(duration: 0.4), value: lab.versions.map(\.id))
        .padding(.horizontal, margin)
        .padding(.bottom, hasLanes && (conversation.attachment != nil || !lab.versions.isEmpty) ? 10 : 28)      // or what stands on the pill would cover the lowest track
        .opacity(isResting ? 0 : 1)
        .animation(.smooth(duration: isResting ? 0.9 : 0.25), value: isResting)
    }

    /// How long the lanes need until they lie in their place, in seconds. The ring has to unroll first. The other looks become the
    /// timeline sooner, and what gives way to a sound isn't seen to move at all.
    private var unrolling: Double { studio.look == .ring ? 1.15 : studio.cameFrom == .sounds ? 0.35 : 0.85 }
    /// The same for the whole song. The ring has to unroll first, and then opens up into it. Another look becomes the whole song at once.
    private var opening: Double { studio.cameFrom == .studio ? 0.75 : studio.look == .ring ? 1.7 : unrolling }

    /// It appears once the lanes are there, and makes way before they leave again.
    private var timeline: some View {
        TimelineOverlay(studio: studio, editor: editor, sight: songs.sight, plugIns: plugIns, open: open?.lane) { conversation.sing(on: $0) }
            .opacity(isTimeline ? 1 : 0)
            .allowsHitTesting(isTimeline)
            .accessibilityHidden(!isTimeline)
            .animation(isTimeline ? .smooth(duration: 0.5).delay(reduceMotion ? 0 : studio.cameFrom == .song ? 0.6 : unrolling) : .smooth(duration: 0.2), value: isTimeline)
    }

    /// What there is to do with the whole song.
    private var song: some View {
        SongView(studio: studio, songs: songs, editor: editor, plugIns: plugIns, isBusy: conversation.isListening || conversation.isWorking || conversation.singalong.isOn)
            .opacity(isSong ? 1 : 0)
            .allowsHitTesting(isSong)
            .accessibilityHidden(!isSong)
            .animation(isSong ? .smooth(duration: 0.4).delay(reduceMotion ? 0 : opening) : .smooth(duration: 0.2), value: isSong)
    }

    /// The ring makes way for the sound that somebody works on.
    private var sounds: some View {
        SoundsView(studio: studio, lab: lab, panel: hasRoomForPanel ? 326 : 0) { conversation.say(Sentence($0)) }
            .opacity(isSounds ? 1 : 0)
            .allowsHitTesting(isSounds)
            .accessibilityHidden(!isSounds)
            .animation(isSounds ? .smooth(duration: 0.4).delay(reduceMotion ? 0 : 0.15) : .smooth(duration: 0.2), value: isSounds)
    }

    @ViewBuilder
    private var packs: some View {
        if hasRoomForPanel {
            PackPanel(studio: studio, lab: lab) { conversation.type(true) }
                .frame(width: 286)
                .glassEffect(.regular, in: .rect(cornerRadius: 22))
                .padding(EdgeInsets(top: 68, leading: 0, bottom: 28, trailing: 16))
                .offset(x: isSounds ? 0 : 24)
                .opacity(isSounds ? 1 : 0)
                .allowsHitTesting(isSounds)
                .accessibilityHidden(!isSounds)
                .animation(isSounds ? .smooth(duration: 0.5).delay(reduceMotion ? 0 : 0.2) : .smooth(duration: 0.2), value: isSounds)
        }
    }

    @ViewBuilder
    private var history: some View {
        if hasRoomForPanel {
            HistoryList(studio: studio)
                .frame(width: 286)
                .glassEffect(.regular, in: .rect(cornerRadius: 22))
                .padding(EdgeInsets(top: 68, leading: 0, bottom: 28, trailing: 16))
                .offset(x: hasLanes ? 0 : 24)
                .opacity(hasLanes ? 1 : 0)
                .allowsHitTesting(hasLanes)
                .accessibilityHidden(!hasLanes)
                .animation(hasLanes ? .smooth(duration: 0.5).delay(reduceMotion ? 0 : unrolling) : .smooth(duration: 0.2), value: hasLanes)
        }
    }

    /// The furniture comes in once the picture is on its way to the wall. What there is to set steps aside like the other controls.
    private var room: some View {
        ZStack(alignment: .topTrailing) {
            Room()
                .opacity(isRoom ? 1 : 0)
                .animation(isRoom ? .smooth(duration: 0.9).delay(reduceMotion ? 0 : 0.2) : .smooth(duration: 0.35), value: isRoom)
            ZStack(alignment: .topTrailing) {
                CornerHandles(projector: projector, light: light, view: size)
                if hasRoomForPanel {
                    ProjectorPanel(projector: projector)
                        .glassEffect(.regular, in: .rect(cornerRadius: 22))
                        .padding(EdgeInsets(top: 68, leading: 0, bottom: 0, trailing: 16))
                }
            }
            .opacity(isRoom && !isResting ? 1 : 0)
            .animation(isResting ? .smooth(duration: 0.9) : isRoom && !reduceMotion ? .smooth(duration: 0.4).delay(0.7) : .smooth(duration: 0.2), value: isRoom && !isResting)
            .allowsHitTesting(isRoom)
            .accessibilityHidden(!isRoom)
        }
    }

    /// The lane somebody hums or sings on grows in the timeline too.
    private var open: StageInput.OpenTrack? {
        // In the whole song every track is as high as the others.
        guard !isSong else { return nil }
        if conversation.singalong.isOn, let singer = studio.stage.singer { return .init(lane: singer.lane) }
        return editor.shown.map { .init(lane: $0, rows: editor.rows) }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Menu {
                SongMenu(studio: studio)
            } label: {
                Text(studio.session.title).font(.system(size: 13, weight: .semibold)).lineLimit(1).frame(maxWidth: isSmall ? 96 : 230)
            }
            .buttonStyle(.plain)
            .fixedSize()
            .padding(.leading, 6)
            .modifier(Rests(isResting: isResting))
        }
        .sharedBackgroundVisibility(.hidden)
        ToolbarItem(placement: .principal) {
            ViewSwitch(view: $studio.view, isProjecting: projector.isOn, isSmall: isSmall).modifier(Rests(isResting: isResting))
        }
        .sharedBackgroundVisibility(.hidden)
        ToolbarItem(placement: .primaryAction) {
            let isNeeded = !hasRoomForPanel && (isRoom || hasPanel)
            // It is always as wide as all three, or the switch in the middle would move.
            HStack(spacing: 6) {
                Group {
                    if isSounds {
                        undo("arrow.uturn.backward", nil, "Undo", shortcut: "⌘Z", isOn: lab.canUndo, action: lab.undo)
                        undo("arrow.uturn.forward", nil, "Redo", shortcut: "⇧⌘Z", isOn: lab.canRedo, action: lab.redo)
                    } else {
                        undo("arrow.uturn.backward", studio.undoable, "Undo", shortcut: "⌘Z", isOn: studio.undoable != nil || studio.back != nil) { studio.undo() }
                        undo("arrow.uturn.forward", studio.redoable, "Redo", shortcut: "⇧⌘Z", isOn: studio.redoable != nil) { studio.redo() }
                    }
                }
                .opacity(hasPanel ? 1 : 0)
                .allowsHitTesting(hasPanel)
                .accessibilityHidden(!hasPanel)
                .animation(.smooth(duration: 0.3), value: hasPanel)
                if isNeeded { panelButton.modifier(Rests(isResting: isResting)) }
            }
            .frame(width: 3 * 34 + 2 * 6, alignment: .trailing)
            .padding(.trailing, 11)
        }
        .sharedBackgroundVisibility(.hidden)
    }

    /// Brings what a small window has no room for next to the picture.
    private var panelButton: some View {
        let name: LocalizedStringKey = isRoom ? "Projector" : isSounds ? "Sample packs" : "History"
        return Button { isShowingPanel.toggle() } label: {
            Image(systemName: isRoom ? "slider.horizontal.3" : isSounds ? "square.grid.2x2" : "clock.arrow.circlepath").font(.system(size: 14, weight: .medium)).frame(width: 34, height: 34).contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .popover(isPresented: $isShowingPanel, arrowEdge: .bottom) {
            if isRoom { ProjectorPanel(projector: projector) } else if isSounds { PackPanel(studio: studio, lab: lab) { conversation.type(true) }.frame(width: 300, height: 440) } else { HistoryList(studio: studio).frame(width: 300, height: 440) }
        }
        .help(name)
        .accessibilityLabel(name)
    }

    private func undo(_ symbol: String, _ what: String?, _ name: String, shortcut: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).frame(width: 34, height: 34).contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .disabled(!isOn)
        .opacity(isOn ? 1 : 0.4)
        .help(what.map { "\(name) \($0.quoted), \(shortcut)" } ?? "\(name), \(shortcut)")
        .accessibilityLabel(name)
    }

    private var input: StageInput {
        var input = projector.input(studio, conversation)
        input.view = studio.stage.view
        (input.open, input.lanes) = (open, studio.lanes)
        input.isCalm = reduceMotion
        input.sheet = isSong ? songs.picture : isTimeline && songs.sight.isPaged ? songs.section : nil
        input.sound = isSounds ? lab.picture : nil
        // Only what hangs on a wall has to suit it.
        if isRoom { (input.wall, input.hasRoom) = (wall, true) } else { (input.brightness, input.motion) = (1, 1) }
        return input
    }
}

private struct Rests: ViewModifier {
    let isResting: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isResting ? 0 : 1)
            .animation(.smooth(duration: isResting ? 0.9 : 0.25), value: isResting)
    }
}

// MARK: - Stage, studio or projector

extension Studio.View {
    var title: LocalizedStringKey {
        switch self { case .stage: "Stage"; case .studio: "Studio"; case .projector: "Projector"; case .song: "Song"; case .sounds: "Sounds" }
    }
}

private struct ViewSwitch: View {
    @Binding var view: Studio.View
    /// The picture is on the wall right now, whatever this window shows.
    let isProjecting: Bool
    let isSmall: Bool

    @Namespace private var space

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Studio.View.allCases, id: \.self) { part($0) }
        }
        .padding(3)
        .glassEffect(.regular, in: .capsule)
        .animation(.smooth(duration: 0.35), value: view)
        .animation(.smooth(duration: 0.35), value: isProjecting)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("View")
    }

    private func part(_ part: Studio.View) -> some View {
        let isLit = part == .projector && isProjecting
        return Button { view = part } label: {
            HStack(spacing: 6) {
                if isLit { Circle().fill(.white).frame(width: 6, height: 6).transition(.scale.combined(with: .opacity)) }
                Text(part.title).font(.system(size: 13, weight: .medium)).foregroundStyle(view == part || isLit ? .primary : .secondary)
            }
            .padding(.horizontal, isSmall ? 10 : 16)
            .frame(height: 28)
            .background { if view == part { Capsule().fill(.white.opacity(0.17)).matchedGeometryEffect(id: "part", in: space) } }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityValue(isLit ? "On the wall" : "")
        .accessibilityAddTraits(view == part ? .isSelected : [])
    }
}

/// What somebody says while the ring isn't there to hold it.
private struct Bubble: View {
    let words: String

    var body: some View {
        Text(words)
            .font(.system(size: 19, weight: .semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: 560)
            .fixedSize(horizontal: false, vertical: true)
            .glassEffect(.regular, in: .rect(cornerRadius: 22))
            .padding(.bottom, 92)
            .contentTransition(.opacity)
            .animation(.smooth(duration: 0.3), value: words)
            .transition(.opacity)
    }
}

// MARK: - The pill

/// The only control there is: play or pause, talk or type, and what just happened.
private struct Pill: View {
    let studio: Studio
    @Bindable var conversation: Conversation
    /// What happens to a file that somebody holds over the window.
    let offer: String?

    var body: some View {
        HStack(spacing: 2) {
            Button(action: studio.togglePlaying) {
                Image(systemName: studio.isPlaying ? "pause.fill" : "play.fill")
                    .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityLabel(studio.isPlaying ? "Pause" : "Play")

            Button(action: talk) {
                Image(systemName: "microphone.fill")
                    .foregroundStyle(conversation.isListening ? .black : .primary)
                    .background { VoiceLight(level: conversation.ear.level, isOn: conversation.isListening) }
            }
            .help("Talk, or hold Space")
            .accessibilityLabel(conversation.isListening ? "Stop listening" : "Talk")

            Button { conversation.type(!conversation.isTyping) } label: { Image(systemName: "keyboard") }
                .disabled(conversation.singalong.isOn)
                .help("Type instead")
                .accessibilityLabel(conversation.isTyping ? "Stop typing" : "Type instead")

            singalong(.hum, "waveform", "Hum a melody", stop: "Stop humming")
            singalong(.sing, "music.microphone", "Record vocals", stop: "Stop recording")

            if conversation.isTyping {
                TypeField(conversation: conversation)
            } else {
                Text(line)
                    .contentTransition(.opacity)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .padding(.leading, 6)
                    .padding(.trailing, isBusy ? 4 : 16)
            }

            if studio.back != nil, !conversation.isTyping, !isBusy {
                Button { studio.lookBack(at: nil) } label: { Text("Back to the latest").font(.system(size: 13, weight: .medium)).padding(.horizontal, 12).frame(height: 32).background(.white.opacity(0.14), in: .capsule).contentShape(.capsule) }
                    .buttonStyle(.plain)
                    .padding(.trailing, 6)
            }

            if isBusy {
                Button { conversation.isWorking ? conversation.stopWorking() : studio.stopErrands() } label: { Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)) }
                    .help("Never mind")
                    .accessibilityLabel("Never mind")
            }
        }
        .font(.system(size: 15, weight: .medium))
        .buttonStyle(PillButton())
        .padding(.horizontal, 5)
        .frame(height: 50)
        .clipShape(.capsule)                                                  // words that are on their way out would reach over the edge
        .glassEffect(.regular, in: .capsule)
        .animation(.smooth(duration: 0.35), value: line)
        .animation(.smooth(duration: 0.35), value: conversation.isTyping)
        .accessibilityElement(children: .contain)
    }

    private var isBusy: Bool { conversation.isWorking || studio.errand != nil }
    private var line: String {
        if let offer { return offer }
        let next = conversation.attachment != nil ? "Hold Space and say what to make of it" : studio.view == .sounds && studio.isUsual ? "Hold Space and say what it should sound like" : studio.caption
        return conversation.isListening ? "Listening" : conversation.singalong.caption ?? studio.bench.heard?.name ?? conversation.notice ?? studio.errand ?? next
    }

    private func talk() {
        conversation.isListening ? conversation.stopTalking() : conversation.talk(untilQuiet: true)
    }

    private func singalong(_ kind: Singalong.Kind, _ symbol: String, _ name: LocalizedStringKey, stop: LocalizedStringKey) -> some View {
        let isOn = conversation.singalong.kind == kind
        return Button { conversation.toggle(kind) } label: {
            Image(systemName: symbol)
                .foregroundStyle(isOn ? .black : .primary)
                .background { VoiceLight(level: conversation.ear.level, isOn: isOn) }
        }
        .disabled(conversation.singalong.isOn && !isOn)
        .help(name)
        .accessibilityLabel(isOn ? stop : name)
    }
}

private struct PillButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(label: configuration.label, isPressed: configuration.isPressed) }

    private struct Face<Label: View>: View {
        let label: Label
        let isPressed: Bool

        @State private var isHovered = false

        var body: some View {
            label
                .frame(width: 40, height: 40)
                .background(.white.opacity(isPressed ? 0.2 : isHovered ? 0.12 : 0), in: .circle)
                .contentShape(.circle)
                .onHover { isHovered = $0 }
        }
    }
}

/// A recording that goes along with the next thing somebody says.
private struct AttachmentChip: View {
    let attachment: Conversation.Attachment
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "waveform").symbolEffect(.variableColor.iterative, isActive: attachment.seconds == nil)
            Text(attachment.name).lineLimit(1).truncationMode(.middle).frame(maxWidth: 220).fixedSize()
            if let seconds = attachment.seconds {
                Text(Duration.seconds(seconds), format: .time(pattern: .minuteSecond)).monospacedDigit().opacity(0.8)
            }
            Button(action: remove) { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).frame(width: 32, height: 32).contentShape(.circle) }
                .buttonStyle(.plain)
                .opacity(0.8)
                .help("Leave it out")
                .accessibilityLabel("Leave out \(attachment.name)")
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.leading, 14)
        .padding(.trailing, 2)
        .frame(height: 36)
        .glassEffect(.regular, in: .capsule)
        .animation(.smooth(duration: 0.3), value: attachment.seconds)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Recording: \(attachment.name)")
    }
}

/// The white disc behind a button that listens. It grows with the voice.
private struct VoiceLight: View {
    let level: Level
    let isOn: Bool

    var body: some View {
        TimelineView(.animation(paused: !isOn)) { _ in
            Circle()
                .fill(.white)
                .frame(width: 34, height: 34)
                .scaleEffect(isOn ? 0.9 + level.value * 0.25 : 0.6)
                .opacity(isOn ? 1 : 0)
        }
        .animation(.smooth(duration: 0.2), value: isOn)
    }
}

/// For a loud room, or a quiet one.
private struct TypeField: View {
    let conversation: Conversation

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("Say it in writing", text: $text, prompt: Text(conversation.attachment == nil ? "Mute the drums" : "Slower, with guitars"))
            .textFieldStyle(.plain)
            .focused($isFocused)
            .frame(maxWidth: 280)
            .padding(.leading, 6)
            .padding(.trailing, 16)
            // After the click that opened it. Before that, the field doesn't get the cursor.
            .onAppear { DispatchQueue.main.async { isFocused = true } }
            .onSubmit {
                conversation.type(false)
                conversation.say(Sentence(text))
            }
            .onExitCommand { conversation.type(false) }
    }
}

/// Leads to the agents, until there is one.
private struct ConnectButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "sparkles")
                .font(.system(size: 15, weight: .medium))
                .frame(width: 50, height: 50)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .help("Choose an agent")
        .accessibilityLabel("Choose an agent")
    }
}
