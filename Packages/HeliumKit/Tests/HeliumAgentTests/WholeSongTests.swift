import Foundation
@testable import HeliumAgent
import HeliumSong
import Testing

/// What agents can do with sections, with the order of a song, and with sound files.
@MainActor
struct WholeSongTests {
    let desk = TestDesk()

    private func call(_ tool: String, _ arguments: String = "{}") async -> ToolAnswer {
        await Tools.answer(ToolCall(tool: tool, arguments: arguments), on: desk) { _ in nil } hum: { _ in throw CancellationError() } sing: { [desk] name in
            desk.session.keep(Take(id: "one", tempo: 122, lead: 0.25, line: Hum([]), sound: Data([1])))
            return desk.add(did: "Added your voice", [Change.add(.vocals, Track(name: name ?? "Vocals", Vocal(take: "one"))).within(desk.form.section(in: desk.turn).id)])
        }
    }

    private func succeed(_ tool: String, _ arguments: String = "{}", _ location: SourceLocation = #_sourceLocation) async -> String {
        let answer = await call(tool, arguments)
        #expect(!answer.isError, "\(answer.text)", sourceLocation: location)
        return answer.text
    }

    private func refuse(_ tool: String, _ arguments: String, _ words: String, _ location: SourceLocation = #_sourceLocation) async {
        let steps = desk.session.steps, answer = await call(tool, arguments)
        #expect(answer.isError && answer.text.contains(words), "\(answer.text)", sourceLocation: location)
        #expect(desk.session.steps == steps, "A refused call changes nothing", sourceLocation: location)
    }

    private func notes(_ lane: Lane, in name: String) -> [Note]? { desk.form.section(called: name)?.loop.tracks[lane]?.notes }

