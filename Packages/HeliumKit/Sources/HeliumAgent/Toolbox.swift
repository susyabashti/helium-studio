import Foundation
import HeliumSong

extension Tools {
    /// Carries out what an agent asks for. `nextSentence` waits for the person to say something, for so many seconds, and
    /// `hum` listens to them for one time round the loop and puts the melody on a track.
    @MainActor
    public static func answer(_ call: ToolCall, on desk: any Desk, nextSentence: (Double) async -> String?, hum: (String?) async throws -> Step) async -> ToolAnswer {
        guard waits(call.tool) else { return run(call, on: desk) }
        do {
            let arguments = try Arguments(call.arguments)
            if call.tool == "hum_get" {
                guard try arguments.flag("listen") == true else { return run(call, on: desk) }
                let step = try await hum(try arguments.text("track"))
                guard let lane = step.changes.first?.lane, let track = desk.session.song.tracks[lane] else { return ToolAnswer("The melody is gone already.", isError: true) }
                return ToolAnswer("""
                    Step \(step.id): the person hummed \(count(track.notes)), and \(track.name), \(track.instrument.name), plays them now. There is nothing left to do unless they asked for another instrument or feel.
                    notes: [\(NoteList.write(track.notes, for: track.instrument))]
                    """)
            }
            let seconds = try arguments.number("wait_seconds", in: 1...50) ?? 50
            guard let sentence = await nextSentence(seconds) else {
                return ToolAnswer("Nobody has said anything yet. Call voice_next again to keep listening, unless the person wants to stop.")
            }
            return ToolAnswer("""
                The person said: “\(sentence)”
                It was spoken and turned into text, so a word may be wrong. Make the change right away, then call voice_next again.

                \(run(ToolCall(tool: "session_get", arguments: "{}"), on: desk).text)
                """)
        } catch {
            return ToolAnswer((error as? Refusal)?.text ?? error.localizedDescription, isError: true)
        }
    }

    /// Carries out everything that is done at once.
    @MainActor
    public static func run(_ call: ToolCall, on desk: any Desk) -> ToolAnswer {
        do {
            let arguments = try Arguments(call.arguments)
            switch call.tool {
            case "session_get": return ToolAnswer(try sessionGet(arguments, desk))
            case "session_new": return ToolAnswer(try sessionNew(arguments, desk))
            case "track_add": return ToolAnswer(try trackAdd(arguments, desk))
            case "track_update": return ToolAnswer(try trackUpdate(arguments, desk))
            case "track_remove": return ToolAnswer(try trackRemove(arguments, desk))
            case "chords_set": return ToolAnswer(try chordsSet(arguments, desk))
            case "notes_write": return ToolAnswer(try notesWrite(arguments, desk))
            case "effect_set": return ToolAnswer(try effectSet(arguments, desk))
            case "mix_set": return ToolAnswer(try mixSet(arguments, desk))
            case "tempo_set": return ToolAnswer(try tempoSet(arguments, desk))
            case "playback_set": return ToolAnswer(try playbackSet(arguments, desk))
            case "stage_set": return ToolAnswer(try stageSet(arguments, desk))
            case "undo": return ToolAnswer(try undo(arguments, desk))
            case "hum_get": return ToolAnswer(try humGet(arguments, desk))
            default: throw Refusal("There is no tool called \(call.tool). The tools are: \(all.map(\.name).joined(separator: ", ")).")
            }
        } catch let refusal as Refusal {
            return ToolAnswer(refusal.text, isError: true)
        } catch {
            return ToolAnswer("That didn't work: \(error.localizedDescription)", isError: true)
        }
    }

    // MARK: - Reading

