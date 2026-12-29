import Foundation
@testable import HeliumAgent
import HeliumSong
import Testing

/// A session without an app around it.
@MainActor
final class TestDesk: Desk {
    var session = Session(title: "Test")
    var moment = Moment(beat: 1, beatsPerSecond: 2, isPlaying: true)
    var silenced: Set<Lane> = []
    var landing: Double { Arrangement.nextBar(after: moment.beat) }

    /// How the song is played: which turn, round and round or not, and what was asked for last.
    var course = Course(SongForm())
    var form: SongForm { session.form }
    var turn: Int { min(course.turn, form.order.count - 1) }
    var isLooping: Bool { course.isLooping || form.isLoop }
    var number = 0, asked: [String] = []

    func add(did: String, _ changes: [Change]) -> Step {
        let step = session.add(did: did, changes)
        course.change(to: form, at: landing, goingTo: changes.last { $0.section != nil }?.section)
        return step
    }
    func setSteps(_ ids: [Step.ID], isOn: Bool) { session.setSteps(ids, isOn: isOn) }
    var stillHeard: SongForm?
    /// Listens for the agent, if a test wants to know what it is told.
    var ear: ((Song) async -> Impression)?
    func listen(to song: Song) async -> Impression? { await ear?(song) }
    func startNewSong(title: String, tempo: Double) { session = Session(title: title, tempo: tempo) }
    func play() { moment.isPlaying = true }
    func pause() { moment.isPlaying = false }
    func startOver() { asked.append("start over") }
    func playSong() { asked.append("play the song"); _ = (setLooping(false), go(to: 0)) }
    func replay() { asked.append("replay") }
    func go(to turn: Int) { _ = course.go(to: turn, at: landing) }
    func setLooping(_ isLooping: Bool) { course.setLooping(isLooping, at: moment.beat) }

    /// The sound files that somebody can find, by the ends of their names.
    var files: [String: Audio] = [:]
    var prepared: [Clip] = []
    var missing: Set<Audio.ID> = []
    var reference: Reference?
    /// The person opens another song while a file is on its way.
    var isInterrupted = false
    func learn(_ place: URL) async throws -> Audio {
        if isInterrupted { number += 1 }
        guard let file = files[place.lastPathComponent] else { throw Refusal("There is nothing at \(place.absoluteString).") }
        return file
    }
    func prepare(_ clip: Clip, of file: Audio, at tempo: Double) async { prepared.append(clip) }
    func add(did: String, _ changes: [Change], with file: Audio) -> Step {
        session.keep(file)
        return add(did: did, changes)
    }
    func export(as kind: SoundKind) async throws -> URL { URL(filePath: "/Music/\(session.title).\(kind.rawValue)") }
    /// Their own sounds, which all are what `portrait` says, and those that they heard on their own.
    var sounds = Sounds()
    var soundChanges: [SoundChange] = []
    var request: UUID?
    var portrait = Portrait(shape: [Float](repeating: 1, count: 160), brightness: [Float](repeating: 0.35, count: 160), seconds: 2, isHeld: true, attack: 0.09, width: 0.4, octaves: [-6, -3, -4, -8, -14, -20, -30, -40, -60])
    var goal: Portrait?
    var auditions: [[String]] = []
    func taste(_ sound: OwnSound) async -> Taste? { Taste(portraits: sound.hits.map { _ in portrait }, recording: Recording(samples: [1, 2, 3, 4], rate: 10)) }
    func snip(_ place: URL, from: Double?, to: Double?) async throws -> (file: Audio, part: Snippet) {
        let file = try await learn(place), note = file.key == nil ? nil : 50.12
        return (file, Snippet(file: file.fileName, from: from ?? 0.01, to: to ?? file.seconds, note: note))
    }
    var instruments: [PlugIn.Model] = []
    var recorded: [String] = []
    func presets(of instrument: PlugIn.Model) async throws -> [String] { ["Warm Pad", "Glass Bell"] }
    func record(_ instrument: PlugIn.Model, preset: String?, program: Int?, parameters: [String: Double], key: Int?) async throws -> (file: Audio, parts: [Snippet]) {
        recorded.append("\(instrument.name) \(preset ?? "-") \(program ?? -1) \(parameters.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined()) \(key ?? -1)")
        let file = Audio(id: String(repeating: "e", count: 64), name: "\(instrument.name) \(preset ?? "")", kind: "flac", seconds: 20)
        return (file, (key.map { [$0] } ?? [40, 60, 80]).enumerated().map { Snippet(file: file.fileName, from: Double($0) * 4, to: Double($0) * 4 + 3, note: key == nil ? Double($1) : nil, loop: key == nil ? .somewhere : nil) })
    }
    /// Every pack that somebody can find has these sounds in it.
    var samples: [OwnSound] = []
    func addPack(_ place: URL, named name: String?, credit: String?) async throws -> (pack: Pack, left: Int) {
        let pack = Pack(name: name ?? place.deletingPathExtension().lastPathComponent, samples)
        sounds.add(pack)
        return (pack, 2)
    }
    func portray(_ recording: Recording) async -> Portrait? { goal }
    func audition(_ sounds: [OwnSound]) { auditions.append(sounds.map(\.name)) }
    /// What the person sees. Nil is the ring.
    var shown: Set<Lane>?
    func showStage() { shown = nil }
    func showStudio(opening lane: Lane?) { shown = lane.map { [$0] } ?? [] }
    func showProjector() { isFitting = true }
    func showSong() { asked.append("show the song") }
    func showSounds() { asked.append("show the sounds") }
    var back: Int?, pointing: String?, isBusy = false
    func startVersion(named name: String?, after step: Step.ID?) -> Bool {
        if !isBusy { session.branch(named: name, after: step.flatMap { id in session.steps.firstIndex { $0.id == id } }.map { $0 + 1 } ?? session.steps.count) }
        return !isBusy
    }
    func openVersion(_ id: Version.ID) -> Bool {
        if !isBusy { session.open(id) }
        return !isBusy
    }
    func renameVersion(_ id: Version.ID, to name: String) { session.renameVersion(id, to: name) }
    var look = Look.ring
    func show(_ look: Look) { self.look = look }
    /// The second screen, what is set for it, and whether the ring is on it.
    var screen: String?
    var isFitting = false, isProjecting = false, wall = [1.0, 1.0]
    func project(_ isOn: Bool) -> String? {
        isProjecting = isOn && screen != nil
        return screen
    }
    func setWall(brightness: Double?, motion: Double?) { wall = [brightness ?? wall[0], motion ?? wall[1]] }
    /// One plug-in, with three knobs.
    var plugIns = [PlugIn.Model(kind: PlugIn.Kind(type: 1, code: 2, maker: 3), name: "Space", maker: "Acme")]
    var knobs = [PlugIn.Knob(name: "Mix", unit: "%", value: 20, range: 0...100), PlugIn.Knob(name: "Room", value: 0, range: 0...2, choices: ["Small", "Large", "Hall"])]
    func turn(_ wanted: (PlugIn.Knob) -> Double?, of plugIn: PlugIn) async throws -> (settings: Data?, knobs: [PlugIn.Knob]) {
        for index in knobs.indices { knobs[index].value = wanted(knobs[index]) ?? knobs[index].value }
        return (Data([1]), knobs)
    }

