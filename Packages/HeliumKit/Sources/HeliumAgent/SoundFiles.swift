import Foundation
import HeliumSong

// Sound files as tracks. Not every agent can listen to them, so it is told everything there is to know about one.

extension Tools {
    @MainActor
    static func audioAdd(_ arguments: Arguments, _ desk: any Desk) async throws -> String {
        let text = try arguments.require("file", arguments.text("file")), given = text == "recording" ? desk.reference : nil, place = try given?.place ?? place(of: text), number = desk.number
        _ = try (scope(arguments, desk), settings(arguments), tempo(arguments), key(arguments))                     // whatever is wrong with them is better known now
        guard desk.session.song.freeLane(for: .audio) != nil || !desk.missing.isEmpty else { throw Refusal("All \(Lane.count) tracks are in use: \(list(desk.session.song)). Take one out with track_remove first.") }

        let lost = desk.missing
        var file = try await desk.learn(place)
        if lost.contains(file.id), desk.number == number {
            await desk.bringBack(file)
            let tracks = desk.form.sections[0].loop.tracks, names = Lane.allCases.filter { lane in desk.form.sections.contains { $0.loop.tracks[lane]?.clip?.audio == file.id } }.compactMap { tracks[$0]?.name }
            return "The song has this file already, and it was missing. Now it is back, and \(join(names)) \(names.count == 1 ? "is" : "are") heard again. No track was added."
        }
        if let given { (file.name, file.source) = (given.file.name, given.file.source) }
        if let name = try arguments.text("name") { file.name = name }
        try correct(&file, arguments)
        try checkStart(arguments, in: scope(arguments, desk).sections)
        let tempo = desk.form.tempo(with: file)
        var clip = Clip(file, at: tempo), note = ""
        if try self.tempo(arguments) == 0 { clip = clip.counted(at: nil) }
        try settings(arguments)(&clip, file)
        if try arguments.flag("fit_key") == true {
            if let shift = file.shift(toKeyOf: try scope(arguments, desk).song) { clip.shift = Double(shift) } else { note = " Nobody knows what key \(file.key == nil ? "it" : "the song") is in, so its pitch was left alone." }
        }
        await desk.prepare(clip, of: file, at: tempo)

        // Some time has passed, and the song may be another one by now.
        guard desk.number == number else { throw Refusal("The person has opened another song in the meantime, so nothing was added.") }
        let scope = try scope(arguments, desk)
        guard var changes = scope.form.adding(clip, of: file, named: try arguments.text("name"), in: scope.sections[0].id), let lane = changes.last?.lane else { throw Refusal("All \(Lane.count) tracks are in use by now. Take one out with track_remove first.") }
        changes += scope.sections.dropFirst().map { Change.clip(lane, clip).within($0.id) }
        let step = desk.add(did: try arguments.text("caption") ?? "Added \(file.title)", changes, with: file), song = desk.session.song
        let speed = tempo == scope.form.tempo ? "" : " It is the first track, so the song goes at its speed now, \(tempo.plain) BPM."
        return """
            Step \(step.id): added \(song.tracks[lane]?.name ?? file.title), \(describe(file))
            It plays\(scope.place): \(describe(clip, at: tempo)).\(speed)\(note)\(fit(clip, file, scope.song)) \(desk.whenHeard(in: scope.sections))
            """
    }