    @MainActor
    private static func sessionGet(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let session = desk.session, song = session.song, moment = desk.moment
        let only = try arguments.text("track").map { try find($0, in: song) }
        let wantsNotes = try arguments.text("detail") == "notes" || only != nil

        var lines = ["“\(session.title)”, \(song.tempo.plain) BPM, \(moment.isPlaying ? "playing" : "paused"). A loop of 4 bars, beats 0 to 16."]
        if !song.chords.isEmpty {
            lines.append("Chords: " + song.chords.map { "\($0.name) for \($0.beats.plain) beats" }.joined(separator: ", ") + ".")
        }
        lines.append(song.tracks.isEmpty ? "There are no tracks yet." : "Tracks:")
        for lane in Lane.allCases {
            guard let track = song.tracks[lane], only == nil || only == lane else { continue }
            var parts = [track.instrument.name, count(track.notes)]
            if !track.instrument.isKit, !track.instrument.isPercussion, let low = track.notes.map(\.pitch).min(), let high = track.notes.map(\.pitch).max() {
                parts.append("\(Pitch.name(low)) to \(Pitch.name(high))")
            }
            if track.mix.level != 0 { parts.append("\(track.mix.level.plain) dB") }
            if track.mix.pan != 0 { parts.append("pan \(track.mix.pan.plain)") }
            if track.mix.isMuted { parts.append("muted") }
            if desk.silenced.contains(lane) { parts.append("silenced by the person") }
            if track.timbre.brightness != 0 { parts.append("brightness \(track.timbre.brightness.plain)") }
            if let attack = track.timbre.attack { parts.append("attack \(attack.plain)") }
            if let release = track.timbre.release { parts.append("release \(release.plain)") }
            let effects = effects(of: track)
            if !effects.isEmpty { parts.append(effects) }
            lines.append("- \(track.name): \(parts.joined(separator: "; "))")
            if wantsNotes { lines.append("  notes: [\(NoteList.write(track.notes, for: track.instrument))]") }
        }
        if only == nil, !session.steps.isEmpty {
            lines.append("Steps:")
            lines += session.steps.map { "\($0.id). \($0.did)\($0.isOn ? "" : " (off)")" }
        }
        return lines.joined(separator: "\n")
    }

    @MainActor
    private static func humGet(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        guard let hum = desk.session.hum else { throw Refusal("Nobody has hummed anything in this song yet. Call hum_get with listen set to true when the person is ready to hum.") }
        var song = desk.session.song, middle = 70.0, instrument = Instrument.softLead, place = ", moved to where a lead plays"
        let named = try arguments.text("track").map { try find($0, in: song) }
        if let lane = named, let track = song.tracks[lane], !track.instrument.isKit, !track.instrument.isPercussion {
            let pitches = track.notes.map(\.pitch).sorted()
            if !pitches.isEmpty { middle = Double(pitches[pitches.count / 2]) }
            (instrument, place) = (track.instrument, ", moved to where \(track.name) plays")
            song.tracks[lane] = nil
        }
        let feel = try arguments.choice("feel", Hum.Feel.self) ?? .tight, notes = hum.notes(in: song, feel: feel, near: middle)
        guard !notes.isEmpty else { throw Refusal("There was no clear melody in the last hum. Ask the person to try again, a little louder.") }
        return "The person hummed \(count(notes)). This is a \(feel.rawValue) reading\(place). Nothing has changed; use notes_write or track_add to play it.\nnotes: [\(NoteList.write(notes, for: instrument))]"
    }

    // MARK: - Tracks

    @MainActor
    private static func trackAdd(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let song = desk.session.song
        let name = try arguments.require("name", arguments.text("name"))
        let instrument = try arguments.require("instrument", arguments.choice("instrument", Instrument.self))
        if let lane = lane(called: name, in: song) {
            throw Refusal("There is a track called \(song.tracks[lane]!.name) already. Change it with notes_write or track_update, or choose another name.")
        }
        // The ring in the middle draws one line, so it is kept for the voices that sing one.
        let rings = instrument.lanes + Lane.allCases.filter { $0 != .lead } + [.lead]
        guard let lane = rings.first(where: { song.tracks[$0] == nil }) else {
            throw Refusal("All 7 tracks are in use: \(list(song)). Take one out with track_remove first, or change one with track_update and notes_write.")
        }
        let notes = try NoteList.read(arguments.list("notes") ?? [], for: instrument, repeatEvery: repeatEvery(arguments))
        guard !notes.isEmpty else { throw Refusal("notes is missing. A track without notes can't be heard.") }

        var track = Track(name: name, instrument: instrument, notes: notes)
        track.mix.level = try arguments.number("level", in: levels) ?? 0
        track.mix.pan = try arguments.number("pan", in: -1...1) ?? 0
        track.effects = try arguments.amounts("effects", Effect.self)
        let step = desk.add(did: try arguments.text("caption") ?? "Added \(name)", [.add(lane, track)])
        let effects = effects(of: track)
        return "Step \(step.id): added \(name), \(instrument.name), \(count(notes))\(effects.isEmpty ? "" : ", with \(effects)"). \(desk.whenHeard)"
    }

