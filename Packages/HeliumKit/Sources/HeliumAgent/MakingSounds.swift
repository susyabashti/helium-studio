import Foundation
import HeliumSong

/// What a sound is like when it is played on its own.
public struct Taste: Sendable {
    /// One for each hit of a kit, and one for everything else.
    public var portraits: [Portrait]
    /// For an agent to listen to.
    public var recording: Recording

    public init(portraits: [Portrait], recording: Recording) { (self.portraits, self.recording) = (portraits, recording) }
}

/// Sounds that an agent makes from nothing, together with the person. They use them like instruments, and keep the good ones in packs.
extension Tools {
    // MARK: - Making

    @MainActor
    static func soundMake(_ arguments: Arguments, _ desk: any Desk) async throws -> ToolAnswer {
        let wanted = try arguments.list("sounds") ?? []
        guard !wanted.isEmpty else { throw Refusal("sounds is missing. It is a list of one to \(Sounds.mostIdeas) sounds, each with a name and a recipe.") }
        guard wanted.count <= Sounds.mostIdeas else { throw Refusal("Make \(Sounds.mostIdeas) sounds at most, or nobody can compare them.") }
        var made: [OwnSound] = [], notes: [String] = []
        for wanted in wanted {
            let found = try await gather(wanted, desk)
            made.append(try read(found.recipe, desk, files: found.files))
            notes += found.lines
        }
        let target = try arguments.text("track").map { try find($0, in: desk.session.song) }
        if let target, let track = desk.session.song.tracks[target] { try check(made[0], for: track) }

        let before = desk.sounds, sounds = desk.sounds.offer(made)
        let change = desk.remember("Made \(join(sounds.map { "“\($0.name)”" }))", since: before)
        var answer = try await listen(to: sounds, desk), text: [String]
        if let target, let track = desk.session.song.tracks[target] {
            let step = desk.add(did: try arguments.text("caption") ?? "\(track.name) plays \(sounds[0].name)", [.sound(target, sounds[0])])
            for index in desk.soundChanges.indices where desk.soundChanges[index].id == change { desk.soundChanges[index].step = step.id }
            text = ["Step \(step.id): \(track.name) plays “\(sounds[0].name)” now. \(desk.whenHeard())"]
        } else if try arguments.flag("play") != false {
            desk.audition(sounds)
            text = [sounds.count == 1 ? "Made “\(sounds[0].name)”. They hear it now." : "Made \(join(sounds.map { "“\($0.name)”" })). They hear them now, one after the other. The names stay on the screen in this order, until one of them plays in the song, so “the second one” is the second of these."]
        } else {
            text = ["Made \(join(sounds.map { "“\($0.name)”" })). They haven't heard \(sounds.count == 1 ? "it" : "them") yet."]
        }
        text += notes + [answer.text, "Is it what they asked for? If not, change the recipe and call sound_make again before you answer them. If it is, they can use it with track_add or track_update by its name, and sound_set with keep puts it into their pack."]
        answer.text = text.joined(separator: "\n")
        return answer
    }

