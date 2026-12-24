import Foundation
import HeliumSong

extension Tools {
    /// Carries out what an agent asks for. `nextSentence` waits for the person to say something, for so many seconds. `hum`
    /// listens to them for one time round the loop and puts the melody on a track, and `sing` does it with their voice.
    @MainActor
    public static func answer(
        _ call: ToolCall, on desk: any Desk, nextSentence: (Double) async -> String?, hum: (String?) async throws -> Step, sing: (String?) async throws -> Step
    ) async -> ToolAnswer {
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
            if call.tool == "plugin_set" { return ToolAnswer(try await plugInSet(arguments, desk)) }
            if call.tool == "vocals_record" {
                let step = try await sing(try arguments.text("track"))
                guard let lane = step.changes.first?.lane, let track = desk.session.song.tracks[lane], let vocal = track.vocal else { return ToolAnswer("The recording is gone already.", isError: true) }
                return ToolAnswer("Step \(step.id): the person sang, and \(track.name) plays it now, as \(vocal.voice.rawValue)\(sung(vocal, in: desk.session)). There is nothing left to do unless they asked for another voice, which is vocals_set.")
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
            case "vocals_set": return ToolAnswer(try vocalsSet(arguments, desk))
            case "plugins_find": return ToolAnswer(try plugInsFind(arguments, desk))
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
            var parts = track.vocal.map { ["a recorded voice, \($0.voice.rawValue)\(sung($0, in: session))"] } ?? [track.instrument.name, count(track.notes)]
            if let vocal = track.vocal, vocal.shift != 0 { parts.append("\(vocal.shift.plain) semitones") }
            if track.instrument.hasPitch, let low = track.notes.map(\.pitch).min(), let high = track.notes.map(\.pitch).max() {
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
            if !track.plugIns.isEmpty { parts.append("plug-ins: " + track.plugIns.map { $0.name + ($0.isOn ? "" : " (off)") }.joined(separator: ", ")) }
            lines.append("- \(track.name): \(parts.joined(separator: "; "))")
            if wantsNotes, track.vocal == nil { lines.append("  notes: [\(NoteList.write(track.notes, for: track.instrument))]") }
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
        if let lane = named, let track = song.tracks[lane], track.instrument.hasPitch {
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
        guard instrument != .vocals else { throw Refusal("Only the person can sing. Call vocals_record when they are ready.") }
        if let lane = lane(called: name, in: song) {
            throw Refusal("There is a track called \(song.tracks[lane]!.name) already. Change it with notes_write or track_update, or choose another name.")
        }
        // The ring in the middle draws one line, so it is kept for the voices that sing one.
        let rings = instrument.lanes + Lane.played.filter { $0 != .lead } + [.lead]
        guard let lane = rings.first(where: { song.tracks[$0] == nil }) else {
            throw Refusal("All 7 tracks for instruments are in use: \(list(song)). Take one out with track_remove first, or change one with track_update and notes_write.")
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
            guard track.vocal == nil else { throw Refusal("\(track.name) is a recorded voice. Change it with vocals_set.") }
            guard instrument != .vocals, instrument.isKit == track.instrument.isKit, instrument.isPercussion == track.instrument.isPercussion else {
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
            guard track.instrument.hasPitch else { throw Refusal("\(track.name) is \(track.vocal == nil ? track.instrument.name : "a recorded voice"), which has no \(name). Its brightness can be changed.") }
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
            guard let free = (Instrument.polySynth.lanes + Lane.played).first(where: { song.tracks[$0] == nil }) else {
                throw Refusal("All 7 tracks for instruments are in use: \(list(song)). Name the track that should play the chords.")
            }
            player = free
            changes.append(.add(free, Track(name: "Chords", instrument: .polySynth)))
        }
        if let track = song.tracks[player], !track.instrument.hasPitch { throw Refusal("\(track.name) can't play chords.") }
        changes.append(.write(player, notes, from: 0, to: Song.beats))

        let step = desk.add(did: try arguments.text("caption") ?? names, changes)
        let others = Lane.allCases.filter { $0 != player }.compactMap { song.tracks[$0] }.filter { $0.instrument.hasPitch }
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
        guard track.vocal == nil else { throw Refusal("\(track.name) is a recorded voice and has no notes. To give the melody to an instrument, ask the person to hum it with hum_get.") }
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

    // MARK: - Voices

    /// The notes somebody sang, to know what goes with them.
    private static func sung(_ vocal: Vocal, in session: Session) -> String {
        guard let line = session.takes.first(where: { $0.id == vocal.take })?.line else { return "" }
        let tones = line.tones(in: session.song.harmony).filter { $0.beats.upperBound - $0.beats.lowerBound > 0.15 }
        guard !tones.isEmpty else { return "" }
        return ", sung " + tones.prefix(24).map { "\(Pitch.name($0.pitch)) at \((((($0.beats.lowerBound + line.start).truncatingRemainder(dividingBy: Song.beats)) * 4).rounded() / 4).plain)" }.joined(separator: ", ")
    }

    @MainActor
    private static func vocalsSet(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let song = desk.session.song, singers = Lane.allCases.filter { song.tracks[$0]?.vocal != nil }
        guard let first = singers.first else { throw Refusal("Nobody has sung yet. Call vocals_record when the person is ready to sing.") }
        let lane = try arguments.text("track").map { try find($0, in: song) } ?? first
        guard let track = song.tracks[lane], var vocal = track.vocal else { throw Refusal("\(song.tracks[lane]?.name ?? "That") is not a recorded voice. Those are \(join(singers.map { song.tracks[$0]!.name })).") }
        guard try arguments.text("track") != nil || singers.count == 1 else { throw Refusal("Say which voice: \(join(singers.map { song.tracks[$0]!.name })).") }

        var did: [String] = []
        if let voice = try arguments.choice("voice", Voice.self) {
            vocal.voice = voice
            did.append(voice == .natural ? "sounds as it was sung" : "is now \(voice.rawValue)")
        }
        if let shift = try arguments.number("shift", in: -24...24) {
            vocal.shift = shift
            did.append(shift == 0 ? "is at the pitch it was sung" : "is moved by \(shift.plain) semitones")
        }
        if let delay = try arguments.number("delay_ms", in: -500...500) {
            vocal.delay = delay
            did.append(delay == 0 ? "plays when it was sung" : "plays \(abs(delay).plain) ms \(delay > 0 ? "later" : "earlier")")
        }
        if let isClean = try arguments.flag("clean") {
            vocal.isClean = isClean
            did.append(isClean ? "has nothing but the voice in it" : "is the whole recording")
        }
        guard let caption = did.first else { throw Refusal("Say what to change: voice, shift, delay_ms or clean.") }
        let step = desk.add(did: try arguments.text("caption") ?? "\(track.name) \(caption)", [.vocal(lane, vocal)])
        return "Step \(step.id): \(track.name) \(did.joined(separator: ", and ")). \(desk.whenHeard)"
    }

    // MARK: - Plug-ins

    @MainActor
    private static func plugInsFind(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let words = try arguments.text("search")?.split(separator: " ").map { Arguments.simple(String($0)) } ?? []
        let found = desk.plugIns.filter { model in words.allSatisfy { Arguments.simple(model.maker + model.name).contains($0) } }
        guard !found.isEmpty else { throw Refusal(words.isEmpty ? "There are no plug-ins on this Mac." : "No plug-in on this Mac matches that. Leave out search to see all of them.") }
        let makers = Dictionary(grouping: found, by: \.maker).sorted { ($0.key == "Apple" ? 1 : 0, $0.key.lowercased()) < ($1.key == "Apple" ? 1 : 0, $1.key.lowercased()) }
        return "\(found.count) of the \(desk.plugIns.count) effects on this Mac. Put one on a track with plugin_set.\n" + makers.map { "\($0.key): \($0.value.map(\.name).joined(separator: ", "))" }.joined(separator: "\n")
    }

    @MainActor
    private static func plugInSet(_ arguments: Arguments, _ desk: any Desk) async throws -> String {
        let (lane, track) = try track(arguments, desk), name = try arguments.require("plugin", arguments.text("plugin"))
        var list = track.plugIns, isNew = false
        let index: Int
        if let here = match(name, list.map(\.name)) { index = here } else {
            guard try arguments.flag("remove") != true else { throw Refusal("\(track.name) doesn't go through \(name). \(list.isEmpty ? "It has no plug-ins." : "It goes through \(join(list.map(\.name))).")") }
            let models = desk.plugIns
            guard let model = match(name, models.map(\.name)) ?? match(name, models.map { $0.maker + $0.name }) else { throw Refusal("There is no plug-in called \(name), or more than one. Look for its exact name with plugins_find.") }
            (index, isNew) = (list.count, true)
            list.append(PlugIn(models[model]))
        }
        let plugIn = list[index]
        if try arguments.flag("remove") == true {
            list.remove(at: index)
            let step = desk.add(did: try arguments.text("caption") ?? "\(track.name) without \(plugIn.name)", [.plugIns(lane, list)])
            return "Step \(step.id): took \(plugIn.name) off \(track.name). \(desk.whenHeard)"
        }

        // All of the names are checked before anything moves.
        let values = try arguments.settings("parameters")
        var problem: String?, turned: [String] = []
        let (settings, knobs) = try await desk.turn({ _ in nil }, of: plugIn)
        var wanted: [String: Double] = [:]
        for (name, value) in values.sorted(by: { $0.key < $1.key }) {
            guard let knob = match(name, knobs.map(\.name)).map({ knobs[$0] }) else {
                problem = "\(plugIn.name) has nothing called \(name), or more than one."
                break
            }
            switch value {
            case .number(let number) where knob.range.contains(number): wanted[knob.name] = number
            case .number: problem = "\(knob.name) goes from \(knob.range.lowerBound.plain) to \(knob.range.upperBound.plain)."
            case .text(let text):
                if let choice = match(text, knob.choices) { wanted[knob.name] = knob.range.lowerBound + Double(choice) } else { problem = "\(knob.name) can be \(knob.choices.isEmpty ? "a number" : join(knob.choices))." }
            case .bool(let isOn): wanted[knob.name] = isOn ? knob.range.upperBound : knob.range.lowerBound
            default: problem = "\(knob.name) needs a number."
            }
            if problem != nil { break }
            turned.append("\(knob.name) \(describe(knob, wanted[knob.name]!))")
        }
        let search = try arguments.text("search").map(Arguments.simple)
        func readout(_ knobs: [PlugIn.Knob]) -> String {
            let found = knobs.filter { search == nil || Arguments.simple($0.name).contains(search!) }
            guard !found.isEmpty else { return "Nothing in it can be set from here." }
            return "Parameters:\n" + found.prefix(40).map { "- \($0.name): \(describe($0, $0.value)), " + ($0.choices.isEmpty ? "\($0.range.lowerBound.plain) to \($0.range.upperBound.plain)" : "one of \($0.choices.prefix(24).joined(separator: ", "))") }.joined(separator: "\n")
                + (found.count > 40 ? "\nThere are \(found.count - 40) more. Narrow them down with search." : "")
        }
        if let problem { throw Refusal("\(problem) Nothing has changed. \(readout(knobs))") }

        let isOn = try arguments.flag("on") ?? true
        guard isNew || !wanted.isEmpty || isOn != plugIn.isOn else { return "\(plugIn.name) on \(track.name) is \(isOn ? "on" : "off"). Nothing has changed. \(readout(knobs))" }
        let after = wanted.isEmpty ? (settings, knobs) : try await desk.turn({ wanted[$0.name] }, of: plugIn)
        // The song may have changed while the plug-in was loading.
        var now = desk.session.song.tracks[lane]?.plugIns ?? list
        let place = now.firstIndex { $0.id == plugIn.id } ?? now.count
        if place == now.count { now.append(plugIn) }
        (now[place].settings, now[place].isOn) = (after.0, isOn)
        let did = isNew ? "\(track.name) goes through \(plugIn.name)" : wanted.isEmpty ? "\(plugIn.name) on \(track.name) is \(isOn ? "on" : "off")" : "\(plugIn.name) adjusted on \(track.name)"
        let step = desk.add(did: try arguments.text("caption") ?? did, [.plugIns(lane, now)])
        return "Step \(step.id): \(did)\(turned.isEmpty ? "" : ", with \(join(turned))"). \(desk.whenHeard)" + (isNew ? "\n\(readout(after.1))" : "")
    }

    private static func describe(_ knob: PlugIn.Knob, _ value: Double) -> String {
        let place = Int((value - knob.range.lowerBound).rounded())
        return knob.choices.indices.contains(place) ? knob.choices[place] : "\(value.plain)\(knob.unit.isEmpty ? "" : " \(knob.unit)")"
    }

    /// The one name that somebody can mean. An exact one wins.
    private static func match(_ name: String, _ names: [String]) -> Int? {
        let wanted = Arguments.simple(name), names = names.map(Arguments.simple)
        if let exact = names.firstIndex(of: wanted) { return exact }
        let close = names.indices.filter { !wanted.isEmpty && names[$0].contains(wanted) }
        return close.count == 1 ? close[0] : nil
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
        let look = try look(arguments, after: desk.look)
        guard [nil, "stage", "studio", "projector"].contains(view) else { throw Refusal("view should be stage, studio or projector.") }
        guard open == nil || view == "studio" else { throw Refusal("A track opens in the studio, so leave out view or set it to studio.") }
        guard view != nil || look != nil || project != nil || brightness != nil || motion != nil else { throw Refusal("Say what to change: view, track, look, project, brightness or motion.") }

        var done: [String] = []
        if let project {
            guard let screen = desk.project(project) else {
                throw Refusal("This Mac has no second screen right now. The person can connect a projector with a cable, or with AirPlay in Control Center, and then ask again.")
            }
            let shown = look ?? desk.look, picture = shown == .ring ? "The ring" : shown.name
            done.append(project ? "\(picture) is on \(screen) now." : "\(picture) is off the wall.")
        }
        if let look {
            desk.show(look)
            done.append("The look is \(look.name) now.")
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

    /// One by name, or the one next to it.
    private static func look(_ arguments: Arguments, after now: Look) throws -> Look? {
        switch try arguments.text("look").map(Arguments.simple) {
        case "next": now.next()
        case "previous": now.next(-1)
        default: try arguments.choice("look", Look.self)
        }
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