    @MainActor
    private static func trackUpdate(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let (lane, track) = try track(arguments, desk)
        var changes: [Change] = [], did: [String] = []
        if let instrument = try arguments.choice("instrument", Instrument.self) {
            guard instrument.isKit == track.instrument.isKit, instrument.isPercussion == track.instrument.isPercussion else {
                throw Refusal("\(track.name) plays \(track.instrument.name), and its notes mean nothing to \(instrument.name). Add a new track with track_add, and take this one out if it is no longer needed.")
            }
            changes.append(.instrument(lane, instrument))
            did.append("now plays \(instrument.name)")
        }
        var timbre = track.timbre
        if let brightness = try arguments.number("brightness", in: -1...1) {
            timbre.brightness = brightness
            did.append("has brightness \(brightness.plain)")
        }
        for (name, path) in [("attack", \Timbre.attack), ("release", \Timbre.release)] {
            guard let seconds = try arguments.number(name, in: 0...5) else { continue }
            guard !track.instrument.isKit, !track.instrument.isPercussion else { throw Refusal("\(track.name) plays \(track.instrument.name), which has no \(name). Its brightness can be changed.") }
            timbre[keyPath: path] = seconds
            did.append("has \(name) set to \(seconds.plain) seconds")
        }
        if timbre != track.timbre { changes.append(.timbre(lane, timbre)) }
        guard !did.isEmpty else { throw Refusal("Say what to change: instrument, brightness, attack or release.") }

        let step = desk.add(did: try arguments.text("caption") ?? "\(track.name) \(did[0])", changes)
        return "Step \(step.id): \(track.name) \(did.joined(separator: ", and ")). \(desk.whenHeard)"
    }

    @MainActor
    private static func trackRemove(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let (lane, track) = try track(arguments, desk)
        let step = desk.add(did: try arguments.text("caption") ?? "Took out \(track.name)", [.remove(lane)])
        return "Step \(step.id): took out \(track.name). Left are \(list(desk.session.song)). \(desk.whenHeard)"
    }

    // MARK: - Notes