    @MainActor
    static func audioSet(_ arguments: Arguments, _ desk: any Desk) async throws -> String {
        let form = desk.form, session = desk.session, number = desk.number, names = form.sections[0].loop.tracks
        let players = Lane.allCases.filter { names[$0]?.instrument == .audio }
        guard !players.isEmpty else { throw Refusal("No track plays a sound file yet. Add one with audio_add.") }
        let wanted = try arguments.text("track").map { try find($0, in: form.sections[0].loop) }
        guard let lane = wanted ?? (players.count == 1 ? players[0] : nil) else { throw Refusal("Say which track: \(join(players.map { names[$0]!.name })).") }
        guard players.contains(lane), let track = names[lane] else { throw Refusal("\(names[lane]?.name ?? "That") doesn't play a sound file. Those that do are \(join(players.map { names[$0]!.name })).") }

        // Without a section it is what is heard now, which may have begun in an earlier one. When nothing is, it is wherever the track
        // plays, because the song may have gone on to a section without it.
        let scope = try scope(arguments, desk), heard = try arguments.text("section") == nil ? form.clip(on: lane, in: desk.turn).flatMap { form[$0.section] } : nil
        let playing = try arguments.text("section") == nil ? form.sections.filter { $0.loop.tracks[lane]?.clip != nil } : []
        let sections = heard.map { [$0] } ?? (playing.isEmpty ? scope.sections : playing), before = sections.map { $0.loop.tracks[lane]?.clip }
        // In a section that has nothing yet, the track begins with what it plays elsewhere.
        guard let usual = (before + form.sections.map { $0.loop.tracks[lane]?.clip }).lazy.compactMap(\.self).first, let old = session.audio.first(where: { $0.id == usual.audio }) else { throw Refusal("The sound file of \(track.name) is gone.") }

        let tempo = try tempo(arguments), set = try settings(arguments)
        try checkStart(arguments, in: sections)
        var file = old, fitting: Double?
        try correct(&file, arguments)
        if try arguments.flag("fit_key") == true {
            guard let shift = file.shift(toKeyOf: sections[0].loop) else { throw Refusal("Nobody knows what key \(file.key == nil ? "\(track.name)" : "the song") is in. Pass key if you do, or shift.") }
            fitting = Double(shift)
        }
        let clips = try before.map { clip in
            var clip = clip ?? usual
            if let tempo { clip = clip.counted(at: tempo == 0 ? nil : tempo) }
            try set(&clip, file)
            if let fitting { clip.shift = fitting }
            return clip
        }
        let place = form.sections.count == 1 ? "" : sections.count == form.sections.count ? " in all sections" : " in \(join(sections.map { "“\($0.name)”" }))"
        // Each section can have another part of the file.
        let parts = Set(clips).count == 1 ? "\(place): \(describe(clips[0], at: form.tempo))" : zip(sections, clips).map { " in “\($0.name)”: \(describe($1, at: form.tempo))" }.joined(separator: ";")
        let about = fit(clips[0], file, sections[0].loop) + missing(desk)
        guard file != old || zip(before, clips).contains(where: { $0 != $1 }) else { return "Nothing has changed. \(track.name): \(describe(file))\nIt plays\(parts).\(about)" }

        for clip in Set(clips) { await desk.prepare(clip, of: file, at: form.tempo) }
        guard desk.number == number, desk.form.sections[0].loop.tracks[lane]?.instrument == .audio else { throw Refusal("The song has changed in the meantime, and \(track.name) is gone.") }
        // The speed and the pitch are the same everywhere, so other sections can change along with these.
        let now = desk.form
        var new = now
        for (section, clip) in zip(sections, clips) { for change in new.changes(on: lane, to: clip, in: section.id) { new.apply(change) } }
        let changes = new.sections.compactMap { section -> Change? in
            guard let clip = section.loop.tracks[lane]?.clip, clip != now[section.id]?.loop.tracks[lane]?.clip || sections.contains(where: { $0.id == section.id }) else { return nil }
            return Change.clip(lane, clip).within(section.id)
        }
        let step = desk.add(did: try arguments.text("caption") ?? "\(track.name), another part\(place)", changes, with: file)
        return "Step \(step.id): \(track.name) plays\(parts).\(about) \(desk.whenHeard(in: sections))"
    }

