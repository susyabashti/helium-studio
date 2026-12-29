import Foundation
import HeliumSong

extension Tools {
    /// Carries out what an agent asks for. `nextSentence` waits for the person to say something, for so many seconds. `hum`
    /// listens to them for one time round the loop and puts the melody on a track, and `sing` does it with their voice.
    @MainActor
    public static func answer(
        _ call: ToolCall, on desk: any Desk, nextSentence: (Double) async -> String?, hum: (String?) async throws -> Step, sing: (String?) async throws -> Step
    ) async -> ToolAnswer {
        let before = desk.form
        guard waits(call.tool) else { return await listening(run(call, on: desk), to: call, since: before, on: desk) }
        do {
            let arguments = try Arguments(call.arguments)
            switch call.tool {
            case "audio_add": return await listening(ToolAnswer(try await audioAdd(arguments, desk)), to: call, since: before, on: desk)
            case "sound_make": return try await soundMake(arguments, desk)
            case "pack_add": return ToolAnswer(try await packAdd(arguments, desk))
            case "sounds_get": return try await soundsGet(arguments, desk)
            case "sound_set": return try await soundSet(arguments, desk)
            case "audio_set": return await listening(ToolAnswer(try await audioSet(arguments, desk)), to: call, since: before, on: desk)
            case "session_export": return ToolAnswer(try await sessionExport(arguments, desk))
            case "plugins_find": return ToolAnswer(try await plugInsFind(arguments, desk))
            case "plugin_set": return ToolAnswer(try await plugInSet(arguments, desk))
            case "hum_get":
                guard try arguments.flag("listen") == true else { return run(call, on: desk) }
                try goThere(arguments, desk)
                let step = try await hum(try arguments.text("track"))
                guard let (track, place) = changed(by: step, desk) else { return ToolAnswer("The melody is gone already.", isError: true) }
                return ToolAnswer("""
                    Step \(step.id): the person hummed \(count(track.notes)), and \(track.name), \(track.instrumentName), plays them now\(place). There is nothing left to do unless they asked for another instrument or feel.
                    notes: [\(NoteList.write(track.notes, for: track.instrument, in: .infinity))]
                    """)
            case "vocals_record":
                try goThere(arguments, desk)
                let step = try await sing(try arguments.text("track"))
                guard let (track, place) = changed(by: step, desk), let vocal = track.vocal else { return ToolAnswer("The recording is gone already.", isError: true) }
                return ToolAnswer("Step \(step.id): the person sang, and \(track.name) plays it now\(place), as \(vocal.voice.rawValue)\(sung(vocal, in: desk.session)). There is nothing left to do unless they asked for another voice, which is vocals_set.")
            default:
                let seconds = try arguments.number("wait_seconds", in: 1...50) ?? 50
                guard let sentence = await nextSentence(seconds) else {
                    return ToolAnswer("Nobody has said anything yet. Call voice_next again to keep listening, unless the person wants to stop.")
                }
                return ToolAnswer("""
                    The person said: “\(sentence)”
                    It was spoken and turned into text, so a word may be wrong. Make the change right away, then call voice_next again.

                    \(run(ToolCall(tool: "session_get", arguments: "{}"), on: desk).text)
                    """)
            }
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
            case "section_add": return ToolAnswer(try sectionAdd(arguments, desk))
            case "section_set": return ToolAnswer(try sectionSet(arguments, desk))
            case "order_set": return ToolAnswer(try orderSet(arguments, desk))
            case "playback_set": return ToolAnswer(try playbackSet(arguments, desk))
            case "song_arrange": return ToolAnswer(try songArrange(arguments, desk))
            case "blocks_set": return ToolAnswer(try blocksSet(arguments, desk))
            case "version_set": return ToolAnswer(try versionSet(arguments, desk))
            case "stage_set": return ToolAnswer(try stageSet(arguments, desk))
            case "undo": return ToolAnswer(try undo(arguments, desk))
            case "hum_get": return ToolAnswer(try humGet(arguments, desk))
            case "reference_get": return try referenceGet(arguments, desk)
            case "vocals_set": return ToolAnswer(try vocalsSet(arguments, desk))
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
        let session = desk.session, scope = try scope(arguments, desk), form = scope.form, moment = desk.moment
        let only = try arguments.text("track").map { try find($0, in: scope.song) }
        let detail = try arguments.text("detail") ?? "summary", wantsNotes = detail == "notes" || only != nil

        var lines = ["“\(session.title)”, \(form.tempo.plain) BPM, \(moment.isPlaying ? "playing" : "paused"). \(shape(of: form, desk))"]
        if let back = desk.back, only == nil { lines.append("The person looks back at the song as it was after step \(session.steps.prefix(back).last?.id ?? 0), and that is what you read here. If you change something now, it goes on from there as a new version.") }
        if only == nil, let versions = versions(of: session) { lines.append(versions) }
        if form.sections.count > 1, only == nil { lines += ["Sections:"] + form.sections.map { "- \($0.name): \(contents(of: $0, form))" } }
        for section in scope.sections {
            let song = section.loop, place = form.sections.count > 1 ? " in “\(section.name)”" : ""
            if !song.chords.isEmpty { lines.append("Chords\(place): \(chords(of: song)).") }
            lines.append(song.tracks.isEmpty ? "There are no tracks yet." : "Tracks\(place):")
            for lane in Lane.allCases {
                guard let track = song.tracks[lane], only == nil || only == lane else { continue }
                lines.append("- \(track.name): \(describe(track, on: lane, in: section, desk).joined(separator: "; "))")
                if wantsNotes, track.instrument.playsNotes, track.hasContent { lines += written(track, in: song) }
                if wantsNotes, let clip = track.clip, let file = session.audio.first(where: { $0.id == clip.audio }) { lines.append("  \(describe(file))") }
            }
        }
        if !desk.missing.isEmpty { lines.append(String(missing(desk).dropFirst())) }
        if only == nil, let pointing = desk.pointing { lines.append("The person has chosen \(pointing) on the screen. That is what they mean by “this”, “it” or “here”.") }
        if only == nil, let reference = desk.reference { lines.append(mention(of: reference)) }
        if only == nil, !session.steps.isEmpty {
            // In a long session these would be most of what an agent has to read each time, and it is hardly ever about an old one.
            let steps = detail == "steps" ? session.steps[...] : session.steps.suffix(recent), left = session.steps.count - steps.count
            lines.append(left == 0 ? "Steps:" : "The last \(steps.count) of \(session.steps.count) steps (detail steps lists all of them):")
            lines += steps.map { "\($0.id). \($0.did)\($0.isOn ? "" : " (off)")" }
        }
        return lines.joined(separator: "\n")
    }

    /// How many steps an agent gets to see without asking for all of them.
    private static let recent = 24

    /// How a track sounds, and what it does in a section.
    @MainActor
    private static func describe(_ track: Track, on lane: Lane, in section: SongForm.Section, _ desk: any Desk) -> [String] {
        let session = desk.session, isLoop = desk.form.sections.count == 1
        var parts = [track.sound.map { "“\($0.name)”, which was made here" } ?? (track.instrument.playsNotes ? track.instrument.name : track.instrument == .vocals ? "a recorded voice" : "a sound file")]
        if let vocal = track.vocal { parts[0] += ", \(vocal.voice.rawValue)\(sung(vocal, in: session))" }
        if let clip = track.clip { parts.append(describe(clip, at: section.loop.tempo) + (desk.missing.contains(clip.audio) ? ", but the file is missing" : "")) }
        if track.instrument.playsNotes, track.hasContent || isLoop { parts.append(count(track.notes)) }
        if let vocal = track.vocal, vocal.shift != 0 { parts.append("\(vocal.shift.plain) semitones") }
        if track.instrument.hasPitch, let low = track.notes.map(\.pitch).min(), let high = track.notes.map(\.pitch).max() {
            parts.append("\(Pitch.name(low)) to \(Pitch.name(high))")
        }
        if !track.blocks.isEmpty, !track.isResting, track.hasContent { parts.append("plays \(stretches(of: track.blocks))") }
        if track.isResting { parts.append("rests here") } else if !track.hasContent, !isLoop { parts.append("has nothing to play here") }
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
        return parts
    }

    private static func chords(of song: Song) -> String { song.chords.map { "\($0.name) for \($0.beats.plain) beats" }.joined(separator: ", ") }

    /// The chords of a section, and who plays in it.
    private static func contents(of section: SongForm.Section, _ form: SongForm) -> String {
        let isUsual = form.sections.allSatisfy { $0.loop.length == Song.beats }, tracks = section.loop.tracks, turn = form.turn(of: section.id) ?? 0, heard = form.lanes(in: turn)
        let players = Lane.allCases.filter(heard.contains).compactMap { tracks[$0]?.name }, resting = Lane.allCases.compactMap { tracks[$0] }.filter { $0.isResting && $0.hasContent }.map(\.name)
        return [isUsual ? "" : "\(bars(section.loop.length)), beats 0 to \(section.loop.length.plain)", chords(of: section.loop), players.isEmpty ? "nothing plays yet" : join(players) + (players.count == 1 ? " plays" : " play"), resting.isEmpty ? "" : join(resting) + (resting.count == 1 ? " rests" : " rest")]
            .filter { !$0.isEmpty }.joined(separator: "; ")
    }

    @MainActor
    private static func humGet(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        guard let hum = desk.session.hum else { throw Refusal("Nobody has hummed anything in this song yet. Call hum_get with listen set to true when the person is ready to hum.") }
        var song = try scope(arguments, desk).song, middle = 70.0, instrument = Instrument.softLead, place = ", moved to where a lead plays"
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
        let scope = try scope(arguments, desk), song = scope.song
        let name = try arguments.require("name", arguments.text("name"))
        let (instrument, sound) = try arguments.require("instrument", player(arguments, desk))
        guard instrument != .vocals else { throw Refusal("Only the person can sing. Call vocals_record when they are ready. A voice from a sound file is added with audio_add.") }
        guard instrument != .audio else { throw Refusal("Sound files are added with audio_add.") }
        if let lane = lane(called: name, in: song) {
            throw Refusal("There is a track called \(song.tracks[lane]!.name) already. Change it with notes_write or track_update, or choose another name.")
        }
        guard let lane = sound.map(song.freeLane) ?? song.freeLane(for: instrument) else {
            throw Refusal("All \(Lane.count) tracks are in use: \(list(song)). Take one out with track_remove first, or change one with track_update and notes_write.")
        }
        let notes = try NoteList.read(arguments.list("notes") ?? [], for: instrument, repeatEvery: repeatEvery(arguments, in: scope), in: scope.length)
        guard !notes.isEmpty else { throw Refusal("notes is missing. A track without notes can't be heard.") }

        if let sound { try check(notes, on: sound) }

        var track = sound.map { Track(name: name, $0, notes: notes) } ?? Track(name: name, instrument: instrument, notes: notes)
        track.mix.level = try arguments.number("level", in: levels) ?? 0
        track.mix.pan = try arguments.number("pan", in: -1...1) ?? 0
        track.effects = try arguments.amounts("effects", Effect.self)
        let changes = scope.sections.enumerated().map { index, section in (index == 0 ? Change.add(lane, track) : .write(lane, notes, from: 0, to: section.loop.length)).within(section.id) }
        let step = desk.add(did: try arguments.text("caption") ?? "Added \(name)", changes)
        let effects = effects(of: track), elsewhere = scope.sections.count < scope.form.sections.count ? " It has nothing to play in the other sections yet." : ""
        return "Step \(step.id): added \(name), \(track.instrumentName), \(count(notes))\(scope.place)\(effects.isEmpty ? "" : ", with \(effects)").\(elsewhere)\(rest(after: notes, in: scope)) \(desk.whenHeard(in: scope.sections))"
    }

    @MainActor
    private static func trackUpdate(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let (lane, track) = try track(arguments, desk)
        var changes: [Change] = [], did: [String] = []
        if let (instrument, sound) = try player(arguments, desk) {
            guard track.instrument.playsNotes else { throw Refusal(track.instrument == .vocals ? "\(track.name) is a recorded voice. Change it with vocals_set." : "\(track.name) plays a sound file. Change it with audio_set.") }
            guard instrument.playsNotes, instrument.isKit == track.instrument.isKit, instrument.isPercussion == track.instrument.isPercussion else {
                throw Refusal("\(track.name) plays \(track.instrumentName), and its notes mean nothing to \(sound?.name ?? instrument.name). Add a new track with track_add, and take this one out if it is no longer needed.")
            }
            if let sound { try check(track.notes, on: sound) }
            changes.append(sound.map { .sound(lane, $0) } ?? .instrument(lane, instrument))
            did.append("now plays \(sound?.name ?? instrument.name)")
        }
        var timbre = track.timbre
        if let brightness = try arguments.number("brightness", in: -1...1) {
            timbre.brightness = brightness
            did.append("has brightness \(brightness.plain)")
        }
        for (name, path) in [("attack", \Timbre.attack), ("release", \Timbre.release)] {
            guard let seconds = try arguments.number(name, in: 0...5) else { continue }
            guard track.instrument.hasPitch else { throw Refusal("\(track.name) is \(track.instrument.playsNotes ? track.instrument.name : track.instrument == .vocals ? "a recorded voice" : "a sound file"), which has no \(name). Its brightness can be changed.") }
            timbre[keyPath: path] = seconds
            did.append("has \(name) set to \(seconds.plain) seconds")
        }
        if timbre != track.timbre { changes.append(.timbre(lane, timbre)) }
        guard !did.isEmpty else { throw Refusal("Say what to change: instrument, brightness, attack or release.") }

        let step = desk.add(did: try arguments.text("caption") ?? "\(track.name) \(did[0])", changes)
        return "Step \(step.id): \(track.name) \(did.joined(separator: ", and ")). \(desk.whenHeard())"
    }

    /// The instrument that an agent names: one of Helium's own, or a sound that was made here.
    @MainActor
    private static func player(_ arguments: Arguments, _ desk: any Desk) throws -> (Instrument, OwnSound?)? {
        guard let name = try arguments.text("instrument") else { return nil }
        if let own = Instrument.allCases.first(where: { Arguments.simple($0.name) == Arguments.simple(name) && !$0.isOwn }) { return (own, nil) }
        if let (sound, _) = try? sound(called: name, desk) { return (sound.instrument, sound) }
        let made = desk.sounds.all.map(\.name)
        throw Refusal("There is no instrument called \(name). Choose from: \(Instrument.played.map(\.name).joined(separator: ", ")). \(made.isEmpty ? "" : "They have also made \(join(made)). ")If none of them is what the person means, make it with sound_make.")
    }

    /// A kit that somebody made has only the drums that they gave it.
    private static func check(_ notes: [Note], on sound: OwnSound) throws {
        guard sound.kind == .kit else { return }
        let drums = sound.hits.compactMap(\.drum), missing = Set(notes.compactMap(\.drum)).subtracting(drums)
        guard missing.isEmpty else { throw Refusal("“\(sound.name)” has no \(join(missing.map(\.name).sorted())). It has \(join(drums.map(\.name))).") }
    }

    @MainActor
    private static func trackRemove(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let (lane, track) = try track(arguments, desk)
        let step = desk.add(did: try arguments.text("caption") ?? "Took out \(track.name)", [.remove(lane)])
        return "Step \(step.id): took out \(track.name). Left are \(list(desk.session.song)). \(desk.whenHeard())"
    }

    // MARK: - Notes

    @MainActor
    private static func chordsSet(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let scope = try scope(arguments, desk), song = scope.song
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
        let shortest = scope.sections.map(\.loop.length).min()!
        guard total <= shortest else { throw Refusal("These chords last \(total.plain) beats, and \(scope.form.isLoop ? "the loop" : "the section") has \(shortest.plain). Make it longer first, with section_set and bars \((total / Song.beatsPerBar).rounded(.up).plain), or use fewer chords.") }

        let names = chords.map(\.name).joined(separator: ", ")
        var changes = scope.each(.chords(chords)), player: Lane
        if let wanted = try arguments.text("track") {
            player = try find(wanted, in: song)
        } else if let lane = lane(called: "Chords", in: song) {
            player = lane
        } else {
            guard let free = song.freeLane(for: .polySynth) else {
                throw Refusal("All \(Lane.count) tracks are in use: \(list(song)). Name the track that should play the chords.")
            }
            player = free
            changes.append(Change.add(free, Track(name: "Chords", instrument: .polySynth)).within(scope.sections[0].id))
        }
        if let track = song.tracks[player], !track.instrument.hasPitch { throw Refusal("\(track.name) can't play chords.") }
        changes += scope.sections.map { Change.write(player, Chord.notes(chords, for: $0.loop.length), from: 0, to: $0.loop.length).within($0.id) }

        let step = desk.add(did: try arguments.text("caption") ?? names, changes)
        let others = Lane.allCases.filter { $0 != player }.compactMap { song.tracks[$0] }.filter { $0.instrument.hasPitch && $0.isPlaying }
        let warning = song.chords == chords || others.isEmpty ? "" : " \(join(others.map(\.name))) still \(others.count == 1 ? "has its" : "have their") old notes, so rewrite what no longer fits."
        let voicings = Set(chords.map(\.name)).count > 8 ? "" : " as " + chords.reduce(into: [String]()) { list, chord in
            let voicing = "\(chord.name) (\((chord.pitches ?? []).map(Pitch.name).joined(separator: " ")))"
            if !list.contains(voicing) { list.append(voicing) }
        }.joined(separator: ", ")
        let track = desk.session.song.tracks[player]!
        return "Step \(step.id): \(track.name), \(track.instrumentName), plays the chords\(scope.place)\(voicings). \(desk.whenHeard(in: scope.sections))\(warning)"
    }

    @MainActor
    private static func notesWrite(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let scope = try scope(arguments, desk), lane = try track(arguments, desk).0, track = scope.song.tracks[lane]!
        guard track.instrument != .audio else { throw Refusal("\(track.name) plays a sound file and has no notes. Change it with audio_set, or add another track with track_add.") }
        guard track.instrument.playsNotes else { throw Refusal("\(track.name) is a recorded voice and has no notes. To give the melody to an instrument, ask the person to hum it with hum_get.") }
        let length = scope.length, every = try repeatEvery(arguments, in: scope), from = try arguments.number("from", in: 0...length) ?? 0, to = try arguments.number("to", in: 0...length) ?? length
        var notes = try NoteList.read(arguments.list("notes") ?? [], for: track.instrument, repeatEvery: every, in: length)
        // What repeats goes round in the whole section, and this is the part of it that they want.
        if every != nil, from < to { notes.removeAll { $0.beat < from || $0.beat >= to } }
        let change: Change, did: String
        switch try arguments.text("mode") ?? "replace" {
        case "add":
            guard !notes.isEmpty else { throw Refusal("There are no notes to add.") }
            guard scope.sections.allSatisfy({ ($0.loop.tracks[lane]?.notes.count ?? 0) + notes.count <= NoteList.most(in: length) }) else { throw Refusal("\(track.name) would have more than \(NoteList.most(in: length)) notes.") }
            change = .write(lane, notes, from: 0, to: 0)
            did = "added \(count(notes)) to \(track.name)"
        case "replace":
            guard from < to else { throw Refusal("from should be less than to.") }
            guard notes.allSatisfy({ $0.beat >= from && $0.beat < to }) else { throw Refusal("Some notes start outside beats \(from.plain) to \(to.plain), which is the part you are replacing.") }
            if notes.isEmpty, from == 0, to == length { throw Refusal("notes is missing. To silence a track, use mix_set with mute, or track_remove. To leave it out of one section, use section_set with rest.") }
            change = .write(lane, notes, from: from, to: to)
            did = "\(track.name) has \(count(notes, "new note"))" + (to - from < length ? " from beat \(from.plain) to \(to.plain)" : "")
        default: throw Refusal("mode should be replace or add.")
        }
        let step = desk.add(did: try arguments.text("caption") ?? "New notes for \(track.name)", scope.each(change))
        let isWhole = try arguments.text("mode") != "add" && from == 0 && to == length, left = isWhole ? rest(after: notes, in: scope) : ""
        return "Step \(step.id): \(did)\(scope.place).\(left) \(desk.whenHeard(in: scope.sections))"
    }

    private static func repeatEvery(_ arguments: Arguments, in scope: Scope) throws -> Double? {
        try arguments.number("repeat_every", in: 0.25...scope.length)
    }

    /// Whoever writes four bars for a long section may not have noticed how long it is.
    private static func rest(after notes: [Note], in scope: Scope) -> String {
        guard scope.length > Song.beats, let last = notes.map(\.beat).max(), case let end = ((last / Song.beatsPerBar).rounded(.down) + 1) * Song.beatsPerBar, end <= scope.length / 2 else { return "" }
        return " It is silent from beat \(end.plain) to the end of the section, on beat \(scope.length.plain). If it should go on, pass repeat_every \(end.plain)."
    }

    // MARK: - Sound

    @MainActor
    private static func effectSet(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let (lane, track) = try track(arguments, desk)
        let effect = try arguments.require("effect", arguments.choice("effect", Effect.self))
        let amount = try arguments.require("amount", arguments.number("amount", in: 0...1))
        let did = amount == 0 ? "\(track.name) without \(effect.rawValue)" : "\(effect.rawValue.capitalized) on \(track.name)"
        let step = desk.add(did: try arguments.text("caption") ?? did, [.effect(lane, effect, amount)])
        return "Step \(step.id): \(effect.rawValue) on \(track.name) went from \(track.amount(of: effect).plain) to \(amount.plain). \(desk.whenHeard())"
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
        return "Step \(step.id): \(did.joined(separator: ", and ")). \(desk.whenHeard())\(silenced)"
    }

    @MainActor
    private static func tempoSet(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let tempo = try arguments.require("bpm", arguments.number("bpm", in: Song.tempos)), old = desk.session.song.tempo
        let step = desk.add(did: try arguments.text("caption") ?? "\(tempo.plain) beats per minute", [.tempo(tempo)])
        return "Step \(step.id): the tempo went from \(old.plain) to \(tempo.plain) BPM. \(desk.whenHeard())"
    }

    // MARK: - Voices

    /// The notes somebody sang, to know what goes with them.
    private static func sung(_ vocal: Vocal, in session: Session) -> String {
        guard let line = session.takes.first(where: { $0.id == vocal.take })?.line else { return "" }
        let tones = line.tones(in: session.song.harmony).filter { $0.beats.upperBound - $0.beats.lowerBound > 0.15 }
        guard !tones.isEmpty else { return "" }
        // Where it begins in its section, if that isn't the start of it.
        let start = session.form.sections.lazy.flatMap { $0.loop.tracks.values.flatMap(\.blocks) }.first { $0.vocal == vocal }.map { $0.start - $0.offset } ?? 0
        return ", sung " + tones.prefix(24).map { "\(Pitch.name($0.pitch)) at \((((($0.beats.lowerBound + line.start).truncatingRemainder(dividingBy: Song.beats) + start) * 4).rounded() / 4).plain)" }.joined(separator: ", ")
    }

    @MainActor
    private static func vocalsSet(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let scope = try scope(arguments, desk), song = scope.song, singers = Lane.allCases.filter { lane in scope.form.sections.contains { $0.loop.tracks[lane]?.vocal != nil } }
        guard let first = singers.first else { throw Refusal("Nobody has sung yet. Call vocals_record when the person is ready to sing.") }
        let lane = try arguments.text("track").map { try find($0, in: song) } ?? first
        // What somebody sang may be in another section.
        guard let section = (scope.sections + scope.form.sections).first(where: { $0.loop.tracks[lane]?.vocal != nil }), let track = section.loop.tracks[lane], var vocal = track.vocal else {
            throw Refusal("\(song.tracks[lane]?.name ?? "That") is not a recorded voice. Those are \(join(singers.map { song.tracks[$0]!.name })).")
        }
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
        let step = desk.add(did: try arguments.text("caption") ?? "\(track.name) \(caption)", scope.form.changes(on: lane, to: vocal, in: section.id))
        return "Step \(step.id): \(track.name) \(did.joined(separator: ", and ")). \(desk.whenHeard(in: [section]))"
    }

    // MARK: - Plug-ins

    @MainActor
    private static func plugInsFind(_ arguments: Arguments, _ desk: any Desk) async throws -> String {
        let words = try arguments.text("search")?.split(separator: " ").map { Arguments.simple(String($0)) } ?? []
        func isMeant(_ model: PlugIn.Model) -> Bool { words.allSatisfy { Arguments.simple(model.maker + model.name).contains($0) } }
        func list(_ models: [PlugIn.Model]) -> String {
            let makers = Dictionary(grouping: models, by: \.maker).sorted { ($0.key == "Apple" ? 1 : 0, $0.key.lowercased()) < ($1.key == "Apple" ? 1 : 0, $1.key.lowercased()) }
            return makers.map { "\($0.key): \($0.value.map(\.name).joined(separator: ", "))" }.joined(separator: "\n")
        }
        let found = desk.plugIns.filter(isMeant), instruments = desk.instruments.filter(isMeant)
        guard !found.isEmpty || !instruments.isEmpty else { throw Refusal(words.isEmpty ? "There are no plug-ins on this Mac." : "No plug-in on this Mac matches that. Leave out search to see all of them.") }
        var parts = found.isEmpty ? [] : ["\(found.count) of the \(desk.plugIns.count) effects on this Mac. Put one on a track with plugin_set.\n" + list(found)]
        if !instruments.isEmpty {
            parts.append("\(instruments.count) of the \(desk.instruments.count) instruments on this Mac. Use one as a source in sound_make.\n" + list(instruments))
            if instruments.count == 1, !words.isEmpty, let presets = try? await desk.presets(of: instruments[0]), !presets.isEmpty {
                parts.append("Presets of \(instruments[0].name): " + presets.prefix(200).joined(separator: ", ") + (presets.count > 200 ? " and \(presets.count - 200) more" : ""))
            }
        }
        return parts.joined(separator: "\n\n")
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
            return "Step \(step.id): took \(plugIn.name) off \(track.name). \(desk.whenHeard())"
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
        return "Step \(step.id): \(did)\(turned.isEmpty ? "" : ", with \(join(turned))"). \(desk.whenHeard())" + (isNew ? "\n\(readout(after.1))" : "")
    }

    private static func describe(_ knob: PlugIn.Knob, _ value: Double) -> String {
        let place = Int((value - knob.range.lowerBound).rounded())
        return knob.choices.indices.contains(place) ? knob.choices[place] : "\(value.plain)\(knob.unit.isEmpty ? "" : " \(knob.unit)")"
    }

    /// The one name that somebody can mean. An exact one wins.
    static func match(_ name: String, _ names: [String]) -> Int? {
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
    private static func stageSet(_ arguments: Arguments, _ desk: any Desk) throws -> String {
        let open = try arguments.text("track").map { try find($0, in: desk.session.song) }, view = try arguments.text("view") ?? open.map { _ in "studio" }
        let brightness = try arguments.number("brightness", in: 0.4...1.8), motion = try arguments.number("motion", in: 0...1.5), project = try arguments.flag("project")
        let look = try look(arguments, after: desk.look)
        guard [nil, "stage", "studio", "projector", "song", "sounds"].contains(view) else { throw Refusal("view should be stage, studio, projector, song or sounds.") }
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
        case "song":
            desk.showSong()
            done.append("They see the whole song now, from its start to its end.")
        case "sounds":
            desk.showSounds()
            done.append("They see the sounds you make together, and their packs.")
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
        if wanted == nil, let change = desk.loneSoundChange(isOn: !isOn) {
            desk.setSoundChange(isOn: isOn)
            return "\(isOn ? "Did it again" : "Took it back"): \(change.did). That was about a sound, so nothing in the song has changed.\(isOn || steps.isEmpty ? "" : " If they mean the song, call undo once more.")"
        }
        guard let step = wanted.map({ id in steps.first { $0.id == id } }) ?? (isOn ? steps.last { !$0.isOn } : steps.last { $0.isOn }) else {
            guard let last = steps.last else { throw Refusal("There is nothing to undo.") }
            if let wanted { throw Refusal("There is no step \(wanted). The steps go from 1 to \(last.id).") }
            throw Refusal(isOn ? "No step is off." : "Every step is off already.")
        }
        guard step.isOn != isOn else { return "Step \(step.id), \(step.did.quoted), is \(isOn ? "on" : "off") already." }
        // Whoever says “undo that” means all that came of their last request, and not a part of it.
        let all = wanted == nil ? desk.session.together(with: step) : [step]
        desk.setSteps(all.map(\.id), isOn: isOn)
        let what = all.count == 1 ? "Step \(step.id), \(step.did.quoted), is" : "Steps \(join(all.map { "\($0.id)" })), all that was done for \(step.said?.quoted ?? "one request"), are"
        // A sound that was changed for it goes back with it.
        let sound = desk.soundChange.flatMap { change in all.contains { $0.id == change.step } && desk.setSoundChange(isOn: isOn) ? " The sound itself is \(isOn ? "changed again" : "as it was"), too." : nil }
        return "\(what) \(isOn ? "back" : "off").\(sound ?? "") \(desk.whenHeard())"
    }

    // MARK: - Saying it

    private static let levels = -40.0...12.0

    private static func count(_ notes: [Note], _ word: String = "note") -> String { "\(notes.count) \(word)\(notes.count == 1 ? "" : "s")" }

    static func effects(of track: Track) -> String {
        Effect.allCases.filter { track.amount(of: $0) > 0 }.map { "\($0.rawValue) \(track.amount(of: $0).plain)" }.joined(separator: ", ")
    }

    // MARK: - Finding sections

    /// The sections that a call is about.
    struct Scope {
        let form: SongForm
        let sections: [SongForm.Section]

        /// Where the longest of them is over.
        var length: Double { sections.map(\.loop.length).max() ?? Song.beats }
        /// What plays in the first of them.
        var song: Song { sections[0].loop }
        /// The same change in each of them.
        func each(_ change: Change) -> [Change] { sections.map { change.within($0.id) } }
        /// Where something happens. A song that is a single loop has only one place.
        var place: String { form.sections.count == 1 ? "" : sections.count > 1 ? " in all sections" : " in “\(sections[0].name)”" }
    }

    /// The section they name, all of them, or the one that plays.
    @MainActor
    static func scope(_ arguments: Arguments, _ desk: any Desk) throws -> Scope {
        let form = desk.form
        guard let name = try arguments.text("section") else { return Scope(form: form, sections: [form.section(in: desk.turn)]) }
        if form.section(called: name) == nil, ["all", "every", "everywhere", "allsections"].contains(Arguments.simple(name)) { return Scope(form: form, sections: form.sections) }
        return Scope(form: form, sections: [try find(section: name, in: form)])
    }

    static func find(section name: String, in form: SongForm) throws -> SongForm.Section {
        if let section = form.section(called: name) { return section }
        throw Refusal(form.sections.count == 1
            ? "The song is a single loop so far, and has no section called \(name). Leave section out, or add one with section_add."
            : "There is no section called \(name). The sections are \(join(form.sections.map(\.name))).")
    }

    /// Goes to the section where the person is about to sing.
    @MainActor
    private static func goThere(_ arguments: Arguments, _ desk: any Desk) throws {
        guard let name = try arguments.text("section") else { return }
        let form = desk.form, section = try find(section: name, in: form)
        guard form.section(in: desk.turn).id != section.id, let turn = form.turn(of: section.id, from: desk.turn) else { return }
        desk.setLooping(true)
        desk.go(to: turn)
    }

    // MARK: - Finding tracks

    /// The track that a step is about, and in which section.
    @MainActor
    private static func changed(by step: Step, _ desk: any Desk) -> (track: Track, place: String)? {
        let form = desk.form
        guard let change = step.changes.last(where: { $0.lane != nil }), let lane = change.lane, let section = form[change.section ?? SongForm.first], let track = section.loop.tracks[lane] else { return nil }
        return (track, form.sections.count > 1 ? " in “\(section.name)”" : "")
    }

    @MainActor
    static func track(_ arguments: Arguments, _ desk: any Desk) throws -> (Lane, Track) {
        let song = desk.session.song, lane = try find(arguments.require("track", arguments.text("track")), in: song)
        return (lane, song.tracks[lane]!)
    }

    static func find(_ name: String, in song: Song) throws -> Lane {
        if let lane = lane(called: name, in: song) { return lane }
        // “The piano” is clear enough when there is only one.
        let wanted = Arguments.simple(name), close = song.tracks.filter {
            let names = [$1.name, $1.instrumentName].map(Arguments.simple)
            return names.contains { $0.contains(wanted) || wanted.contains($0) }
        }
        if close.count == 1 { return close.first!.key }
        throw Refusal(song.tracks.isEmpty ? "There are no tracks yet. Add one with track_add." : "There is no track called \(name). The tracks are \(list(song)).")
    }

    private static func lane(called name: String, in song: Song) -> Lane? {
        Lane.allCases.first { lane in song.tracks[lane].map { Arguments.simple($0.name) == Arguments.simple(name) } == true }
    }

    static func list(_ song: Song) -> String {
        song.tracks.isEmpty ? "no tracks" : join(Lane.allCases.compactMap { song.tracks[$0]?.name })
    }

    static func join(_ names: [String]) -> String {
        names.count < 2 ? names.joined() : names.dropLast().joined(separator: ", ") + " and " + names.last!
    }
}