    /// One sound as an agent writes it.
    @MainActor
    private static func read(_ wanted: JSON, _ desk: any Desk, files: [Audio]) throws -> OwnSound {
        guard let name = wanted["name"]?.text?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { throw Refusal("Each sound needs a name that says what it sounds like, such as “Desert horn”.") }
        let like = try wanted["like"]?.text.map { try sound(called: $0, desk).sound }
        func recipe(_ value: JSON, _ place: String) throws -> Design {
            let data = if case .text(let text) = value { Data(text.utf8) } else { try JSONEncoder().encode(value) }
            do { return try JSONDecoder().decode(Design.self, from: data) } catch let mistake as DesignMistake { throw Refusal("\(place): \(mistake.description)") } catch {
                throw Refusal("\(place): the recipe should be an object such as {\"layers\":[{\"source\":\"saw\"}],\"finish\":{\"space\":0.3}}.")
            }
        }

        var kind = like?.kind ?? .notes
        if let text = wanted["kind"]?.text {
            guard let known = OwnSound.Kind(rawValue: text.lowercased()) else { throw Refusal("“\(name)”: kind should be notes, hit or kit.") }
            kind = known
        }
        var hits = like?.played ?? []
        if let list = wanted["hits"]?.list {
            kind = .kit
            hits = try list.map { entry in
                guard let text = entry["drum"]?.text, let drum = NoteList.drum(text)?.1 else { throw Refusal("“\(name)”: each hit needs a drum that plays it: \(Drum.allCases.map(\.name).joined(separator: ", ")).") }
                let hit = entry["name"]?.text ?? drum.name
                guard let value = entry["recipe"] else { throw Refusal("“\(hit)” in “\(name)” has no recipe.") }
                return OwnSound.Hit(name: hit, drum: drum, try recipe(value, "“\(hit)” in “\(name)”"))
            }
            guard Set(hits.map(\.drum)).count == hits.count else { throw Refusal("“\(name)”: two hits have the same drum.") }
        } else if let value = wanted["recipe"] {
            guard kind != .kit else { throw Refusal("“\(name)”: a kit has hits, each with a drum and a recipe, and no recipe of its own.") }
            hits = [OwnSound.Hit(try recipe(value, "“\(name)”"))]
        }
        guard !hits.isEmpty, kind != .kit || hits.allSatisfy({ $0.drum != nil }) else { throw Refusal("“\(name)” has no \(kind == .kit ? "hits" : "recipe").") }
        guard kind == .kit || like?.kind != .kit || wanted["recipe"] != nil else { throw Refusal("“\(name)” is made from a kit, so it is one too.") }

        // A recording sounds best at the note that was played.
        let played = kind == .notes ? hits[0].design.snippets.compactMap(\.note).sorted() : []
        var home = like?.home ?? (played.isEmpty ? 60 : min(max(Int(played[played.count / 2].rounded()), 12), 108))
        if let text = wanted["note"]?.text {
            guard let pitch = Pitch.parse(text), (12...108).contains(pitch) else { throw Refusal("“\(name)”: note should be the note it is made for, such as E2 or C4.") }
            home = pitch
        }
        var made = OwnSound(name: name, about: wanted["about"]?.text ?? like?.about ?? "", kind: kind, home: home, hits)
        made.parent = like?.id
        let names = made.fileNames
        made.files = (files + (like?.files ?? []).filter { old in !files.contains { $0.id == old.id } }).filter { names.contains($0.fileName) }
        return made
    }

    /// A sound by its name, or by the track that plays it. With the tracks of the open song that play it.
    @MainActor
    static func sound(called name: String, _ desk: any Desk) throws -> (sound: OwnSound, lanes: [Lane]) {
        let song = desk.session.song, played = Lane.allCases.first { Arguments.simple(song.tracks[$0]?.name ?? "") == Arguments.simple(name) && song.tracks[$0]?.sound != nil }
        let found = desk.sounds.find(name) ?? played.flatMap { song.tracks[$0]?.sound } ?? song.tracks.values.lazy.compactMap(\.sound).first { Arguments.simple($0.name) == Arguments.simple(name) }
        guard let found else {
            let names = desk.sounds.all.map(\.name)
            throw Refusal("There is no sound called \(name). \(names.isEmpty ? "Nobody has made one yet. Make one with sound_make." : "There are \(join(names)).")")
        }
        // What the track plays now may be a newer version than the one that somebody keeps.
        let sound = desk.sounds[found.id] ?? found
        return (sound, Lane.allCases.filter { song.tracks[$0]?.sound?.id == sound.id })
    }

    /// Notes for a kit mean nothing to a melody.
    static func check(_ sound: OwnSound, for track: Track) throws {
        guard track.instrument.playsNotes else { throw Refusal(track.instrument == .vocals ? "\(track.name) is a recorded voice. Change it with vocals_set." : "\(track.name) plays a sound file. Change it with audio_set.") }
        guard sound.instrument.isKit == track.instrument.isKit else {
            throw Refusal("\(track.name) plays \(track.instrumentName), and its notes mean nothing to \(sound.name). Add a new track with track_add, and take this one out if it is no longer needed.")
        }
    }

    // MARK: - Listening