    @MainActor
    private static func chordsSet(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let song = desk.session.song
        let chords = try (arguments.list("chords") ?? []).map { entry in
            guard let name = entry["name"]?.text, let beats = entry["beats"]?.number, beats >= 0.5 else {
                throw Refusal("Each chord needs a name and a number of beats, such as {\"name\":\"Dm7\",\"beats\":4}.")
            }
            let chord = Chord(name: name, beats: beats)
            guard chord.pitches != nil else { throw Refusal("\(name) is not a chord Helium knows. Try a name such as Dm7, Fmaj7, G, Bb6, F#m7b5, Csus4 or C/E, or write the notes with notes_write.") }
            return chord
        }
        guard !chords.isEmpty else { throw Refusal("chords is missing.") }
        let total = chords.reduce(0) { $0 + $1.beats }
        guard total <= Song.beats else { throw Refusal("These chords last \(total.plain) beats, and the loop has 16. Make them shorter, or use fewer.") }

        let notes = Chord.notes(chords), names = chords.map(\.name).joined(separator: ", ")
        var changes: [Change] = [.chords(chords)], player: Lane
        if let wanted = try arguments.text("track") {
            player = try find(wanted, in: song)
        } else if let lane = lane(called: "Chords", in: song) {
            player = lane
        } else {
            guard let free = (Instrument.polySynth.lanes + Lane.allCases).first(where: { song.tracks[$0] == nil }) else {
                throw Refusal("All 7 tracks are in use: \(list(song)). Name the track that should play the chords.")
            }
            player = free
            changes.append(.add(free, Track(name: "Chords", instrument: .polySynth)))
        }
        if let track = song.tracks[player], track.instrument.isKit || track.instrument.isPercussion { throw Refusal("\(track.name) can't play chords.") }
        changes.append(.write(player, notes, from: 0, to: Song.beats))

        let step = desk.add(did: try arguments.text("caption") ?? names, changes)
        let others = Lane.allCases.filter { $0 != player }.compactMap { song.tracks[$0] }.filter { !$0.instrument.isKit && !$0.instrument.isPercussion }
        let warning = song.chords == chords || others.isEmpty ? "" : " \(join(others.map(\.name))) still \(others.count == 1 ? "has its" : "have their") old notes, so rewrite what no longer fits."
        let voicings = Set(chords.map(\.name)).count > 8 ? "" : " as " + chords.reduce(into: [String]()) { list, chord in
            let voicing = "\(chord.name) (\((chord.pitches ?? []).map(Pitch.name).joined(separator: " ")))"
            if !list.contains(voicing) { list.append(voicing) }
        }.joined(separator: ", ")
        let track = desk.session.song.tracks[player]!
        return "Step \(step.id): \(track.name), \(track.instrument.name), plays the chords\(voicings). \(desk.whenHeard)\(warning)"
    }

    @MainActor
    private static func notesWrite(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let (lane, track) = try track(arguments, desk)
        let notes = try NoteList.read(arguments.list("notes") ?? [], for: track.instrument, repeatEvery: repeatEvery(arguments))
        let from = try arguments.number("from", in: 0...Song.beats) ?? 0, to = try arguments.number("to", in: 0...Song.beats) ?? Song.beats
        let change: Change, did: String
        switch try arguments.text("mode") ?? "replace" {
        case "add":
            guard !notes.isEmpty else { throw Refusal("There are no notes to add.") }
            guard track.notes.count + notes.count <= 512 else { throw Refusal("\(track.name) would have more than 512 notes.") }
            change = .write(lane, notes, from: 0, to: 0)
            did = "added \(count(notes)) to \(track.name)"
        case "replace":
            guard from < to else { throw Refusal("from should be less than to.") }
            guard notes.allSatisfy({ $0.beat >= from && $0.beat < to }) else { throw Refusal("Some notes start outside beats \(from.plain) to \(to.plain), which is the part you are replacing.") }
            if notes.isEmpty, from == 0, to == Song.beats { throw Refusal("notes is missing. To silence a track, use mix_set with mute, or track_remove.") }
            change = .write(lane, notes, from: from, to: to)
            did = "\(track.name) has \(count(notes, "new note"))" + (to - from < Song.beats ? " from beat \(from.plain) to \(to.plain)" : "")
        default: throw Refusal("mode should be replace or add.")
        }
        let step = desk.add(did: try arguments.text("caption") ?? "New notes for \(track.name)", [change])
        return "Step \(step.id): \(did). \(desk.whenHeard)"
    }

    private static func repeatEvery(_ arguments: Arguments) throws -> Double? {
        try arguments.number("repeat_every", in: 0.25...Song.beats)
    }

    // MARK: - Sound

    @MainActor
    private static func effectSet(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let (lane, track) = try track(arguments, desk)
        let effect = try arguments.require("effect", arguments.choice("effect", Effect.self))
        let amount = try arguments.require("amount", arguments.number("amount", in: 0...1))
        let did = amount == 0 ? "\(track.name) without \(effect.rawValue)" : "\(effect.rawValue.capitalized) on \(track.name)"
        let step = desk.add(did: try arguments.text("caption") ?? did, [.effect(lane, effect, amount)])
        return "Step \(step.id): \(effect.rawValue) on \(track.name) went from \(track.amount(of: effect).plain) to \(amount.plain). \(desk.whenHeard)"
    }