    /// The disco song with a chorus and an outro.
    private func makeSong() async {
        desk.session = DiscoSession.session
        for name in ["Chorus", "Outro"] { _ = await succeed("section_add", #"{"name":"\#(name)"}"#) }
    }

    // MARK: - Sections

    @Test func aLoopBecomesASong() async {
        desk.session = DiscoSession.session
        let bass = notes(.bass, in: "Loop")
        await refuse("notes_write", #"{"track":"bass","section":"chorus","notes":[{"pitches":["D2"],"beats":[0]}]}"#, "single loop so far")

        let added = await succeed("section_add", #"{"name":"Chorus","times":2}"#)
        #expect(added == "Step 9: added “Chorus”, which starts as a copy of “Verse”. The loop you had is called “Verse” now. The song goes Verse, Chorus ×2. It is heard from the next bar on, in 1.5 seconds.")
        #expect(notes(.bass, in: "Chorus") == bass && desk.form.section(in: desk.turn).name == "Chorus")

        // Notes go to the section that plays, or to the one they say.
        #expect(await succeed("notes_write", #"{"track":"bass","notes":[{"pitches":["D2"],"beats":[0]}]}"#).contains("Bass has 1 new note in “Chorus”."))
        #expect(notes(.bass, in: "Chorus")?.count == 1 && notes(.bass, in: "Verse") == bass)
        #expect(await succeed("notes_write", #"{"track":"bass","section":"the verse","mode":"add","notes":[{"pitches":["A2"],"beats":[15]}]}"#).contains("added 1 note to Bass in “Verse”."))
        #expect(notes(.bass, in: "Verse")?.count == bass!.count + 1 && desk.form.section(in: desk.turn).name == "Verse")
        #expect(await succeed("chords_set", #"{"section":"all","chords":[{"name":"Am7","beats":16}]}"#).contains("plays the chords in all sections"))
        #expect(desk.form.sections.allSatisfy { $0.loop.chords.map(\.name) == ["Am7"] && $0.loop.tracks[.chords]?.notes == Chord.notes($0.loop.chords) })

        // A new track is in one section, or in all of them. How it sounds is the same everywhere.
        #expect(await succeed("track_add", #"{"name":"Strings","instrument":"strings","section":"Chorus","notes":[{"pitches":["A4"],"beats":[0]}]}"#).contains("strings, 1 note in “Chorus”, with reverb 0.4, pump 0.6. It has nothing to play in the other sections yet."))
        #expect(await succeed("track_add", #"{"name":"Shaker","instrument":"shaker","section":"all","repeat_every":1,"notes":[{"beats":[0]}]}"#).contains("shaker, 16 notes in all sections, with reverb 0.12. It is heard"))
        let strings = Lane.allCases.first { desk.session.song.tracks[$0]?.name == "Strings" }!, shaker = Lane.allCases.first { desk.session.song.tracks[$0]?.name == "Shaker" }!
        #expect(notes(strings, in: "Verse") == [] && notes(strings, in: "Chorus")?.count == 1 && notes(shaker, in: "Verse")?.count == 16 && notes(shaker, in: "Chorus")?.count == 16)
        _ = await succeed("mix_set", #"{"track":"strings","level":-4}"#)
        #expect(desk.form.sections.allSatisfy { $0.loop.tracks[strings]?.mix.level == -4 })

        await refuse("notes_write", #"{"track":"bass","section":"bridge","notes":[]}"#, "There is no section called bridge. The sections are Verse and Chorus.")
        #expect(await succeed("section_add", #"{"name":"Chorus","like":"none","after":"Verse"}"#).contains("added “Chorus 2”. It has all of the tracks, and nothing for them to play yet. There is a “Chorus” already."))
        #expect(desk.form.order.map { desk.form[$0.section]?.name } == ["Verse", "Chorus 2", "Chorus"] && desk.form.order.map(\.times) == [1, 1, 2])
        #expect(notes(.bass, in: "Chorus 2") == [])
    }

    @Test func tracksRestInSomeSections() async {
        await makeSong()
        #expect(await succeed("section_set", #"{"section":"Outro","rest":["Drums","the piano"]}"#).contains("Drums and Piano rest in “Outro”. It is heard"))
        #expect(desk.form.section(called: "Outro")?.loop.tracks[.drums]?.isResting == true && desk.form.section(called: "Verse")?.loop.tracks[.drums]?.isPlaying == true)
        #expect(await succeed("section_set", #"{"section":"Outro","play":["Drums"]}"#).contains("Drums plays in “Outro”."))
        #expect(desk.form.section(called: "Outro")?.loop.tracks[.drums]?.isPlaying == true && desk.form.section(called: "Outro")?.loop.tracks[.piano]?.isResting == true)

        // The same as in another section: some of the tracks, or everything.
        _ = await succeed("notes_write", #"{"track":"bass","section":"Chorus","notes":[{"pitches":["F2"],"beats":[0]}]}"#)
        _ = await succeed("chords_set", #"{"section":"Chorus","chords":[{"name":"F","beats":16}]}"#)
        #expect(await succeed("section_set", #"{"section":"Outro","play":["Bass"],"like":"Chorus"}"#).contains("Bass plays the same as in “Chorus” in “Outro”."))
        #expect(notes(.bass, in: "Outro") == notes(.bass, in: "Chorus") && notes(.chords, in: "Outro") != notes(.chords, in: "Chorus"))
        #expect(await succeed("section_set", #"{"section":"Outro","like":"Chorus","rest":["Tambourine"]}"#).contains("everything plays the same as in “Chorus”, and Tambourine rests in “Outro”."))
        #expect(desk.form.section(called: "Outro")?.loop.chords.map(\.name) == ["F"] && desk.form.section(called: "Outro")?.loop.tracks[.tambourine]?.isResting == true)

        #expect(await succeed("section_set", #"{"section":"Outro","name":"Ending"}"#).contains("“Outro” is called “Ending” now."))
        #expect(desk.session.steps.last?.did == "“Outro” is called “Ending” now")
        #expect(await succeed("section_set", #"{"section":"Ending","remove":true}"#).contains("The song goes Verse, Chorus."))
        await refuse("section_set", #"{"section":"Chorus"}"#, "Say what to change")
        await refuse("section_set", #"{"section":"Chorus","name":"verse"}"#, "There is a section called Verse already")
        await refuse("section_set", #"{"section":"Chorus","rest":["violin"]}"#, "no track called violin")
        await refuse("section_set", #"{"section":"Chorus","rest":["Bass"],"play":["Bass"]}"#, "can't play and rest")
        _ = await succeed("section_add", #"{"name":"Break","like":"none"}"#)
        await refuse("section_set", #"{"section":"Break","play":["Bass"]}"#, "nothing to play in “Break” yet")
        await refuse("section_set", #"{"section":"Verse","play":["Bass"],"like":"Break"}"#, "nothing to play in “Break”")
        for name in ["Break", "Chorus"] { _ = await succeed("section_set", #"{"section":"\#(name)","remove":true}"#) }
        await refuse("section_set", #"{"section":"Verse","remove":true}"#, "is all there is")
    }

    @Test func theOrderIsWhatTheySay() async {
        await makeSong()
        let answer = await succeed("order_set", #"{"order":["Verse",{"section":"Chorus","times":2},"Verse","Chorus x2",{"section":"outro"}]}"#)
        #expect(answer.contains("the song goes Verse, Chorus ×2, Verse, Chorus ×2, Outro, which takes 0:55.") && answer.contains("goes round and round. To hear the song"), "\(answer)")
        #expect(desk.form.order.map(\.times) == [1, 2, 1, 2, 1])
        #expect(await succeed("order_set", #"{"order":["Chorus","Verse"]}"#).contains("Chorus, Verse, Outro, which takes 0:24. “Outro” was not in your list and comes last."))
        await refuse("order_set", #"{"order":["Chorus","Bridge"]}"#, "no section called Bridge")
        await refuse("order_set", #"{"order":[{"section":"Chorus","times":0}]}"#, "times should be a whole number from 1 to 64")
        await refuse("order_set", #"{"order":[]}"#, "between 1 and 128")
        await refuse("order_set", "{}", "order is missing")
    }

    @Test func theSongReadsBackWithItsSections() async {
        await makeSong()
        _ = await succeed("section_set", #"{"section":"Outro","rest":["Drums"]}"#)
        let summary = await succeed("session_get")
        #expect(summary.contains("“Disco in D minor”, 122 BPM, playing. It goes Verse, Chorus, Outro, which takes 0:24. Each of them is a loop of 4 bars, beats 0 to 16. “Outro” goes round and round now."), "\(summary)")
        #expect(summary.contains("- Chorus: Dm7 for 8 beats, Fmaj7 for 4 beats, G for 4 beats; Drums, Bass, Chords, Piano, Tambourine, Arpeggiator and Lead play"))
        #expect(summary.contains("; Bass, Chords, Piano, Tambourine, Arpeggiator and Lead play; Drums rests"))
        #expect(summary.contains("Tracks in “Outro”:\n- Drums: disco kit; ") && summary.contains("rests here"))
        let verse = await succeed("session_get", #"{"section":"verse","track":"bass"}"#)
        #expect(verse.contains("Tracks in “Verse”:\n- Bass: analog bass") && verse.contains("notes: [") && !verse.contains("Outro ×"))
        #expect(await succeed("session_get", #"{"section":"all","track":"bass"}"#).components(separatedBy: "notes: [").count == 4)
    }

    @Test func theRecordingTheyDroppedCanBeATrackToo() async {
        var file = voice()
        desk.files["a.wav"] = file
        await refuse("audio_add", #"{"file":"recording"}"#, "full path on this Mac")
        file.name = "My tune"
        desk.reference = Reference(file, at: URL(filePath: "/Audio/a.wav"), recording: Recording(samples: [0], rate: 1))
        #expect(await succeed("audio_add", #"{"file":"recording"}"#).contains("added My tune, 33.3 seconds long"))
        #expect(desk.session.audio.first?.source == file.source)
    }

    // MARK: - Playing

    @Test func theyCanPlayTheSongOrLoopAPart() async {
        #expect(await succeed("playback_set", #"{"action":"start_over"}"#).contains("a single loop so far") && desk.asked.isEmpty)
        await makeSong()
        #expect(await succeed("playback_set", #"{"section":"Verse"}"#) == "“Verse” goes round and round." && desk.turn == 0)
        #expect(await succeed("playback_set", #"{"mode":"song","action":"start_over"}"#) == "The song plays from its first beat to its last, which takes 0:24.")
        #expect(desk.asked == ["play the song"] && !desk.isLooping)
        #expect(await succeed("playback_set", #"{"mode":"song","section":"Chorus"}"#) == "The song plays from “Chorus” on to its end." && desk.turn == 1)

        // A song that is played doesn't turn back for a change.
        #expect(await succeed("notes_write", #"{"track":"bass","notes":[{"pitches":["F2"],"beats":[0]}]}"#).contains("“Chorus”. It is heard from the next bar on"))
        #expect(await succeed("notes_write", #"{"track":"bass","section":"Outro","notes":[{"pitches":["F2"],"beats":[0]}]}"#).contains("It is heard when “Outro” comes."))
        #expect(await succeed("notes_write", #"{"track":"bass","section":"Verse","notes":[{"pitches":["F2"],"beats":[0]}]}"#).contains("“Verse” is over already"))
        #expect(desk.turn == 1 && !desk.isLooping)
        #expect(await succeed("mix_set", #"{"track":"bass","level":2}"#).contains("from the next bar on"))

        #expect(await succeed("playback_set", #"{"mode":"loop"}"#) == "“Chorus” goes round and round.")
        #expect(await succeed("playback_set", #"{"action":"pause"}"#) == "The song is paused." && !desk.moment.isPlaying)
        #expect(await succeed("playback_set", #"{"action":"replay"}"#).contains("one step each time") && desk.asked.last == "replay")
        #expect(await succeed("playback_set", #"{"place":3}"#).contains("Outro") && desk.turn == 2)
        await refuse("playback_set", #"{"place":4}"#, "from 1 to 3")
        await refuse("playback_set", #"{"section":"Bridge"}"#, "no section called Bridge")
        await refuse("playback_set", #"{"mode":"shuffle"}"#, "loop or song")
        await refuse("playback_set", "{}", "Say what to do")

        desk.startNewSong(title: "Another", tempo: 100)
        #expect(await succeed("playback_set", #"{"mode":"song"}"#).contains("single loop so far"))
    }

    @Test func aVoiceIsRecordedWhereTheySay() async {
        await makeSong()
        let answer = await succeed("vocals_record", #"{"section":"chorus"}"#)
        #expect(answer.contains("Vocals plays it now in “Chorus”, as natural") && desk.form.section(in: desk.turn).name == "Chorus", "\(answer)")
        _ = await succeed("playback_set", #"{"section":"Verse"}"#)
        #expect(await succeed("vocals_set", #"{"voice":"choir"}"#).contains("Vocals is now choir"))
        #expect(desk.form.section(called: "Chorus")?.loop.tracks[.vocals]?.vocal?.voice == .choir && desk.form.section(called: "Verse")?.loop.tracks[.vocals]?.vocal == nil)
        await refuse("notes_write", #"{"track":"vocals","notes":[{"pitches":["D4"],"beats":[0]}]}"#, "recorded voice")
        await refuse("track_update", #"{"track":"vocals","instrument":"organ"}"#, "vocals_set")
    }

    // MARK: - Sound files

    /// Half a minute of a voice that begins with the second bar and takes a breath.
    private func voice() -> Audio {
        let loudness = Data((0..<1332).map { (80..<560).contains($0) || (700..<1200).contains($0) ? 200 : 0 })
        return Audio(id: "voice", name: "DRY_Vocals_120bpm_Em", kind: "wav", seconds: 33.3, tempo: 120, bar: 0, key: "E minor", loudness: loudness, source: "https://example.org/Voice.wav")
    }

    @Test func aFileFromTheWebBecomesATrack() async throws {
        desk.session = DiscoSession.session
        desk.files["Voice.wav"] = voice()
        let answer = await succeed("audio_add", #"{"file":"https://example.org/Voice.wav","name":"Vocals","credit":"Jane Doe, CC BY 4.0"}"#)
        #expect(answer.contains("Step 9: added Vocals, 33.3 seconds long, at 120 BPM, so a bar takes 2 seconds and one begins at 0. It seems to be in E minor. There is something to hear from second 2 to 14 and 17.5 to 30."), "\(answer)")
        #expect(answer.contains("It plays: seconds 2 to 30.15 from beat 0 on, brought from 120 to 122 BPM, for 56.3 beats, running on through the sections that follow."), "\(answer)")
        #expect(answer.contains("2 semitones down it would fit the key of the song: audio_set with fit_key."), "\(answer)")
        let lane = try #require(Lane.allCases.first { desk.session.song.tracks[$0]?.name == "Vocals" })
        #expect(desk.session.song.tracks[lane]?.clip == desk.prepared.last && desk.session.audio.first?.credit == "Jane Doe, CC BY 4.0")

        #expect(await succeed("audio_set", #"{"fit_key":true}"#).contains("2 semitones down"))
        #expect(await succeed("audio_set", #"{"from":17.5,"to":30,"runs_on":false}"#).contains("seconds 17.5 to 30 from beat 3 on, brought from 120 to 122 BPM, 2 semitones down, for 25 beats, again every 32 beats"))
        #expect(await succeed("audio_set", #"{"track":"vocals","bpm":0,"at":4,"shift":0}"#).contains("from beat 4 on, at its own speed, for"))
        #expect(await succeed("audio_set", #"{"track":"vocals"}"#).hasPrefix("Nothing has changed. Vocals: 33.3 seconds long"))
        #expect(await succeed("session_get").contains("- Vocals: a sound file; seconds 17.5 to 30 from beat 4 on, at its own speed"))
        #expect(await succeed("session_get", #"{"track":"vocals"}"#).contains("something to hear from second 2 to 14"))
        #expect(await !succeed("effect_set", #"{"track":"vocals","effect":"echo","amount":0.4}"#).isEmpty)

        await refuse("audio_set", #"{"from":40}"#, "only 33.3 seconds long")
        await refuse("audio_set", #"{"track":"bass","from":4}"#, "Bass doesn't play a sound file")
        await refuse("audio_set", #"{"bpm":12}"#, "or 0 for the speed")
        await refuse("notes_write", #"{"track":"vocals","notes":[{"pitches":["D4"],"beats":[0]}]}"#, "plays a sound file")
        await refuse("track_update", #"{"track":"vocals","instrument":"organ"}"#, "audio_set")
        await refuse("vocals_set", #"{"voice":"choir"}"#, "Nobody has sung yet")
        await refuse("track_add", #"{"name":"Loop","instrument":"audio","notes":[]}"#, "audio_add")
    }

    @Test func theyCanSayMoreAboutAFile() async throws {
        desk.session = DiscoSession.session
        desk.files["Voice.wav"] = voice()
        // They know the page it is from, and that says something else than Helium has heard.
        let answer = await succeed("audio_add", #"{"file":"https://example.org/Voice.wav","bpm":96,"key":"Cm","fit_key":true,"repeat_every":32,"to":10}"#)
        #expect(answer.contains("added DRY Vocals, 33.3 seconds long, at 96 BPM") && answer.contains("It seems to be in C minor") && answer.contains("2 semitones up") && answer.contains("again every 32 beats"), "\(answer)")
        #expect(desk.session.audio.first?.bar == nil && desk.prepared.last?.tempo == 96)
        #expect(await succeed("audio_add", #"{"file":"https://example.org/Voice.wav","name":"Words","bpm":0}"#).contains("at its own speed"))
        await refuse("audio_set", #"{"from":3}"#, "Say which track: ")
    }

    @Test func aFileCanBeInOneSectionOrInAll() async throws {
        await makeSong()
        var loop = voice()
        (loop.name, loop.seconds, loop.loudness) = ("Break", 8, Data(repeating: 200, count: 320))
        desk.files["Break.wav"] = loop
        #expect(await succeed("audio_add", #"{"file":"https://example.org/Break.wav","section":"Chorus"}"#).contains("It plays in “Chorus”: seconds 0 to 8 from beat 0 on, brought from 120 to 122 BPM, for 16 beats, again every 16 beats."))
        let lane = try #require(Lane.allCases.first { desk.session.song.tracks[$0]?.name == "Break" })
        #expect(desk.form.sections.map { $0.loop.tracks[lane]?.clip != nil } == [false, true, false])
        // The song goes on while an agent works. Whoever asks about the file or changes it meanwhile doesn't bring it to a section without it.
        _ = await succeed("playback_set", #"{"place":1}"#)
        #expect(desk.form.clip(on: lane, in: desk.turn) == nil)
        #expect(await succeed("audio_set").hasPrefix("Nothing has changed. Break: 8 seconds long"))
        #expect(await succeed("audio_set", #"{"shift":1}"#).contains("Break plays in “Chorus”: seconds 0 to 8"))
        #expect(desk.form.sections.map { $0.loop.tracks[lane]?.clip != nil } == [false, true, false])
        // In a section that doesn't have it, it begins with what it plays elsewhere. Its speed and pitch are the same everywhere.
        #expect(await succeed("audio_set", #"{"section":"Outro","to":4,"shift":2}"#).contains("Break plays in “Outro”: seconds 0 to 4"))
        #expect(desk.form.sections.map { $0.loop.tracks[lane]?.clip?.to } == [nil, 8, 4] && desk.form.sections.map { $0.loop.tracks[lane]?.clip?.shift } == [nil, 2, 2])
        #expect(await succeed("audio_add", #"{"file":"https://example.org/Break.wav","name":"Everywhere","section":"all"}"#).contains("It plays in all sections: "))
        let other = try #require(Lane.allCases.first { desk.session.song.tracks[$0]?.name == "Everywhere" })
        #expect(desk.form.sections.allSatisfy { $0.loop.tracks[other]?.clip != nil })
    }

    @Test func everySectionKeepsItsOwnPartOfAFile() async throws {
        await makeSong()
        desk.files["Voice.wav"] = voice()
        _ = await succeed("audio_add", #"{"file":"https://example.org/Voice.wav","name":"Voice","section":"Verse","from":2,"to":10,"runs_on":false}"#)
        _ = await succeed("audio_set", #"{"section":"Chorus","from":18,"to":26,"runs_on":false}"#)
        let lane = try #require(Lane.allCases.first { desk.session.song.tracks[$0]?.name == "Voice" })
        func parts() -> [[Double]] { desk.form.sections.map { $0.loop.tracks[lane]?.clip.map { [$0.from, $0.to, $0.shift] } ?? [] } }
        #expect(parts() == [[2, 10, 0], [18, 26, 0], []])

        // Nobody hears it in the outro, so it is about both of the others.
        _ = await succeed("playback_set", #"{"section":"Outro"}"#)
        let answer = await succeed("audio_set", #"{"shift":-2}"#)
        #expect(answer.contains("Voice plays in “Verse”: seconds 2 to 10 ") && answer.contains("; in “Chorus”: seconds 18 to 26 "), "\(answer)")
        #expect(parts() == [[2, 10, -2], [18, 26, -2], []] && desk.session.steps.last?.did == "Voice, another part in “Verse” and “Chorus”")

        // Another part everywhere, and another pitch along with it.
        #expect(await succeed("audio_set", #"{"section":"all","from":4,"to":8,"shift":3}"#).contains("Voice plays in all sections: seconds 4 to 8 "))
        #expect(parts() == [[4, 8, 3], [4, 8, 3], [4, 8, 3]])
        // Whoever hears another speed hears it everywhere. As much is repeated as before.
        _ = await succeed("audio_set", #"{"section":"all","repeat_every":8}"#)
        _ = await succeed("audio_set", #"{"section":"Verse","bpm":60}"#)
        #expect(desk.form.sections.allSatisfy { $0.loop.tracks[lane]?.clip?.tempo == 60 && $0.loop.tracks[lane]?.clip?.every == 4 } && desk.session.audio.first?.bar == 0)
        _ = await succeed("audio_set", #"{"section":"Verse","bpm":95}"#)
        #expect(desk.session.audio.first?.bar == nil, "Then nobody knows where its bars begin")
    }

    @Test func aFileThatIsMissingCanComeBack() async throws {
        await makeSong()
        desk.files["Voice.wav"] = voice()
        _ = await succeed("audio_add", #"{"file":"https://example.org/Voice.wav","name":"Vocals","section":"Chorus"}"#)
        #expect(await !succeed("session_get").contains("missing"))

        desk.missing = ["voice"]
        let hint = "“Vocals” (https://example.org/Voice.wav) is not on this Mac, so nobody hears it. audio_add with the same file brings it back, without another track."
        let summary = await succeed("session_get", #"{"section":"Chorus"}"#)
        #expect(summary.contains("running on through the sections that follow, but the file is missing") && summary.contains("\n\(hint)\nSteps:"), "\(summary)")
        #expect(await succeed("session_export").hasSuffix(hint))
        #expect(await succeed("audio_set", #"{"shift":1}"#).contains(hint))
        let steps = desk.session.steps, clips = desk.prepared.count
        #expect(await succeed("audio_add", #"{"file":"https://example.org/Voice.wav"}"#) == "The song has this file already, and it was missing. Now it is back, and Vocals is heard again. No track was added.")
        #expect(desk.session.steps == steps && desk.prepared.count == clips + 1 && desk.prepared.last?.shift == 1)
    }

    @Test func filesThatCannotBeUsedSayWhy() async {
        desk.session = DiscoSession.session
        await refuse("audio_add", #"{"file":"/nowhere/vocals.wav"}"#, "There is no file at /nowhere/vocals.wav")
        await refuse("audio_add", #"{"file":"vocals.wav"}"#, "a full path on this Mac")
        await refuse("audio_add", #"{"file":"http://example.org/vocals.wav"}"#, "starts with https")
        await refuse("audio_add", #"{"file":"https://localhost/vocals.wav"}"#, "starts with https")
        await refuse("audio_add", #"{"file":"https://example.org/gone.wav"}"#, "nothing at https://example.org/gone.wav")
        await refuse("audio_add", #"{"file":"https://example.org/gone.wav","key":"sad"}"#, "a note with minor or major")
        await refuse("audio_add", "{}", "file is missing")
        await refuse("audio_set", "{}", "No track plays a sound file yet")

        // The person opens another song while a file is on its way.
        desk.files["Voice.wav"] = voice()
        desk.isInterrupted = true
        await refuse("audio_add", #"{"file":"https://example.org/Voice.wav"}"#, "opened another song")
        desk.isInterrupted = false
        for number in 1...17 { _ = await succeed("track_add", #"{"name":"Strings \#(number)","instrument":"strings","notes":[{"pitches":["A4"],"beats":[0]}]}"#) }
        await refuse("audio_add", #"{"file":"https://example.org/Voice.wav"}"#, "All 24 tracks are in use")
    }

    @Test func theFirstFileDecidesHowFastTheSongIs() async {
        desk.files["Voice.wav"] = voice()
        #expect(await succeed("audio_add", #"{"file":"https://example.org/Voice.wav"}"#).contains("the song goes at its speed now, 120 BPM") && desk.form.tempo == 120)
    }

    @Test func theSongCanBeExported() async {
        await refuse("session_export", "{}", "nothing to hear")
        await makeSong()
        #expect(await succeed("session_export", #"{"format":"m4a"}"#) == "The song is in /Music/Disco in D minor.m4a. It is 0:24 long.")
        desk.silenced = [.drums, .bass]
        #expect(await succeed("session_export").hasSuffix("Drums and Bass are not in it, because the person has silenced them by hand."))
        desk.session = DiscoSession.session
        #expect(await succeed("session_export").contains("can go round without a gap"))
        await refuse("session_export", #"{"format":"mp3"}"#, "wav, m4a")
    }
}