    /// What there is to say about some sounds, and all of them one after another for an agent with ears.
    @MainActor
    private static func listen(to sounds: [OwnSound], _ desk: any Desk) async throws -> ToolAnswer {
        var lines: [String] = [], samples: [Int16] = [], rate = 24_000
        let recording = desk.reference?.recording, goal: Portrait? = if let recording { await desk.portray(recording) } else { nil }
        for sound in sounds {
            guard let taste = await desk.taste(sound) else { continue }
            if !samples.isEmpty { samples += [Int16](repeating: 0, count: taste.recording.rate * 6 / 10) }
            let from = Double(samples.count) / Double(taste.recording.rate)
            (samples, rate) = (samples + taste.recording.samples, taste.recording.rate)
            let place = sounds.count > 1 ? " (from second \(from.short))" : ""
            if sound.kind == .kit {
                lines.append("“\(sound.name)”\(place):")
                for (hit, portrait) in zip(sound.hits, taste.portraits) { lines.append("- \(hit.drum?.name ?? hit.name), “\(hit.name)”: \(describe(portrait))") }
            } else if let portrait = taste.portraits.first {
                lines.append("“\(sound.name)”\(place): \(describe(portrait))\(goal.map { compare(portrait, with: $0) } ?? "")")
            }
        }
        var answer = ToolAnswer(lines.isEmpty ? "" : "Helium listened. " + lines.joined(separator: "\n"))
        guard !samples.isEmpty else { return answer }
        let place = FileManager.default.temporaryDirectory.appending(path: "Helium-\(UUID().uuidString).wav")
        try Recording(samples: samples, rate: rate).file.write(to: place)
        answer.sound = place
        answer.text += "\nThe sound itself comes with this answer. If you can hear it, trust your ears more than these words. If you can't, go by the words and by what the person says."
        return answer
    }

    /// A sound in everyday words, and with the numbers that a recipe needs.
    static func describe(_ portrait: Portrait) -> String {
        let loud = zip(portrait.shape, portrait.brightness).filter { $0.0 > 0.15 }, count = loud.count
        guard count > 0 else { return "Nothing can be heard. Check shape, level and cutoff." }
        func bright(_ part: some Collection<(Float, Float)>) -> Double { Double(part.reduce(0) { $0 + $1.0 * $1.1 } / max(part.reduce(0) { $0 + $1.0 }, 1e-6)) }
        let all = bright(loud), start = bright(loud.prefix(max(count / 5, 1))), end = bright(loud.suffix(max(count / 5, 1)))
        let hertz = 45 * pow(2, all * 8.5), colour = switch hertz {
        case ..<180: "a deep rumble"
        case ..<380: "dark"
        case ..<800: "warm"
        case ..<1700: "bright"
        case ..<3600: "very bright, close to sharp"
        default: "a thin hiss"
        }
        var parts = [colour + ", around \(Int((hertz / 10).rounded()) * 10) Hz"]
        parts.append(portrait.attack < 0.025 ? "starts with a hit" : portrait.attack < 0.12 ? "starts quickly" : "takes \(portrait.attack.short) seconds to arrive")
        if abs(end - start) > 0.07 { parts.append("gets \(end > start ? "brighter" : "darker") on the way") }
        parts.append(portrait.isHeld ? "goes on for as long as it is held" : "is over after \(portrait.seconds.short) seconds")
        parts.append(portrait.width < 0.05 ? "sits in the middle" : portrait.width < 0.22 ? "is a little wide" : "is wide")
        let low = portrait.octaves.prefix(2).max() ?? -90
        if low > -8 { parts.append("has a lot below 180 Hz") } else if low < -25 { parts.append("has nothing below 180 Hz, so something else has to be the bottom") }
        return parts.joined(separator: "; ") + "."
    }

    /// Where it is unlike a recording that they gave along, octave by octave.
    private static func compare(_ portrait: Portrait, with goal: Portrait) -> String {
        let ways = zip(portrait.octaves, goal.octaves).enumerated().compactMap { index, pair -> String? in
            let (mine, wanted) = pair, off = max(mine, -45) - max(wanted, -45)
            guard abs(off) >= 5, max(mine, wanted) > -30 else { return nil }
            let from = 45 << index
            return "\(Int(abs(off).rounded())) dB \(off > 0 ? "more" : "less") from \(from) to \(from * 2) Hz"
        }
        return ways.isEmpty ? " Its balance of low and high is close to that of the recording they gave you." : " Against the recording they gave you, all of it together, it has \(ways.joined(separator: ", "))."
    }

