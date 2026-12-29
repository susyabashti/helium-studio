import Foundation
@testable import HeliumAgent
import HeliumSong
import Testing

/// What agents can do with sections of any length, with blocks, and with versions.
@MainActor
struct LayingOutTests {
    let desk = TestDesk()

    private func succeed(_ tool: String, _ arguments: String = "{}", _ location: SourceLocation = #_sourceLocation) -> String {
        let answer = desk.call(tool, arguments)
        #expect(!answer.isError, "\(answer.text)", sourceLocation: location)
        return answer.text
    }

    private func refuse(_ tool: String, _ arguments: String, _ words: String, _ location: SourceLocation = #_sourceLocation) {
        let steps = desk.session.steps, answer = desk.call(tool, arguments)
        #expect(answer.isError && answer.text.contains(words), "\(answer.text)", sourceLocation: location)
        #expect(desk.session.steps == steps, "A refused call changes nothing", sourceLocation: location)
    }

    private func track(_ name: String, in section: String = "Loop") -> Track? { desk.form.section(called: section)?.loop.tracks.values.first { $0.name == name } }

    // MARK: - Longer than four bars

    @Test func aLoopAsLongAsTheRecording() {
        desk.session = Session(title: "Twelve bars")
        #expect(succeed("session_get").contains("A loop of 4 bars, beats 0 to 16."))
        refuse("chords_set", #"{"chords":[{"name":"Am","beats":32},{"name":"F","beats":16}]}"#, "Make it longer first, with section_set and bars 12")
        refuse("section_set", #"{"bars":2.5}"#, "whole number")
        #expect(succeed("section_set", #"{"bars":12}"#).contains("“Loop” is 12 bars long now, beats 0 to 48. "))
        #expect(succeed("session_get").contains("A loop of 12 bars, beats 0 to 48."))
        _ = succeed("chords_set", #"{"chords":[{"name":"Am","beats":32},{"name":"F","beats":16}]}"#)
        #expect(track("Chords")?.notes.map(\.beat) == [0, 0, 0, 0, 32, 32, 32, 32])
        #expect(succeed("track_add", #"{"name":"Lead","instrument":"soft_lead","notes":[{"beats":[0,20,47],"pitches":["A4"]}]}"#).contains("3 notes, with"))
        refuse("track_add", #"{"name":"Other","instrument":"soft_lead","notes":[{"beats":[48],"pitches":["A4"]}]}"#, "runs from beat 0 up to, but not including, 48.")

        // Whoever writes four bars hears what is left of it, and one more call fills it.
        #expect(succeed("track_add", #"{"name":"Bass","instrument":"analog_bass","notes":[{"beats":[0,4,8,12],"pitches":["A1"]}]}"#).contains("It is silent from beat 16 to the end of the section, on beat 48. If it should go on, pass repeat_every 16."))
        #expect(!succeed("notes_write", #"{"track":"Bass","repeat_every":16,"notes":[{"beats":[0,4,8,14],"pitches":["A1"]}]}"#).contains("silent"))
        #expect(track("Bass")?.notes.count == 12 && track("Bass")?.notes.last?.beat == 46)
        // Only a part of it, such as the last four bars.
        _ = succeed("notes_write", #"{"track":"Bass","from":32,"repeat_every":4,"notes":[{"beats":[0,2],"pitches":["C2"]}]}"#)
        #expect(track("Bass")?.notes.filter { $0.beat >= 32 }.map(\.beat) == [32, 34, 36, 38, 40, 42, 44, 46] && track("Bass")?.notes.count == 16)
    }

    @Test func aPhraseIsToldOnce() {
        desk.session = Session(title: "Long")
        _ = succeed("section_set", #"{"bars":16}"#)
        _ = succeed("track_add", #"{"name":"Drums","instrument":"disco_kit","repeat_every":4,"notes":[{"beats":[0,1,2,3],"pitches":["kick"]},{"beats":[1,3],"pitches":["snare"]}]}"#)
        let notes = succeed("session_get", #"{"detail":"notes"}"#)
        #expect(notes.contains("  notes, again every 4 beats: [{\"beats\":[0,2],\"pitches\":[\"kick\"],\"velocity\":0.8},\n{\"beats\":[1,3],\"pitches\":[\"kick\",\"snare\"],\"velocity\":0.8}]"), "\(notes)")
        _ = succeed("blocks_set", #"{"track":"Drums","action":"remove","from":14,"to":32}"#)
        let (hits, taken) = (64 + 32, 18 + 9)
        #expect(track("Drums")?.notes.count == hits - taken)
        let left = succeed("session_get", #"{"detail":"notes"}"#)
        #expect(left.contains("plays beats 0 to 14 and 32 to 64") && left.contains("  notes in beats 0 to 14 and 32 to 64, again every 4 beats: ["), "\(left)")
    }

    // MARK: - Blocks

    @Test func blocksGoWhereTheyAreNeeded() {
        desk.session = DiscoSession.session
        let bass = track("Bass")!.notes
        _ = succeed("section_add", #"{"name":"Chorus","like":"none","bars":8}"#)
        #expect(desk.form.section(called: "Chorus")?.loop.length == 32)
        #expect(succeed("session_get").contains("They are not equally long.") && succeed("session_get").contains("- Chorus: 8 bars, beats 0 to 32; "))

        let copied = succeed("blocks_set", #"{"track":"bass","section":"Verse","to_section":"Chorus","at":0,"times":2}"#)
        #expect(copied.contains("copied Bass, beat 0 to 16 in “Verse”, to beat 0 of “Chorus”, 2 times in a row. Bass plays beats 0 to 32 in “Chorus” now."), "\(copied)")
        #expect(track("Bass", in: "Chorus")?.notes.count == 2 * bass.count && track("Bass", in: "Verse")?.notes == bass)

        #expect(succeed("blocks_set", #"{"track":"bass","section":"Chorus","action":"remove","to":8}"#).contains("It plays beats 8 to 32 now."))
        #expect(track("Bass", in: "Chorus")?.notes.allSatisfy { $0.beat >= 8 } == true)
        refuse("blocks_set", #"{"track":"bass","section":"Chorus","from":0,"to":4,"at":8}"#, "Bass plays nothing between beat 0 and 4 in “Chorus”. It plays beats 8 to 32.")

        // What was there makes way, and nothing goes past the end.
        let moved = succeed("blocks_set", #"{"track":"bass","section":"Chorus","action":"move","from":8,"to":24,"at":20}"#)
        #expect(moved.contains("It stops at the end of the section, on beat 32.") && moved.contains("Bass plays beats 20 to 32"), "\(moved)")
        refuse("blocks_set", #"{"track":"bass","at":0,"to_track":"drums"}"#, "can't play what Bass plays")
        refuse("blocks_set", #"{"track":"bass","section":"Verse","at":0,"to_section":"Chorus","action":"move","times":3}"#, "times is for copy")
        refuse("blocks_set", #"{"track":"bass","section":"Chorus","from":20}"#, "at is missing")
        refuse("blocks_set", #"{"track":"bass","section":"Chorus","from":20,"at":32}"#, "“Chorus” is over on beat 32.")

        // Another instrument with the same line.
        _ = succeed("track_add", #"{"name":"Horns","instrument":"brass","section":"Chorus","notes":[{"beats":[0],"pitches":["A4"]}]}"#)
        #expect(succeed("blocks_set", #"{"track":"bass","section":"Verse","to_track":"horns","at":0}"#).contains("for Horns to play"))
        #expect(track("Horns", in: "Verse")?.notes == bass)
        // The history counts in bars, from the start of the song on.
        let told = desk.session.steps.map(\.did).filter { $0.contains("Bass ") || $0.contains("Bass,") }
        #expect(told.suffix(4) == ["Copied Bass to bar 5", "Took out Bass, bars 5 to 6", "Moved Bass to bar 10", "Copied Bass to bar 1 for Horns"], "\(told)")
    }

    @Test func aSongOutOfALoop() {
        refuse("song_arrange", "{}", "Nothing plays yet")
        desk.session = DiscoSession.session
        let made = succeed("song_arrange")
        #expect(made.contains("It goes Intro, Verse, Chorus, Verse 2, Chorus 2, Break, Chorus 3, Outro, which takes") && desk.asked == ["play the song"], "\(made)")
        #expect(desk.form.sections.map(\.loop.length) == [32, 64, 32, 32, 32, 32, 64, 32])
        refuse("song_arrange", "{}", "The song has sections already")
        let summary = succeed("session_get")
        #expect(summary.contains("- Verse: 16 bars, beats 0 to 64; Dm7 for 8 beats"), "\(summary)")
        #expect(succeed("section_set", #"{"section":"Outro","bars":4}"#).contains("“Outro” is 4 bars long now, beats 0 to 16. "))
    }

    // MARK: - Versions

    @Test func anotherVersion() {
        desk.session = DiscoSession.session
        #expect(!succeed("session_get").contains("version"))
        #expect(succeed("version_set", #"{"name":"With brass"}"#) == "“With brass” is open now. It begins as the song is right now, and “First version” stays as it is. What you change from here on belongs to the new one.")
        _ = succeed("track_add", #"{"name":"Horns","instrument":"brass","notes":[{"beats":[0],"pitches":["A4"]}]}"#)
        #expect(succeed("session_get").contains("This is the version “With brass”. The others: “First version” (8 steps, the first 8 of them the same). version_set opens one of them."))
        refuse("version_set", #"{"name":"first version"}"#, "There is a version called “First version” already.")
        refuse("version_set", #"{"after":99}"#, "There is no step 99")
        #expect(succeed("version_set", #"{"action":"open","name":"first version"}"#).contains("“First version” is open now. A loop of 4 bars"))
        #expect(track("Horns") == nil)
        #expect(succeed("section_set", #"{"from_version":"With brass"}"#).contains("“Loop” is the one from “With brass” now. "))
        #expect(track("Horns")?.notes.count == 1)
        #expect(succeed("version_set", #"{"action":"rename","version":"With brass","name":"Loud"}"#) == "“With brass” is called “Loud” now.")
        #expect(succeed("version_set", #"{"name":"Early","after":3}"#).contains("It begins with the steps up to 3"))
        #expect(desk.session.steps.count == 3 && desk.session.versions.count == 3)
        refuse("version_set", #"{"action":"remove"}"#, "Only the person")
        desk.isBusy = true
        refuse("version_set", "{}", "singing or humming right now")
    }

    // MARK: - What the person sees

    @Test func theScreens() {
        desk.session = DiscoSession.session
        desk.pointing = "Bass, bars 1 to 4 of the song"
        #expect(succeed("session_get").contains("The person has chosen Bass, bars 1 to 4 of the song on the screen."))
        #expect(succeed("stage_set", #"{"view":"song"}"#).contains("the whole song") && succeed("stage_set", #"{"view":"sounds"}"#).contains("packs"))
        #expect(desk.asked == ["show the song", "show the sounds"])
        desk.back = 3
        #expect(succeed("session_get").contains("The person looks back at the song as it was after step 3"))
    }
}