    @MainActor
    static func sessionExport(_ arguments: Arguments, _ desk: any Desk) async throws -> String {
        let kind = try arguments.choice("format", SoundKind.self) ?? .wav, form = desk.form, whole = form.whole, silenced = Lane.allCases.filter(desk.silenced.contains).compactMap { form.sections[0].loop.tracks[$0]?.name }
        guard form.sections.contains(where: { $0.loop.tracks.values.contains(where: \.isPlaying) }) else { throw Refusal("There is nothing to hear in the song yet.") }
        let file = try await desk.export(as: kind)
        return "The song is in \(file.path). It is \(time(whole.seconds)) long\(whole.isLoop ? ", one time round the loop, and can go round without a gap" : "")." + (silenced.isEmpty ? "" : " \(join(silenced)) \(silenced.count == 1 ? "is" : "are") not in it, because the person has silenced \(silenced.count == 1 ? "it" : "them") by hand.") + missing(desk)
    }

    /// Nothing begins after its section is over.
    private static func checkStart(_ arguments: Arguments, in sections: [SongForm.Section]) throws {
        guard let at = try arguments.number("at", in: 0...Song.lengths.upperBound), let section = sections.first(where: { $0.loop.length <= at }) else { return }
        throw Refusal("“\(section.name)” is over on beat \(section.loop.length.plain). Say an earlier beat in at, or make it longer first, with section_set and bars.")
    }

    // MARK: - What they send

    /// A path on this Mac, or a link.
    static func place(of text: String) throws -> URL {
        if text.hasPrefix("/") || text.hasPrefix("~/") {
            let place = URL(fileURLWithPath: (text as NSString).expandingTildeInPath)
            guard FileManager.default.fileExists(atPath: place.path) else { throw Refusal("There is no file at \(text).") }
            return place
        }
        guard let link = URL(string: text) ?? text.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap({ URL(string: $0) }) else { throw Refusal("\(text) is not a link.") }
        if link.isFileURL { return try place(of: link.path) }
        guard Audio.isPublic(link) else { throw Refusal("file should be a full path on this Mac, such as ~/Downloads/vocals.wav, or a link to a sound file on the web that starts with https.") }
        return link
    }

    /// Somebody knows more about a file than Helium has found out.
    private static func correct(_ file: inout Audio, _ arguments: Arguments) throws {
        if let tempo = try tempo(arguments), tempo > 0 {
            // Whoever heard another beat doesn't know where the bars are either.
            if let heard = file.tempo, ![0.5, 1, 2].contains(where: { abs(tempo / (heard * $0) - 1) < 0.01 }) { file.bar = nil }
            file.tempo = tempo
        }
        if let key = try key(arguments) { file.key = key }
        if let source = try arguments.text("source") { file.source = source }
        if let credit = try arguments.text("credit") { file.credit = credit }
    }

    /// 0 stands for the speed the file has by itself.
    private static func tempo(_ arguments: Arguments) throws -> Double? {
        guard let tempo = try arguments.number("bpm", in: 0...Song.tempos.upperBound) else { return nil }
        guard tempo == 0 || Song.tempos.contains(tempo) else { throw Refusal("bpm should be a number from \(Song.tempos.lowerBound.plain) to \(Song.tempos.upperBound.plain), or 0 for the speed the file has by itself.") }
        return tempo
    }

    private static func key(_ arguments: Arguments) throws -> String? {
        guard let text = try arguments.text("key") else { return nil }
        guard let key = Audio.key(in: text) else { throw Refusal("key should be a note with minor or major, such as A minor or F# major.") }
        return key
    }