    // MARK: - Reading and changing

    @MainActor
    static func soundsGet(_ arguments: Arguments, _ desk: any Desk) async throws -> ToolAnswer {
        if let name = try arguments.text("sound") {
            let (sound, lanes) = try sound(called: name, desk)
            var answer = try await listen(to: [sound], desk)
            if try arguments.flag("play") == true { desk.audition([sound]) }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            func write(_ design: Design) throws -> String { String(decoding: try encoder.encode(design), as: UTF8.self) }
            let recipe = sound.kind == .kit
                ? try "hits: [" + sound.played.map { "{\"drum\":\"\($0.drum?.name ?? "kick")\",\"name\":\"\($0.name)\",\"recipe\":\(try write($0.design))}" }.joined(separator: ",") + "]"
                : try "recipe: \(write(sound.played[0].design))"
            let credits = sound.files.map { "“\($0.name)”\($0.source.map { " from \($0)" } ?? "")\($0.credit.map { ", \($0)" } ?? "")" }
            answer.text = [line(sound, lanes, desk), answer.text, dials(of: sound), credits.isEmpty ? "" : "Made with \(join(credits)).", recipe].filter { !$0.isEmpty }.joined(separator: "\n")
            return answer
        }
        if let search = try arguments.text("search") {
            let words = search.lowercased().split(separator: " ")
            let found = desk.sounds.ideas.map { ($0, "") } + desk.sounds.packs.flatMap { pack in pack.sounds.map { ($0, pack.name) } }
            let hits = found.filter { sound, pack in words.allSatisfy { "\(sound.name) \(sound.about) \(pack)".lowercased().contains($0) } }.map(\.0)
            guard !hits.isEmpty else { return ToolAnswer("No sound of theirs has “\(search)” in it.") }
            return ToolAnswer((hits.prefix(40).map { "- " + line($0, [], desk) } + (hits.count > 40 ? ["and \(hits.count - 40) more."] : [])).joined(separator: "\n"))
        }
        let sounds = desk.sounds, song = desk.session.song
        func tracks(_ sound: OwnSound) -> [Lane] { Lane.allCases.filter { song.tracks[$0]?.sound?.id == sound.id } }
        var lines: [String] = []
        if !sounds.ideas.isEmpty { lines += ["Just made, and not kept yet:"] + sounds.ideas.map { "- " + line($0, tracks($0), desk) } }
        for pack in sounds.packs {
            guard pack.sounds.count <= 40 else {
                lines.append(summary(of: pack))
                continue
            }
            lines += ["Pack “\(pack.name)”\(pack.sounds.isEmpty ? ", which is empty" : ""):"] + pack.sounds.map { "- " + line($0, tracks($0), desk) }
        }
        let others = Lane.allCases.compactMap { lane in song.tracks[lane]?.sound.flatMap { sound in sounds.all.contains { $0.id == sound.id } ? nil : (lane, sound) } }
        let passed = sounds.passed
        if !passed.isEmpty { lines.append("Made before and not kept, but still there under their names: \(join(passed.prefix(12).map { "“\($0.name)”" })).") }
        if !others.isEmpty { lines += ["Only in this song:"] + others.map { "- " + line($0.1, [$0.0], desk) } }
        return ToolAnswer(lines.isEmpty ? "Nobody has made a sound yet. Make one with sound_make." : lines.joined(separator: "\n"))
    }