    @discardableResult
    func call(_ tool: String, _ arguments: String = "{}") -> ToolAnswer { Tools.run(ToolCall(tool: tool, arguments: arguments), on: self) }
}

@MainActor
struct ToolTests {
    let desk = TestDesk()

    private func succeed(_ tool: String, _ arguments: String, _ location: SourceLocation = #_sourceLocation) -> String {
        let answer = desk.call(tool, arguments)
        #expect(!answer.isError, "\(answer.text)", sourceLocation: location)
        return answer.text
    }

    private func refuse(_ tool: String, _ arguments: String, _ words: String, _ location: SourceLocation = #_sourceLocation) {
        let steps = desk.session.steps, answer = desk.call(tool, arguments)
        #expect(answer.isError && answer.text.contains(words), "\(answer.text)", sourceLocation: location)
        #expect(desk.session.steps == steps, "A refused call changes nothing", sourceLocation: location)
    }

    @Test func aRecordingIsThereToBeHeard() throws {
        refuse("reference_get", "{}", "drop a sound file")
        #expect(!succeed("session_get", "{}").contains("recording"))
        let file = Audio(id: "a", name: "My tune", kind: "wav", seconds: 300, tempo: 132, bar: 0.5, key: "E minor", loudness: Data(repeating: 200, count: 12_000))
        desk.reference = Reference(file, at: URL(filePath: "/Audio/a.wav"), recording: Recording(samples: (0..<3000).map { Int16($0) }, rate: 10))
        #expect(succeed("session_get", "{}").contains("They have just given you a recording to make music from: “My tune”, 300 seconds long."))

        /// The sound itself, as the helper finds it.
        func listen(_ arguments: String) throws -> (text: String, first: Int, count: Int) {
            let answer = desk.call("reference_get", arguments), place = try #require(answer.sound), sound = try Data(contentsOf: place)
            try FileManager.default.removeItem(at: place)
            #expect(!answer.isError && String(decoding: sound.prefix(4), as: UTF8.self) == "RIFF")
            return (answer.text, Int(sound[44]) + Int(sound[45]) << 8, (sound.count - 44) / 2)
        }
        let start = try listen("{}")
        #expect(start.text.hasPrefix("“My tune” is 300 seconds long, at 132 BPM") && start.text.contains("E minor") && start.text.contains("Seconds 0 to 240 come") && start.text.contains("audio_add with file set to recording"))
        #expect(start.first == 0 && start.count == 2400)
        #expect(succeed("session_get", "{}").contains("Earlier they gave you a recording: “My tune”"))
        let rest = try listen(#"{"from":240}"#), part = try listen(#"{"from":12.5,"to":14}"#), all = try listen(#"{"to":999}"#)
        #expect((rest.first, rest.count, part.first, part.count, all.count) == (2400, 600, 125, 15, 3000) && all.text.contains("The sound comes with this answer."))
        refuse("reference_get", #"{"from":300}"#, "only 300 seconds")
        // An agent that gets it along with the message has no use for the tool.
        desk.reference?.isNew = true
        desk.reference?.isAlong = true
        #expect(succeed("session_get", "{}").contains("Listen to it before you do anything else."))
        let given = try #require(Tools.handOver(desk))
        #expect(given.sound.samples.count == 2400 && given.words.hasPrefix("“My tune” is 300 seconds long") && given.words.contains("Its first 240 seconds come next.") && given.words.contains("Making music from it:"))
        #expect(succeed("session_get", "{}").contains("It came with their message."))
        // A conversation that begins later has never heard it.
        let again = try #require(Tools.handOver(desk))
        #expect(given.isNew && !again.isNew && again.sound == given.sound && again.words.contains("They gave it to you earlier") && !again.words.contains("Making music from it:"))
        desk.reference?.isAlong = false
        #expect(Tools.handOver(desk) == nil, "This one asks for it")
        refuse("reference_get", #"{"from":20,"to":10}"#, "less than")
        #expect(desk.session.steps.isEmpty)
    }

    /// Codex may go by the first 512 characters of the instructions, and Claude Code cuts off every text after 4,096.
    @Test func everyTextArrivesWhole() {
        #expect(Tools.instructions.count <= 4096 && Tools.instructions.contains(Tools.plainWords))
        #expect(Tools.instructions.prefix(512).contains("everyday words"))
        #expect(!Tools.instructionsForPartner.contains(Tools.plainWords))                       // its briefing has them
        for tool in Tools.all { #expect(tool.about.count <= 4096, "\(tool.name)") }
    }

    @Test func theViewIsNotPartOfTheSong() {
        _ = succeed("track_add", #"{"name":"Bass","instrument":"analog bass","notes":[{"pitches":["D2"],"beats":[0]}]}"#)
        #expect(succeed("stage_set", #"{"view":"studio","track":"bass"}"#) == "They see the studio now, with Bass open.")
        #expect(desk.shown == [.bass] && desk.session.steps.count == 1)
        #expect(succeed("stage_set", #"{"view":"studio"}"#) == "They see the studio now.")
        #expect(desk.shown == [])
        #expect(succeed("stage_set", #"{"view":"stage"}"#) == "They see the stage now." && desk.shown == nil)
        #expect(succeed("stage_set", #"{"track":"bass"}"#) == "They see the studio now, with Bass open.")
        refuse("stage_set", #"{"view":"kitchen"}"#, "stage, studio, projector, song or sounds")
        refuse("stage_set", #"{"view":"studio","track":"violin"}"#, "violin")
        refuse("stage_set", #"{"view":"stage","track":"bass"}"#, "opens in the studio")
        refuse("stage_set", "{}", "Say what to change")
    }

    @Test func theLookIsNotPartOfTheSongEither() {
        #expect(succeed("stage_set", #"{"look":"aurora"}"#) == "The look is Aurora now." && desk.look == .aurora)
        #expect(succeed("stage_set", #"{"look":"Next"}"#) == "The look is Bloom now.")
        #expect(succeed("stage_set", #"{"look":"previous","view":"stage"}"#) == "The look is Aurora now. They see the stage now.")
        refuse("stage_set", #"{"look":"disco ball"}"#, "ring, orb, aurora")
        refuse("stage_set", #"{"look":"orb","project":true}"#, "AirPlay")
        #expect(desk.look == .aurora && desk.session.steps.isEmpty)
        desk.screen = "Living Room"
        #expect(succeed("stage_set", #"{"look":"orb","project":true}"#) == "Orb is on Living Room now. The look is Orb now." && desk.look == .orb)
        for look in Look.allCases { #expect(Tools.all.first { $0.name == "stage_set" }?.about.contains("\n- \(look.rawValue): ") == true) }
    }

    @Test func theRingGoesOnTheWallOfWhoeverHasOne() {
        refuse("stage_set", #"{"project":true}"#, "AirPlay")
        #expect(succeed("stage_set", #"{"view":"projector"}"#).contains("fit the picture") && desk.isFitting)
        desk.screen = "Living Room"
        #expect(succeed("stage_set", #"{"project":true,"brightness":1.4}"#) == "The ring is on Living Room now. On the wall, brightness is 1.4 now.")
        #expect(desk.isProjecting && desk.wall == [1.4, 1])
        #expect(succeed("stage_set", #"{"motion":0,"brightness":1}"#) == "On the wall, brightness is 1 and motion is 0 now.")
        refuse("stage_set", #"{"brightness":9}"#, "0.4 to 1.8")
        #expect(succeed("stage_set", #"{"project":false}"#) == "The ring is off the wall." && !desk.isProjecting)
        #expect(desk.session.steps.isEmpty)
    }

    @Test func aSongIsBuiltFromNothing() throws {
        let drums = succeed("track_add", """
            {"name":"Drums","instrument":"disco kit","repeat_every":4,"caption":"Four on the floor",
             "notes":[{"pitches":["kick"],"beats":[0,1,2,3]},{"pitches":["clap"],"beats":[1,3],"velocity":0.7},{"pitches":["open hat"],"beats":[0.5,1.5,2.5,3.5]}]}
            """)
        #expect(drums == "Step 1: added Drums, disco kit, 40 notes, with reverb 0.05. It is heard from the next bar on, in 1.5 seconds.")
        #expect(desk.session.steps.first?.did == "Four on the floor")
        #expect(succeed("chords_set", #"{"chords":[{"name":"Dm7","beats":8},{"name":"Fmaj7","beats":4},{"name":"G","beats":4}]}"#).contains("Chords, poly synth, plays the chords as Dm7 (D3 A3 C4 F4), Fmaj7 (F3 A3 C4 E4), G (G3 B3 D4 G4)."))
        #expect(succeed("track_add", #"{"name":"Bass","instrument":"Analog-Bass","notes":[{"pitches":["D2"],"beats":[0,2],"length":0.5}],"repeat_every":4}"#).contains("8 notes"))
        #expect(succeed("effect_set", #"{"track":"bass","effect":"drive","amount":0.4}"#).contains("from 0 to 0.4"))
        #expect(succeed("mix_set", #"{"track":"Bass","level":-3,"pan":0.2}"#).contains("from 0 to -3 dB, and Bass is panned to 0.2"))
        #expect(succeed("tempo_set", #"{"bpm":118}"#).contains("122 to 118"))

        let song = desk.session.song
        #expect(song.tempo == 118)
        #expect(song.tracks[.bass]?.mix == Mix(level: -3, pan: 0.2))
        #expect(song.tracks[.drums]?.notes.filter { $0.drum == .kick }.count == 16)
        #expect(song.tracks[.chords]?.notes == Chord.notes(song.chords))
    }

    @Test func theSessionReadsBackWhatWasWritten() throws {
        desk.session = DiscoSession.session
        let summary = succeed("session_get", "{}")
        #expect(summary.contains("“Disco in D minor”, 122 BPM, playing"))
        #expect(summary.contains("Dm7 for 8 beats"))
        #expect(summary.contains("- Chords: organ; 12 notes; D3 to G4; reverb 0.22, phaser 1, rotary 1, pump 0.6"))
        #expect(summary.contains("4. Bass walks between the chords"))
        #expect(!summary.contains("notes: ["))

        // Every track survives being read and written again.
        for (lane, track) in desk.session.song.tracks {
            let list = try JSONDecoder().decode([JSON].self, from: Data("[\(NoteList.write(track.notes, for: track.instrument))]".utf8))
            let notes = try NoteList.read(list, for: track.instrument, repeatEvery: nil)
            let bare = { (notes: [Note]) in Set(notes.map { [$0.beat, $0.length, Double($0.pitch), $0.velocity, Double($0.drum?.rawValue ?? 0)] }) }
            #expect(bare(notes).count == track.notes.count && bare(notes).subtracting(bare(track.notes)).allSatisfy { note in
                track.notes.contains { abs($0.beat - note[0]) < 0.001 && (track.instrument.isKit || track.instrument.isPercussion || abs($0.length - note[1]) < 0.001) && $0.pitch == Int(note[2]) }
            }, "\(lane)")
        }
        #expect(succeed("session_get", #"{"track":"piano"}"#).contains(#"{"beats":[0,4],"pitches":["A4","C5","D5","F5"],"length":0.34,"velocity":1}"#))
    }

    @Test func refusalsSayWhatToDo() {
        desk.session = DiscoSession.session
        refuse("effect_set", #"{"track":"keys","effect":"echo","amount":0.4}"#, "There is no track called keys. The tracks are Drums, Bass, Chords, Piano, Tambourine, Arpeggiator and Lead.")
        refuse("effect_set", #"{"track":"piano","effect":"leslie","amount":0.4}"#, "Choose from: reverb, echo")
        refuse("effect_set", #"{"track":"piano","effect":"echo","amount":4}"#, "from 0 to 1")
        refuse("track_add", #"{"name":"Bass","instrument":"sub bass","notes":[]}"#, "already")
        refuse("notes_write", #"{"track":"Bass","notes":[{"pitches":["D2"],"beats":[16]}]}"#, "up to, but not including, 16")
        refuse("notes_write", #"{"track":"Bass","notes":[{"pitches":["D"],"beats":[0]}]}"#, "with its octave")
        refuse("notes_write", #"{"track":"Bass","notes":[{"pitches":["D2"],"beats":[5]}],"repeat_every":4}"#, "With repeat_every 4")
        refuse("notes_write", #"{"track":"Drums","notes":[{"pitches":["gong"],"beats":[0]}]}"#, "The kit has kick, snare")
        refuse("notes_write", #"{"track":"Bass","notes":[{"pitches":["D2"],"beats":[2]}],"from":8,"to":12}"#, "outside beats 8 to 12")
        refuse("chords_set", #"{"chords":[{"name":"Dm7","beats":16},{"name":"G","beats":16}]}"#, "last 32 beats")
        refuse("chords_set", #"{"chords":[{"name":"Hm7","beats":4}]}"#, "not a chord")
        refuse("track_update", #"{"track":"Drums","instrument":"organ"}"#, "mean nothing to organ")
        refuse("track_update", #"{"track":"Bass"}"#, "Say what to change")
        refuse("undo", #"{"step":40}"#, "The steps go from 1 to 8")
        refuse("drums_please", "{}", "The tools are: session_get")
        refuse("tempo_set", "fast", "one JSON object")
    }

    @Test func agentsMayBeSloppy() {
        desk.session = DiscoSession.session
        _ = succeed("notes_write", #"{"track":"the bass","notes":"[{\"pitch\":38,\"beat\":0,\"velocity\":100}]","caption":null}"#)
        #expect(desk.session.song.tracks[.bass]?.notes == [Note(beat: 0, length: 0.25, pitch: 38, velocity: 100 / 127)])
        _ = succeed("mix_set", #"{"track":"house piano","level":"-6","mute":"false"}"#)
        #expect(desk.session.song.tracks[.piano]?.mix.level == -6)
        #expect(desk.session.steps.last?.did == "Piano quieter")
        _ = succeed("notes_write", #"{"track":"tambourine","notes":[{"beats":[0,1]}]}"#)
        #expect(desk.session.song.tracks[.tambourine]?.notes.count == 2)
    }

    @Test func linesAreWrittenStepByStep() {
        _ = succeed("track_add", #"{"name":"Lead","instrument":"soft lead","level":-2,"pan":0.3,"effects":{"Echo":0.5},"notes":[{"line":["A4","-",".","C5"],"from":2},{"line":["E5","A5 C6"],"grid":0.5,"from":8,"velocity":0.5}]}"#)
        let track = desk.session.song.tracks[.lead]
        #expect(track?.notes == [
            Note(beat: 2, length: 0.5, pitch: 69, velocity: 0.8), Note(beat: 2.75, length: 0.25, pitch: 72, velocity: 0.8),
            Note(beat: 8, length: 0.5, pitch: 76, velocity: 0.5), Note(beat: 8.5, length: 0.5, pitch: 81, velocity: 0.5), Note(beat: 8.5, length: 0.5, pitch: 84, velocity: 0.5),
        ])
        #expect(track?.mix == Mix(level: -2, pan: 0.3) && track?.effects == [.echo: 0.5])
        #expect(succeed("session_get", #"{"track":"lead"}"#).contains(#"{"beats":[2],"pitches":["A4"],"length":0.5,"velocity":0.8}"#))

        // A single voice comes back as a line.
        let line = #"{"line":["A4","-",".",".","C5","-","-","D5"],"grid":0.25,"velocities":[0.9,0.9,0.9,0.9,0.4,0.4,0.4,1]}"#
        _ = succeed("notes_write", #"{"track":"lead","notes":[\#(line)]}"#)
        #expect(desk.session.song.tracks[.lead]?.notes.map(\.velocity) == [0.9, 0.4, 1])
        #expect(succeed("session_get", #"{"track":"lead"}"#).contains("notes: [\(line)]"))
        refuse("notes_write", #"{"track":"lead","notes":[{"line":["A4"],"beats":[0],"pitches":["C4"]}]}"#, "Make two entries")
        refuse("notes_write", #"{"track":"lead","notes":[{"line":["A4","H4"]}]}"#, "step 2 of line: H4 is not a pitch")
        refuse("notes_write", #"{"track":"lead","notes":[{"line":["A4","B4"],"from":15.75}]}"#, "a note on beat 16")
        refuse("track_add", #"{"name":"Pad","instrument":"warm pad","notes":[{"line":["A4"]}],"effects":{"leslie":1}}"#, "effects has no leslie")
    }

    @Test func entriesRepeatOnTheirOwn() {
        _ = succeed("track_add", #"{"name":"Drums","instrument":"disco kit","notes":[{"pitches":["kick"],"beats":[0],"repeat_every":1},{"pitches":["snare"],"beats":[15.5]},{"line":["open hat",null],"repeat_every":0.5}]}"#)
        let notes = desk.session.song.tracks[.drums]?.notes ?? []
        #expect(notes.filter { $0.drum == .kick }.map(\.beat) == (0..<16).map(Double.init))
        #expect(notes.filter { $0.drum == .openHat }.count == 32 && notes.filter { $0.drum == .snare }.count == 1)
        _ = succeed("notes_write", #"{"track":"drums","notes":[{"pitches":["hat"],"beats":[0,0.25,0.5,0.75],"velocities":[1,0.4,0.7,0.4],"repeat_every":1}]}"#)
        #expect(desk.session.song.tracks[.drums]?.notes.prefix(6).map(\.velocity) == [1, 0.4, 0.7, 0.4, 1, 0.4])
        refuse("notes_write", #"{"track":"drums","notes":[{"pitches":["hat"],"beats":[0],"velocity":-1}]}"#, "velocity should be a number from 0 to 1")
        refuse("notes_write", #"{"track":"drums","notes":[{"pitches":["ride"],"beats":[0]}]}"#, "there is no drum called ride")
    }

    @Test func undoTakesTheLastStepAndCanPutItBack() {
        desk.session = DiscoSession.session
        #expect(succeed("undo", "{}").contains("Step 8, “Added the lead line”, is off"))
        #expect(succeed("undo", "{}").contains("Step 7"))
        #expect(desk.session.song.tracks.count == 5)
        #expect(succeed("undo", #"{"on":true}"#).contains("Step 8, “Added the lead line”, is back"))
        #expect(succeed("undo", #"{"step":4}"#).contains("Bass walks"))
        #expect(succeed("undo", #"{"step":4}"#).contains("off already"))
    }

    @Test func undoTakesAllThatWasDoneForARequest() {
        desk.session = DiscoSession.session
        for (did, first) in [("Slower", nil), ("Softer", 9), ("Darker", 9)] { desk.session.add(said: "Make it dreamier", did: did, [.tempo(90)], with: first) }
        #expect(succeed("undo", #"{"step":10}"#).contains("Step 10, “Softer”, is off"))
        #expect(succeed("undo", "{}").contains("Steps 9 and 11, all that was done for “Make it dreamier”, are off"))
        #expect(desk.session.song == DiscoSession.session.song)
        #expect(succeed("undo", #"{"on":true}"#).contains("Steps 9, 10 and 11, all that was done for “Make it dreamier”, are back"))
        desk.stillHeard = desk.form
        #expect(succeed("tempo_set", #"{"bpm":100}"#).contains("heard together with the rest"))
    }

    /// Or an agent would have more and more to read for each sentence.
    @Test func aLongStoryIsToldFromTheEnd() {
        desk.session = DiscoSession.session
        #expect(succeed("session_get", "{}").contains("\nSteps:\n1. "))
        for bpm in 100..<150 { desk.session.add(did: "\(bpm) beats per minute", [.tempo(Double(bpm))]) }
        let short = succeed("session_get", "{}"), long = succeed("session_get", #"{"detail":"steps"}"#)
        #expect(short.contains("The last 24 of 58 steps (detail steps lists all of them):\n35. ") && short.hasSuffix("\n58. 149 beats per minute"))
        #expect(long.contains("\nSteps:\n1. ") && long.hasSuffix("\n58. 149 beats per minute") && !long.contains("notes:"))
        #expect(succeed("undo", #"{"step":1}"#).contains("Step 1"))
    }

    @Test func soloMutesTheOthers() {
        desk.session = DiscoSession.session
        _ = succeed("mix_set", #"{"track":"bass","solo":true}"#)
        #expect(desk.session.song.tracks.filter { !$0.value.mix.isMuted }.map(\.key) == [.bass])
        _ = succeed("mix_set", #"{"track":"bass","solo":false}"#)
        #expect(desk.session.song.tracks.allSatisfy { !$0.value.mix.isMuted })
    }

    @Test func newInstrumentsFindARing() {
        for (name, instrument, lane) in [("Pad", "warm pad", Lane.chords), ("Keys", "electric piano", .piano), ("Strings", "strings", .arpeggiator), ("Deep", "sub bass", .bass), ("Bells", "bell", Lane.arpeggiator.relatives[1]), ("Voice", "soft lead", .lead), ("Shaker", "shaker", .tambourine), ("Pad 2", "warm pad", Lane.chords.relatives[1])] {
            _ = succeed("track_add", #"{"name":"\#(name)","instrument":"\#(instrument)","notes":[{"pitches":["C4"],"beats":[0]}]}"#)
            #expect(desk.session.song.tracks[lane]?.name == name)
        }
    }

    @Test func thereIsRoomFor24Tracks() {
        for number in 1...24 {
            _ = succeed("track_add", #"{"name":"Strings \#(number)","instrument":"strings","notes":[{"pitches":["A4"],"beats":[0]}]}"#)
            #expect(desk.session.song.tracks.count == number)
        }
        refuse("track_add", #"{"name":"One more","instrument":"strings","notes":[{"pitches":["A4"],"beats":[0]}]}"#, "All 24 tracks are in use: Strings")
        refuse("chords_set", #"{"chords":[{"name":"Dm7","beats":4}]}"#, "Name the track that should play the chords")
        _ = succeed("track_remove", #"{"track":"strings 7"}"#)
        _ = succeed("chords_set", #"{"chords":[{"name":"Dm7","beats":4}]}"#)
        #expect(desk.session.song.tracks.count == 24)
    }

    @Test func everyToolHasASchemaThatIsValidJSON() async throws {
        for tool in Tools.all {
            let schema = try #require(try JSONSerialization.jsonObject(with: Data(tool.schema.utf8)) as? [String: Any], "\(tool.name)")
            let properties = try #require(schema["properties"] as? [String: Any]), required = try #require(schema["required"] as? [String])
            #expect(required.allSatisfy { properties[$0] != nil })
            #expect(await !Tools.answer(ToolCall(tool: tool.name, [:]), on: desk) { _ in nil } hum: { _ in throw CancellationError() } sing: { _ in throw CancellationError() }.text.contains("There is no tool"))
        }
    }

    @Test func aNewSongIsEmpty() {
        desk.session = DiscoSession.session
        #expect(succeed("session_new", #"{"title":"Night drive","bpm":96}"#).contains("“Disco in D minor” is kept"))
        #expect(desk.session.song.tempo == 96)
        #expect(succeed("session_get", "{}").contains("There are no tracks yet."))
        refuse("track_remove", #"{"track":"bass"}"#, "There are no tracks yet")
    }

    @Test func pausedSongsSaySo() {
        desk.session = DiscoSession.session
        desk.pause()
        #expect(succeed("tempo_set", #"{"bpm":100}"#).contains("paused"))
    }
}

@MainActor
struct VoiceTests {
    let desk = TestDesk()

    @Test func anAgentCanWaitForASentence() async {
        desk.session = DiscoSession.session
        var asked: [Double] = []
        let answer = await Tools.answer(ToolCall(tool: "voice_next", ["wait_seconds": 20]), on: desk) {
            asked.append($0)
            return "make the bass livelier"
        } hum: { _ in throw CancellationError() } sing: { _ in throw CancellationError() }
        #expect(asked == [20])
        #expect(!answer.isError && answer.text.contains("“make the bass livelier”") && answer.text.contains("- Bass: analog bass"))
        #expect(await Tools.answer(ToolCall(tool: "voice_next", [:]), on: desk) { _ in nil } hum: { _ in throw CancellationError() } sing: { _ in throw CancellationError() }.text.contains("Call voice_next again"))
        #expect(await Tools.answer(ToolCall(tool: "voice_next", ["wait_seconds": 90]), on: desk) { _ in nil } hum: { _ in throw CancellationError() } sing: { _ in throw CancellationError() }.isError)
    }

    @Test func everythingElseIsDoneAtOnce() async {
        desk.session = DiscoSession.session
        let answer = await Tools.answer(ToolCall(tool: "mix_set", ["track": "Bass", "level": -3]), on: desk) { _ in nil } hum: { _ in throw CancellationError() } sing: { _ in throw CancellationError() }
        #expect(!answer.isError)
        #expect(desk.session.song.tracks[.bass]?.mix.level == -3)
    }

    @Test func anAgentCanListenToAHum() async throws {
        desk.session = DiscoSession.session
        #expect(desk.call("hum_get").text.contains("Nobody has hummed anything"))

        // The person hums D, E and F, an octave lower than the lead plays.
        let hum = Hum(stride(from: 0.0, to: 6, by: 0.02).map { beat in
            Hum.Reading(beat: beat, pitch: beat.truncatingRemainder(dividingBy: 2) < 1.8 ? [62, 64, 65][Int(beat / 2)] : nil, loudness: -20)
        })
        var asked: [String?] = []
        let answer = await Tools.answer(ToolCall(tool: "hum_get", ["listen": true, "track": "Lead"]), on: desk) { _ in nil } hum: { [desk] track in
            asked.append(track)
            desk.session.hum = hum
            return desk.session.add(did: "Lead plays what you hummed", [.write(.lead, hum.notes(in: Song(), near: 74), from: 0, to: Song.beats)])
        } sing: { _ in throw CancellationError() }
        #expect(asked == ["Lead"])
        #expect(!answer.isError && answer.text.contains("hummed 3 notes") && answer.text.contains("\"D5\""), "\(answer.text)")

        let steps = desk.session.steps, bass = desk.call("hum_get", #"{"track":"bass","feel":"loose"}"#)
        #expect(!bass.isError && bass.text.contains("loose") && bass.text.contains("\"D2\""), "\(bass.text)")
        #expect(desk.session.steps == steps)
        let failed = await Tools.answer(ToolCall(tool: "hum_get", ["listen": true]), on: desk) { _ in nil } hum: { _ in throw Refusal("No clear melody") } sing: { _ in throw CancellationError() }
        #expect(failed.isError && failed.text == "No clear melody")
    }

    private func sing(_ tool: String, _ arguments: String = "{}") async -> ToolAnswer {
        await Tools.answer(ToolCall(tool: tool, arguments: arguments), on: desk) { _ in nil } hum: { _ in throw CancellationError() } sing: { [desk] name in
            let line = Hum(stride(from: 0.0, to: 8, by: 0.02).map { Hum.Reading(beat: $0, pitch: $0 < 7 ? 62 : nil, loudness: -20) })
            desk.session.keep(Take(id: "one", tempo: 122, lead: 0.25, line: line, sound: Data([1, 2, 3])))
            return desk.session.add(did: "Added your voice", [.add(.vocals, Track(name: name ?? "Vocals", Vocal(take: "one")))])
        }
    }

    @Test func anAgentCanRecordAVoiceAndChangeIt() async {
        desk.session = DiscoSession.session
        #expect(desk.call("vocals_set", #"{"voice":"robot"}"#).text.contains("Nobody has sung yet"))
        let answer = await sing("vocals_record")
        #expect(!answer.isError && answer.text.contains("Step 9: the person sang, and Vocals plays it now, as natural"), "\(answer.text)")

        #expect(desk.call("vocals_set", #"{"voice":"Choir","shift":-12}"#).text.contains("Vocals is now choir, and is moved by -12 semitones"))
        #expect(desk.session.song.tracks[.vocals]?.vocal == Vocal(take: "one", voice: .choir, shift: -12))
        #expect(desk.call("session_get").text.contains("choir"))
        #expect(desk.call("vocals_set", #"{"voice":"opera"}"#).text.contains("natural, tuned, helium"))
        #expect(desk.call("vocals_set", #"{"track":"bass","voice":"deep"}"#).text.contains("Bass is not a recorded voice"))
        #expect(desk.call("vocals_set").text.contains("Say what to change"))

        // It has a sound, a mix and effects, but no notes.
        #expect(!desk.call("mix_set", #"{"track":"vocals","level":-3}"#).isError && !desk.call("effect_set", #"{"track":"vocals","effect":"echo","amount":0.4}"#).isError)
        let steps = desk.session.steps
        #expect(desk.call("notes_write", #"{"track":"vocals","notes":[{"pitches":["D4"],"beats":[0]}]}"#).isError)
        #expect(desk.call("track_update", #"{"track":"vocals","instrument":"organ"}"#).isError)
        #expect(desk.call("track_add", #"{"name":"Choir","instrument":"vocals","notes":[]}"#).isError)
        #expect(desk.session.steps == steps)
    }

    @Test func anAgentCanUsePlugIns() async {
        desk.session = DiscoSession.session
        #expect(await sing("plugins_find").text.contains("Acme: Space"))
        #expect(await sing("plugins_find", #"{"search":"drums"}"#).isError)

        let added = await sing("plugin_set", #"{"track":"piano","plugin":"space","parameters":{"mix":45,"room":"hall"}}"#)
        #expect(!added.isError && added.text.contains("Piano goes through Space, with Mix 45 % and Room Hall") && added.text.contains("- Room: Hall, one of Small, Large, Hall"), "\(added.text)")
        #expect(desk.session.song.tracks[.piano]?.plugIns.map(\.settings) == [Data([1])])
        #expect(desk.call("session_get").text.contains("Space"))

        let steps = desk.session.steps
        for (wrong, words) in [(#"{"mix":400}"#, "Mix goes from 0 to 100"), (#"{"room":"cave"}"#, "Small, Large and Hall"), (#"{"width":1}"#, "nothing called width")] {
            let answer = await sing("plugin_set", #"{"track":"piano","plugin":"space","parameters":\#(wrong)}"#)
            #expect(answer.isError && answer.text.contains(words), "\(answer.text)")
        }
        #expect(desk.knobs.map(\.value) == [45, 2] && desk.session.steps == steps)
        #expect(await sing("plugin_set", #"{"track":"piano","plugin":"Valhalla"}"#).text.contains("plugins_find"))
        #expect(await !sing("plugin_set", #"{"track":"piano","plugin":"space","on":false}"#).isError)
        #expect(desk.session.song.tracks[.piano]?.plugIns.map(\.isOn) == [false])
        #expect(await sing("plugin_set", #"{"track":"piano","plugin":"space","remove":true}"#).text.contains("took Space off Piano"))
        #expect(desk.session.song.tracks[.piano]?.plugIns == [])
    }

    /// It is handed every sentence, so waiting for one would keep it from answering.
    @Test func ourOwnAgentDoesNotWait() {
        #expect(Tools.forPartner.count == Tools.all.count - 1)
        #expect(!Tools.forPartner.contains { $0.name == "voice_next" })
    }
}

struct BridgeTests {
    private let path = NSTemporaryDirectory() + "helium-\(UInt32.random(in: 0...UInt32.max)).sock"

    @Test func callsReachTheAppAndAnswersComeBack() async throws {
        let server = try BridgeServer(path: path) { call in ToolAnswer("\(call.agent ?? "?") asked for \(call.tool) with \(call.arguments)") }
        let answers = try await withThrowingTaskGroup(of: ToolAnswer.self) { group in
            for index in 0..<100 { group.addTask { try await Bridge.send(ToolCall(tool: "undo", arguments: "{\"step\":\(index)}\n", agent: "test"), to: path) } }
            return try await group.reduce(into: []) { $0.append($1.text) }
        }
        #expect(Set(answers) == Set((0..<100).map { "test asked for undo with {\"step\":\($0)}\n" }))
        server.stop()
        await #expect(throws: Bridge.Failure.self) { try await Bridge.send(ToolCall(tool: "undo", arguments: "{}"), to: path) }
    }

    @Test func onlyOneAppListens() throws {
        let server = try BridgeServer(path: path) { _ in ToolAnswer("") }
        #expect(throws: Bridge.Failure.self) { _ = try BridgeServer(path: path) { _ in ToolAnswer("") } }
        server.stop()
    }

    @Test func aSocketLeftBehindIsReplaced() async throws {
        try Data().write(to: URL(fileURLWithPath: path))
        let server = try BridgeServer(path: path) { _ in ToolAnswer("here") }
        #expect(try await Bridge.send(ToolCall(tool: "undo", arguments: "{}"), to: path) == ToolAnswer("here"))
        server.stop()
    }
}

@Test func theClaudeAppIsToldWhatToStart() throws {
    let files = try ClaudeExtension.files(helper: "/Users/me/Sam's Apps/Helium Studio.app/Contents/Helpers/helium-mcp", version: "1.2.3", icon: Data([1]))
    #expect(files["helium-mcp"] == Data(#"exec '/Users/me/Sam'\''s Apps/Helium Studio.app/Contents/Helpers/helium-mcp'\#n"#.utf8))
    let manifest = try #require(JSONSerialization.jsonObject(with: files["manifest.json"]!) as? [String: Any])
    #expect(manifest["version"] as? String == "1.2.3")
    #expect((manifest["tools"] as? [Any])?.count == Tools.all.count)
    #expect(files["icon.png"] == Data([1]))
}
