import HeliumSong

/// An agent can't hear what it does. Helium can, so it says in its answers what a change sounds like, as long as nobody has heard it
/// yet and the agent can still do better.
extension Tools {
    /// These change the sound of a track, and that can miss.
    private static let changesSound: Set = ["track_add", "track_update", "chords_set", "notes_write", "effect_set", "mix_set", "vocals_set", "audio_add", "audio_set"]

    /// Adds to an answer what there is to hear now. `before` is the song before the call.
    @MainActor
    static func listening(_ answer: ToolAnswer, to call: ToolCall, since before: SongForm, on desk: any Desk) async -> ToolAnswer {
        guard !answer.isError, changesSound.contains(call.tool) else { return answer }
        let now = desk.form, lanes = Lane.allCases.filter { lane in zip(before.sections, now.sections).contains { $0.loop.tracks[lane] != $1.loop.tracks[lane] } }
        guard lanes.count == 1, let lane = lanes.first, !desk.silenced.contains(lane) else { return answer }
        let told = await impressions(of: lane, in: now, since: before, by: call.tool, on: desk)
        return told.isEmpty ? answer : ToolAnswer("\(answer.text) Helium listened: \(told.joined(separator: " "))")
    }

    @MainActor
    private static func impressions(of lane: Lane, in form: SongForm, since last: SongForm, by tool: String, on desk: any Desk) async -> [String] {
        // Where it can be heard, and best of all in the section that plays.
        let sections = [form.section(in: desk.turn)] + form.sections
        guard let section = sections.first(where: { $0.loop.tracks[lane].map { $0.isPlaying && !$0.mix.isMuted } == true }) else { return [] }
        // The person compares it with what plays while the change waits, not with what the agent tried a moment ago.
        // And always the same bars of it.
        let length = section.loop.length, gist = section.loop.gist(for: lane), cut = { (song: Song) in song.length == length && gist.upperBound - gist.lowerBound < length ? song.part(from: gist.lowerBound, to: gist.upperBound) : song }
        let song = cut(audible(section.loop, desk)), old = (desk.stillHeard ?? last)[section.id].flatMap { $0.loop.length == length ? cut(audible($0.loop, desk)) : nil }, track = song.tracks[lane]!
        // It can only be compared if it plays the same music as before.
        let earlier = old?.tracks[lane].flatMap { $0.isPlaying && !$0.mix.isMuted && old?.tempo == song.tempo && isSameMusic($0, track) ? old : nil }
        async let all = desk.listen(to: song), one = desk.listen(to: only(lane, of: song)), before = listen(to: earlier.map { only(lane, of: $0) }, on: desk)
        guard let whole = await all, let alone = await one else { return [] }

        var told: [String] = []
        // Plug-ins play only in the song itself, so there is no telling what the track is like behind them.
        if !track.plugIns.contains(where: \.isOn) {
            guard let presence = alone.presence(in: whole) else { return [] }
            if presence < faint {
                told.append("\(track.name) can hardly be heard behind the other tracks. Turn it up, or give it a place of its own, higher or lower.")
            } else if let was = await before {
                // Everybody knows what a track is like when it is turned up or down.
                told += miss(alone, after: was, name: track.name).map { [$0] } ?? (tool == "mix_set" ? [] : ["\(track.name) alone: \(difference(of: alone, from: was)) than before."])
            }
        }
        // A change to any track can make the drums stand out more or less, and the agent wouldn't know.
        if ["track_update", "effect_set", "mix_set"].contains(tool), let old, old.tracks.keys == song.tracks.keys, song.tracks.values.contains(where: { $0.instrument.isKit && $0.isPlaying && !$0.mix.isMuted }), let was = await desk.listen(to: old),
           let more = punchier(whole, than: was) {
            // While changes wait for each other, it is said once, and not after each of them.
            var known: String?
            if desk.stillHeard != nil, let tried = last[section.id].map({ cut(audible($0.loop, desk)) }), let heard = await desk.listen(to: tried) { known = punchier(heard, than: was) }
            if more != known { told.append("In the whole song, the drums stand out \(more) than before.") }
        }
        return told
    }

    @MainActor
    private static func listen(to song: Song?, on desk: any Desk) async -> Impression? {
        guard let song else { return nil }
        return await desk.listen(to: song)
    }

    /// Below this, in decibels, the others cover a track.
    private static let faint = -9.0

    /// What a section sounds like for the person, who may have silenced some of it.
    @MainActor
    private static func audible(_ song: Song, _ desk: any Desk) -> Song {
        var song = song
        for lane in desk.silenced { song.tracks[lane]?.mix.isMuted = true }
        return song
    }

    private static func only(_ lane: Lane, of song: Song) -> Song {
        var song = song
        song.tracks = song.tracks.filter { $0.key == lane }
        return song
    }

    /// It plays the same as before, in another sound. How different two melodies are is nothing to measure. Neither are a place between
    /// left and right, or ducking under the drums, which a track doesn't do alone.
    private static func isSameMusic(_ a: Track, _ b: Track) -> Bool {
        a.notes == b.notes && a.clip == b.clip && a.vocal?.take == b.vocal?.take && a.mix.pan == b.mix.pan && (a.instrument != b.instrument || a.amount(of: .pump) == b.amount(of: .pump))
    }

    /// What to say about a change that is too small. What counts as heard was found by trying every effect on many instruments.
    private static func miss(_ now: Impression, after before: Impression, name: String) -> String? {
        let difference = max(now.difference(from: before), abs(now.width - before.width) * 12)
        if difference < 0.7 { return "Nobody will notice this change to \(name). Take a bigger step, or try something else." }
        return difference < 1.4 && ways(now, before).isEmpty ? "Most people won't notice this change to \(name). Take a bigger step." : nil
    }

    private static func difference(of now: Impression, from before: Impression) -> String {
        let ways = ways(now, before)
        return ways.isEmpty ? now.difference(from: before) < 3 ? "a bit different" : "clearly different" : join(ways)
    }

    /// Whether the hits stand out more or less.
    private static func punchier(_ now: Impression, than before: Impression) -> String? { step(now.punch - before.punch, 1.5, 3, 6, "more", "less") }

    /// In which ways one sound is unlike another.
    private static func ways(_ now: Impression, _ before: Impression) -> [String] {
        [
            step(now.brightness - before.brightness, 1.7, 4, 9, "brighter", "darker"), step(now.loudness - before.loudness, 1.5, 3, 7, "louder", "quieter"),
            step(now.width - before.width, 0.12, 0.2, 0.4, "wider", "narrower"),
        ].compactMap(\.self)
    }

    /// How large a change is: too small to count, from `least` on, from `clear` on, or from `large` on.
    private static func step(_ change: Double, _ least: Double, _ clear: Double, _ large: Double, _ more: String, _ less: String) -> String? {
        abs(change) < least ? nil : "\(abs(change) < clear ? "a bit" : abs(change) < large ? "clearly" : "much") \(change > 0 ? more : less)"
    }
}