    /// What there is in a pack that is too large to list.
    private static func summary(of pack: Pack) -> String {
        let kinds = Dictionary(grouping: pack.sounds.filter { $0.kind != .kit }) { $0.about.hasPrefix("A loop") ? "Loops" : $0.about.isEmpty ? "Others" : $0.about }.sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }
        let some = kinds.prefix(14).map { "\($0.key) (\($0.value.count), such as “\($0.value[0].name)”)" }
        return "Pack “\(pack.name)” with \(pack.sounds.count) sounds: \(some.joined(separator: ", "))\(kinds.count > 14 ? " and more" : ""). Find them with search."
    }

    @MainActor
    static func packAdd(_ arguments: Arguments, _ desk: any Desk) async throws -> String {
        let place = try place(of: arguments.require("file", arguments.text("file")))
        let (pack, left) = try await desk.addPack(place, named: try arguments.text("name"), credit: try arguments.text("credit"))
        let kit = pack.sounds.first { $0.kind == .kit }
        return summary(of: pack) + (kit.map { " “\($0.name)” is a kit with \(join($0.hits.compactMap { $0.drum?.name }))." } ?? "") + (left > 0 ? " \(left) files were left out, because they are longer than \(Int(Snippet.longest)) seconds, or Helium can't read them, or there were too many." : "")
            + " They can hear any of them with sounds_get and play."
    }

    @MainActor
    private static func line(_ sound: OwnSound, _ lanes: [Lane], _ desk: any Desk) -> String {
        let kind = switch sound.kind {
        case .notes: "plays notes, best around \(Pitch.name(sound.home))"
        case .hit: "a single hit, at \(Pitch.name(sound.home)) as it was made"
        case .kit: "a kit with \(join(sound.hits.compactMap { $0.drum?.name }))"
        }
        let players = lanes.compactMap { desk.session.song.tracks[$0]?.name }
        return "“\(sound.name)”: \(sound.about.isEmpty ? "" : sound.about + "; ")\(kind)\(players.isEmpty ? "" : "; played by \(join(players))")"
    }

    private static func dials(of sound: OwnSound) -> String {
        "Dials, from -1 to 1: " + Dial.allCases.map { dial in "\(dial.rawValue) \((sound.dials[dial] ?? 0).plain) (\(dial.ends.low) to \(dial.ends.high))" }.joined(separator: ", ") + ". The recipe below has them in it already."
    }

    @MainActor
    static func soundSet(_ arguments: Arguments, _ desk: any Desk) async throws -> ToolAnswer {
        let name = try arguments.require("sound", arguments.text("sound")), (old, lanes) = try sound(called: name, desk), before = desk.sounds
        var did: [String] = [], now = old
        let dials = try arguments.settings("dials")
        if !dials.isEmpty {
            var turned = old.dials, words: [String] = [], start: String?
            for (name, value) in dials.sorted(by: { $0.key < $1.key }) {
                guard let dial = Dial.allCases.first(where: { $0.rawValue == Arguments.simple(name) }) else { throw Refusal("There is no dial called \(name). The dials are \(join(Dial.allCases.map(\.rawValue))).") }
                guard let way = value.number, (-1...1).contains(way) else { throw Refusal("\(dial.rawValue) should be a number from -1, \(dial.ends.low), to 1, \(dial.ends.high).") }
                let before = turned[dial] ?? 0, reach = old.reach(of: dial)
                if reach.lowerBound == reach.upperBound || (way > before ? before >= reach.upperBound : before <= reach.lowerBound), way != before { throw Refusal("\(dial.rawValue) changes nothing more in that direction for “\(old.name)”. Change its recipe with sound_make and like.") }
                turned[dial] = way == 0 ? nil : way
                if way != before, dial == .start {
                    start = "starts \(way > before ? "harder" : "softer")"
                } else if way != before {
                    words.append(way > before ? dial.ends.high : dial.ends.low)
                }
            }
            if turned != old.dials {
                now = old.next { $0.dials = turned }
                did.append([words.isEmpty ? nil : "is \(join(words))", start].compactMap(\.self).joined(separator: words.count > 1 ? ", and " : " and ") + " now")
            }
        }
        if let other = try arguments.text("name") {
            now.name = other
            did.append("is called “\(other)” now")
        }
        if let about = try arguments.text("about") {
            now.about = about
            did.append("has a new line about it")
        }
        // It came along with the song, or others have taken its place.
        if !desk.sounds.all.contains(where: { $0.id == old.id }), now != old || arguments.has("keep") && desk.sounds[old.id] == nil { desk.sounds.offer([old]) }
        if now != old { desk.sounds.replace(old.id, with: now) }
        now = desk.sounds[now.id] ?? now

        var step: Step?
        if now != old, !lanes.isEmpty { step = desk.add(did: try arguments.text("caption") ?? "\(now.name) \(did[0])", lanes.map { .sound($0, now) }) }
        if arguments.has("keep") {
            let packs = desk.sounds.packs
            if let wanted = try? arguments.text("keep"), !["true", "false"].contains(wanted.lowercased()) {
                let pack = packs.first { Arguments.simple($0.name) == Arguments.simple(wanted) }?.id ?? desk.sounds.addPack(wanted)
                desk.sounds.keep(now.id, in: pack)
            } else if try arguments.flag("keep") == true { desk.sounds.keep(now.id) }
            if let pack = desk.sounds.pack(of: now.id) { did.append("is in the pack “\(pack.name)”") }
        }
        if try arguments.flag("remove") == true {
            desk.sounds.remove(now.id)
            did.append("is gone from their sounds\(lanes.isEmpty ? "" : ", and the song keeps its copy")")
        }
        if !did.isEmpty, desk.sounds != before { desk.remember("“\(now.name)” \(join(did))", since: before, for: step?.id) }
        let isPlayed = try arguments.flag("play") ?? (!dials.isEmpty && lanes.isEmpty)
        guard !did.isEmpty || isPlayed else { throw Refusal("Say what to change: dials, name, about, keep, remove or play.") }
        if isPlayed { desk.audition([now]) }
        var answer = dials.isEmpty ? ToolAnswer("") : try await listen(to: [now], desk)
        let said = [step.map { "Step \($0.id):" }, did.isEmpty ? nil : "“\(now.name)” \(join(did)).", isPlayed ? "They hear it now." : nil, step.map { _ in desk.whenHeard() }].compactMap(\.self).joined(separator: " ")
        answer.text = [said, answer.text].filter { !$0.isEmpty }.joined(separator: "\n")
        return answer
    }

    // MARK: - What agents get to read

    static let makingSounds = """
        Makes one to three sounds from nothing, as recipes that Helium turns into real audio at once, so no song is held back by the \
        instruments there are: a whole brass section, a drum nobody has built, an impact, a riser, an instrument from far away, a voice, \
        a machine. The person hears them right away, and you get to hear them too, with what Helium measured. Use it whenever no \
        instrument is what they mean, and make three clearly different ones when they aren't sure. They never see the recipe, so talk \
        about what there is to hear.

        A recipe has layers that sound together and a finish that all go through. Everything that can move takes a number, points \
        [[seconds,value],…] or a wobble {"from":200,"to":3000,"rate":4}. Think of what really vibrates, and what its player does:
        - Build in two to five layers, each with one job: the body, the bottom an octave below, the edge at the start, the air.
        - Alive means many and uneven: players 5 to 9, detune 8 to 18, loose 0.6 to 1, and vibrato that comes late. One player, \
        loose 0 and width 0 is a machine, or a solo.
        - Every real sound opens. Let shape rise over 0.05 to 0.15 s, cutoff follow it from 300 to 1500 or more, and pitch begin 0.3 below \
        for 0.08 s. A sound that stands still is an organ.
        - peaks are the body of an instrument or a mouth. Brass: [420,4,1],[1250,3,0.8]. A sung aah: [700,14,0.5],[1120,11,0.4],[2600,9,0.35].
        - Epic means low octaves stacked, wide, with drive 0.15 to 0.35 and space 0.4 to 0.6 with space_time 3 to 4.5, not more treble.
        - A big drum: a sine with hertz 45 whose pitch falls [[0,19],[0.03,7],[0.13,0]] and shape [[0,1],[0.2,0.5],[1.1,0]], a body \
        with the partials of a skin (1, 1.59, 2.14, 2.65, 2.92), and 20 ms of noise for the stick. Tune it to the key.
        - Plucked: string, 12 ms of noise, and peaks for the wood. Metal and bells: body with partials that don't fit, such as 0.5, 1, 1.19, \
        1.5, 2, 2.66. Blown: few harmonics, and band noise that follows the note. A riser: noise and saws whose cutoff and pitch climb for \
        4 s, kind hit, begun early enough to end on the beat.
        - For more truth, layer an instrument that people recorded, such as trumpet with players 5, under or over what you made. Layers \
        only become one sound if they move together, with the same shape, cutoff and pitch at the start, and if their colours overlap. A \
        bright one over a dark one with nothing in between is heard as two.
        - A source can also be a sound file: {"file":"https://…/oud-D3.wav","credit":"who, license"}, a path on this Mac, or \
        {"file":"recording","from":12.1,"to":12.9} for a piece of what they dropped. Helium finds its note. Add "loop":true if it should \
        go on for as long as it is held, and give a list of files for more keys. From the web, take only what everybody may use.
        - Or an instrument plug-in on this Mac: {"plugin":"Name","preset":"Name"}. plugins_find lists both. DLSMusicDevice has none, but \
        "program" 0 to 127, the usual instruments of MIDI.
        - In time with the song, a wobble's rate is bpm / 60 for each beat.

        An epic brass section:
        {"layers":[{"source":"saw","players":7,"detune":16,"loose":0.8,"width":0.9,"filter":"steep","cutoff":[[0,300],[0.15,1100],[0.9,1900]],\
        "shape":[[0,0],[0.09,0.8],[0.7,1]],"pitch":[[0,-0.35],[0.09,0]],"vibrato":0.07,"vibrato_delay":0.8,"peaks":[[420,4,1],[1250,3,0.8]],"drive":0.15},\
        {"source":"saw","octave":-1,"players":5,"width":0.8,"cutoff":[[0,250],[0.12,1000]],"shape":[[0,0],[0.08,1]],"drive":0.3,"level":-8},\
        {"source":"trumpet","players":5,"detune":13,"loose":0.8,"width":0.9,"cutoff":[[0,900],[0.15,3800],[0.9,6000]],"shape":[[0,0],[0.09,0.8],[0.7,1]],\
        "peaks":[[350,5,1.2]],"level":-3}],"finish":{"space":0.45,"space_time":3.2,"squeeze":0.2}}
        """

    /// The shape of what `sound_make` takes, with everything that a recipe can have.
    static let soundsSchema = #"{"type":"array","minItems":1,"maxItems":\#(Sounds.mostIdeas),"items":{"type":"object","properties":{"name":{"type":"string","description":"What to call it, in words that say how it sounds, such as Desert horn."},"about":{"type":"string","description":"One line about it in everyday words, for the person."},"kind":{"type":"string","enum":["notes","hit","kit"],"description":"notes is played higher and lower, and is the default. hit is one event that always plays to its end, such as an impact or a riser. kit has hits instead of a recipe."},"note":{"type":"string","description":"The note it is made for, such as E2 for something low. C4 if you leave it out."},"recipe":\#(recipe),"hits":{"type":"array","description":"Only for a kit: what each drum sounds like.","items":{"type":"object","properties":{"drum":{"type":"string","enum":[\#(Drum.allCases.map { "\"\($0.name)\"" }.joined(separator: ","))]},"name":{"type":"string"},"recipe":{"type":"object","description":"Like the recipe of a sound."}},"required":["drum","recipe"]}},"like":{"type":"string","description":"A sound that it is another version of. What you leave out stays as it is there. A recipe replaces the whole recipe, so get the old one with sounds_get first."}},"required":["name"]}}"#

    private static let recipe: String = {
        func property(_ name: String, _ moves: Bool, _ about: String) -> String { "\"\(name)\":{\(moves ? "" : "\"type\":\"number\",")\"description\":\"\(about)\"}" }
        let knobs = Design.Knob.allCases.map { property($0.rawValue, $0.moves, $0.about) }, finish = Design.Finish.allCases.map { property($0.rawValue, $0.moves, $0.about) }
        let sources = Design.Source.all.map(\.name).joined(separator: ", "), filters = Design.Filter.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ",")
        let layer = [
            #""source":{"description":"What vibrates: \#(sources). string is plucked, body is anything hard that rings, and the names from piano on are instruments that people recorded. Or a sound file: {file, from, to, note, loop, credit}, or a list of them for different keys. Or an instrument plug-in: {plugin, preset, program, parameters}."}"#,
            #""harmonics":{"type":"array","items":{"type":"number"},"description":"Instead of the source's own wave: how strong each harmonic is, from the note up, such as [1,0.5,0.3]."}"#,
            #""partials":{"type":"array","description":"For body: [multiple of the note, strength 0 to 1, seconds it rings] for each."}"#,
            #""filter":{"type":"string","enum":[\#(filters)],"description":"low lets the lows through and is the default with a cutoff, steep does it more strictly, high lets the highs through, band only what is around the cutoff."}"#,
            #""peaks":{"type":"array","description":"Up to 8 times [hertz, decibels, octaves wide]: what the body of the instrument makes louder or quieter."}"#,
        ] + knobs
        return #"{"type":"object","properties":{"layers":{"type":"array","maxItems":\#(Design.mostLayers),"items":{"type":"object","properties":{\#(layer.joined(separator: ","))},"required":["source"]}},"finish":{"type":"object","description":"What the whole sound goes through.","properties":{\#(finish.joined(separator: ","))}},"release":{"type":"number","description":"Seconds a note takes to die away after it ends. It fits the space if you leave it out."}},"required":["layers"]}"#
    }()

    static let dialsSchema = #"{"type":"object","description":"Where the dials stand, from -1 to 1, with 0 as it was made. 0.3 more or less is a clear step.","properties":{\#(Dial.allCases.map { "\"\($0.rawValue)\":{\"type\":\"number\",\"description\":\"-1 \($0.ends.low), 1 \($0.ends.high)\"}" }.joined(separator: ","))}}"#
}