    @MainActor
    private static func mixSet(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let (lane, track) = try track(arguments, desk)
        let song = desk.session.song
        var changes: [Change] = [], did: [String] = []
        /// Without a verb, because a track may be called Bass or Drums.
        var caption: String?
        if let level = try arguments.number("level", in: levels) {
            changes.append(.level(lane, level))
            caption = "\(track.name) \(level < track.mix.level ? "quieter" : "louder")"
            did.append("\(track.name) went from \(track.mix.level.plain) to \(level.plain) dB")
        }
        if let pan = try arguments.number("pan", in: -1...1) {
            changes.append(.pan(lane, pan))
            did.append("\(track.name) is \(pan == 0 ? "in the middle" : "panned to \(pan.plain)")")
        }
        if let mute = try arguments.flag("mute") {
            changes.append(.mute(lane, mute))
            if mute || caption == nil { caption = "\(track.name) \(mute ? "muted" : "back")" }
            did.append("\(track.name) is \(mute ? "muted" : "back")")
        }
        if let solo = try arguments.flag("solo") {
            for other in song.tracks.keys { changes.append(.mute(other, solo && other != lane)) }
            caption = solo ? "Only \(track.name)" : "Everything is back"
            did.append(solo ? "only \(track.name) is heard" : "every track is heard again")
        }
        guard let first = did.first else { throw Refusal("Say what to change: level, pan, mute or solo.") }
        let step = desk.add(did: try arguments.text("caption") ?? caption ?? first.prefix(1).uppercased() + first.dropFirst(), changes)
        let silenced = desk.silenced.contains(lane) ? " The person has silenced \(track.name) by hand, so they won't hear it until they switch it back on." : ""
        return "Step \(step.id): \(did.joined(separator: ", and ")). \(desk.whenHeard)\(silenced)"
    }

    @MainActor
    private static func tempoSet(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let tempo = try arguments.require("bpm", arguments.number("bpm", in: Song.tempos)), old = desk.session.song.tempo
        let step = desk.add(did: try arguments.text("caption") ?? "\(tempo.plain) beats per minute", [.tempo(tempo)])
        return "Step \(step.id): the tempo went from \(old.plain) to \(tempo.plain) BPM. \(desk.whenHeard)"
    }

    // MARK: - The session

    @MainActor
    private static func sessionNew(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let title = try arguments.require("title", arguments.text("title")), old = desk.session.title
        let tempo = try arguments.number("bpm", in: Song.tempos) ?? Song.defaultTempo
        desk.startNewSong(title: title, tempo: tempo)
        return "“\(title)” is open and empty, at \(tempo.plain) BPM. “\(old)” is kept in the Song menu. Drums or chords are a good first track."
    }

    @MainActor
    private static func playbackSet(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        switch try arguments.require("action", arguments.text("action")) {
        case "play": desk.play(); return "The song is playing."
        case "pause": desk.pause(); return "The song is paused."
        case "start_over": desk.startOver(); return "The session plays from its first step, and adds one step each time round the loop."
        default: throw Refusal("action should be play, pause or start_over.")
        }
    }