    /// What to do to a clip, with everything that can be wrong about it checked already. Only how long the file is is not known yet.
    private static func settings(_ arguments: Arguments) throws -> (inout Clip, Audio) throws -> Void {
        let from = try arguments.number("from", in: 0...3600), to = try arguments.number("to", in: 0...3600), at = try arguments.number("at", in: 0...Song.lengths.upperBound), shift = try arguments.number("shift", in: Clip.shifts)
        let every = try arguments.number("repeat_every", in: 1...4096), runsOn = try arguments.flag("runs_on")
        if let from, let to, from >= to { throw Refusal("from should be less than to.") }
        return { clip, file in
            if let from {
                guard from < file.seconds else { throw Refusal("The file is only \(file.seconds.plain) seconds long, so nothing begins at \(from.plain).") }
                clip = clip.starting(at: from)
                if clip.to <= from { clip.to = file.seconds }
            }
            if let to { clip.to = min(to, file.seconds) }
            guard clip.to - clip.from >= 0.05 else { throw Refusal("There is nothing left between \(clip.from.plain) and \(clip.to.plain) seconds.") }
            if let at { clip.beat = at }
            if let shift { clip.shift = shift }
            if let every { (clip.every, clip.runsOn) = (every, runsOn ?? false) }
            if let runsOn { clip.runsOn = runsOn }
        }
    }

    // MARK: - Saying it

    /// All that somebody has to know about a file who can't listen to it.
    static func describe(_ file: Audio) -> String {
        var text = "\(file.seconds.short) seconds long"
        text += file.tempo.map { ", at \($0.short) BPM, so a bar takes \((240 / $0).plain) seconds" } ?? ", at a speed that nobody knows"
        if let bar = file.bar, file.tempo != nil { text += " and one begins at \(bar.plain)" }
        text += file.key.map { ". It seems to be in \($0)." } ?? "."
        let sounding = file.sounding
        if let first = sounding.first, sounding.count > 1 || first.lowerBound > 0.2 || first.upperBound < file.seconds - 0.2 {
            text += " There is something to hear from second " + join(sounding.prefix(24).map { "\($0.lowerBound.short) to \($0.upperBound.short)" }) + (sounding.count > 24 ? ", and later" : "") + "."
        }
        return text
    }

    /// What is heard of it.
    static func describe(_ clip: Clip, at tempo: Double) -> String {
        var parts = ["seconds \(clip.from.short) to \(clip.to.short) from beat \(clip.beat.plain) on"]
        parts.append(clip.tempo.map { abs($0 - tempo) < 0.01 ? "as fast as the song" : "brought from \($0.short) to \(tempo.short) BPM" } ?? "at its own speed")
        if clip.shift != 0 { parts.append("\(abs(clip.shift).plain) semitone\(abs(clip.shift) == 1 ? "" : "s") \(clip.shift > 0 ? "up" : "down")") }
        parts.append("for \(clip.length(at: tempo).short) beats")
        parts.append(clip.runsOn ? "running on through the sections that follow" : "again every \(clip.period(at: tempo).short) beats")
        return parts.joined(separator: ", ")
    }

    /// What to know about files that didn't come along with the song. Where one is from may help to find it again.
    @MainActor
    static func missing(_ desk: any Desk) -> String {
        let missing = desk.missing, files = desk.session.audio.filter { missing.contains($0.id) }
        guard !files.isEmpty else { return "" }
        let names = files.map { file in "“\(file.name)”" + (file.source.flatMap { $0.hasPrefix("https://") ? " (\($0))" : nil } ?? "") }
        return " \(join(names)) \(files.count == 1 ? "is" : "are") not on this Mac, so nobody hears \(files.count == 1 ? "it" : "them"). audio_add with the same file brings it back, without another track."
    }

    /// Whether it goes with the song. Drums have a key too for some listeners, so nothing is changed without being asked.
    private static func fit(_ clip: Clip, _ file: Audio, _ song: Song) -> String {
        guard let shift = file.shift(toKeyOf: song), Double(shift) != clip.shift else { return "" }
        return shift == 0 ? " With shift 0 it would be in the key of the song." : " \(abs(shift)) semitone\(abs(shift) == 1 ? "" : "s") \(shift > 0 ? "up" : "down") it would fit the key of the song: audio_set with fit_key."
    }
}

extension Double {
    /// Tenths are enough to read, and hundredths to cut.
    var short: String { ((self * 100).rounded() / 100).plain }
}