private extension Design.Knob {
    /// For an agent that writes a recipe.
    var about: String {
        switch self {
        case .octave: "Octaves above or below the note."
        case .semitones: "Semitones above or below the note."
        case .hertz: "It always sounds at this pitch, whatever the note is. For drums."
        case .level: "Decibels, against the other layers."
        case .pan: "-1 left to 1 right."
        case .players: "How many play it at once, 1 to 16."
        case .detune: "How far apart they are, in cents. 10 is the default."
        case .loose: "How little they play like one machine, 0 to 1."
        case .width: "How far apart they sit, 0 to 1."
        case .color: "noise: 0 white, 1 pink, 2 a rumble. string: how bright, 0 to 1."
        case .ring: "string: seconds until it has died away."
        case .shape: "Loudness over time, 0 to 1. It is held if the last point is above 0, and over if that is 0. Moves."
        case .pitch: "Semitones away from the note over time. Moves."
        case .bend: "How far a second sine bends the wave, 0 to 8: 0.3 is a growl or a hollow tube, 2 is metal. Moves."
        case .ratio: "How fast that one swings, as a multiple of the note. Not a whole number is out of tune, like a bell."
        case .pulse: "How narrow a pulse is, 0.5 is even. Moves."
        case .drive: "Warmth, then distortion, 0 to 1. Moves."
        case .cutoff: "Where the filter works, in hertz for a note at middle C. Moves."
        case .resonance: "How much stands out right there, 0 to 1. Moves."
        case .follow: "How far the cutoff goes along with the note, 0 to 1."
        case .vibrato: "How deep, in semitones. 0.1 is lively, 0.4 is an opera."
        case .vibratoRate: "Times a second. 5.2 is the default."
        case .vibratoDelay: "Seconds until it is all there."
        }
    }
}

private extension Design.Finish {
    var about: String {
        switch self {
        case .drive: "Glues the layers together, then distorts them, 0 to 1."
        case .crush: "An old game console, 0 to 1."
        case .lows: "Decibels below 150 Hz."
        case .mids: "Decibels around 900 Hz."
        case .highs: "Decibels above 4500 Hz."
        case .lowpass: "Hertz, for everything. Moves."
        case .highpass: "Hertz, for everything. Moves."
        case .chorus: "Doubled and wide, 0 to 1."
        case .squeeze: "Evens it out and makes it dense, 0 to 1."
        case .echo: "0 to 1."
        case .echoTime: "Seconds."
        case .space: "How much of a room or hall, 0 to 1."
        case .spaceTime: "Seconds it rings: 0.6 a room, 2 a hall, 5 a cathedral."
        case .spaceTone: "0 dark to 1 bright."
        case .width: "0 one point, 1 as it is, 2 wider."
        }
    }
}