    @MainActor
    private static func stageSet(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let open = try arguments.text("track").map { try find($0, in: desk.session.song) }, view = try arguments.text("view") ?? open.map { _ in "studio" }
        let brightness = try arguments.number("brightness", in: 0.4...1.8), motion = try arguments.number("motion", in: 0...1.5), project = try arguments.flag("project")
        guard [nil, "stage", "studio", "projector"].contains(view) else { throw Refusal("view should be stage, studio or projector.") }
        guard open == nil || view == "studio" else { throw Refusal("A track opens in the studio, so leave out view or set it to studio.") }
        guard view != nil || project != nil || brightness != nil || motion != nil else { throw Refusal("Say what to change: view, track, project, brightness or motion.") }

        var done: [String] = []
        if let project {
            guard let screen = desk.project(project) else {
                throw Refusal("This Mac has no second screen right now. The person can connect a projector with a cable, or with AirPlay in Control Center, and then ask again.")
            }
            done.append(project ? "The ring is on \(screen) now." : "The ring is off the wall.")
        }
        switch view {
        case "stage":
            desk.showStage()
            done.append("They see the stage now.")
        case "studio":
            desk.showStudio(opening: open)
            done.append("They see the studio now\(open.flatMap { desk.session.song.tracks[$0] }.map { ", with \($0.name) open" } ?? "").")
        case "projector":
            desk.showProjector()
            done.append("They see where to fit the picture to their wall.")
        default: break
        }
        if brightness != nil || motion != nil {
            desk.setWall(brightness: brightness, motion: motion)
            done.append("On the wall, " + [brightness.map { "brightness is \($0.plain)" }, motion.map { "motion is \($0.plain)" }].compactMap(\.self).joined(separator: " and ") + " now.")
        }
        return done.joined(separator: " ")
    }

    @MainActor
    private static func undo(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let steps = desk.session.steps, isOn = try arguments.flag("on") ?? false
        let wanted = try arguments.number("step", in: 1...1e6).map { Int($0) }
        guard let step = wanted.map({ id in steps.first { $0.id == id } }) ?? (isOn ? steps.last { !$0.isOn } : steps.last { $0.isOn }) else {
            guard let last = steps.last else { throw Refusal("There is nothing to undo.") }
            if let wanted { throw Refusal("There is no step \(wanted). The steps go from 1 to \(last.id).") }
            throw Refusal(isOn ? "No step is off." : "Every step is off already.")
        }
        guard step.isOn != isOn else { return "Step \(step.id), “\(step.did)”, is \(isOn ? "on" : "off") already." }
        desk.setStep(step.id, isOn: isOn)
        return "Step \(step.id), “\(step.did)”, is \(isOn ? "back" : "off"). \(desk.whenHeard)"
    }

    // MARK: - Saying it

    private static let levels = -40.0...12.0

    private static func count(_ notes: [Note], _ word: String = "note") -> String { "\(notes.count) \(word)\(notes.count == 1 ? "" : "s")" }

    private static func effects(of track: Track) -> String {
        Effect.allCases.filter { track.amount(of: $0) > 0 }.map { "\($0.rawValue) \(track.amount(of: $0).plain)" }.joined(separator: ", ")
    }

    // MARK: - Finding tracks

    @MainActor
    private static func track(_ arguments: Arguments, _ desk: any Desk) throws -> (Lane, Track) {
        let song = desk.session.song, lane = try find(arguments.require("track", arguments.text("track")), in: song)
        return (lane, song.tracks[lane]!)
    }

    private static func find(_ name: String, in song: Song) throws -> Lane {
        if let lane = lane(called: name, in: song) { return lane }
        // “The piano” is clear enough when there is only one.
        let wanted = Arguments.simple(name), close = song.tracks.filter {
            let names = [$1.name, $1.instrument.name].map(Arguments.simple)
            return names.contains { $0.contains(wanted) || wanted.contains($0) }
        }
        if close.count == 1 { return close.first!.key }
        throw Refusal(song.tracks.isEmpty ? "There are no tracks yet. Add one with track_add." : "There is no track called \(name). The tracks are \(list(song)).")
    }

    private static func lane(called name: String, in song: Song) -> Lane? {
        Lane.allCases.first { lane in song.tracks[lane].map { Arguments.simple($0.name) == Arguments.simple(name) } == true }
    }

    private static func list(_ song: Song) -> String {
        song.tracks.isEmpty ? "no tracks" : join(Lane.allCases.compactMap { song.tracks[$0]?.name })
    }

    private static func join(_ names: [String]) -> String {
        names.count < 2 ? names.joined() : names.dropLast().joined(separator: ", ") + " and " + names.last!
    }
}
