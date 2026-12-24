import HeliumAgent
import HeliumSong
import Testing
@testable import HeliumTalk

@Suite struct PhraseTests {
    private var disco: Session { DiscoSession.session }

    private func use(_ sentence: String, in session: Session? = nil, turn: Int = 0) -> String? {
        guard case .use(let tool, let arguments) = Phrases.order(for: sentence, in: session ?? disco, turn: turn) else { return nil }
        let words = ["view", "track", "look", "action", "level", "bpm", "mute", "solo", "step", "on", "project", "mode", "section", "place", "rest", "play"].compactMap { name -> String? in
            guard let value = arguments[name] else { return nil }
            if case .bool(let flag) = value { return "\(name)=\(flag)" }
            return "\(name)=\(value.text ?? value.list?.compactMap(\.text).joined(separator: ",") ?? "?")"
        }
        return ([tool] + words).joined(separator: " ")
    }

    @Test(arguments: [
        ("Mute the drums.", "mix_set track=Drums mute=true"),
        ("Hey Helium, could you mute the drums, please?", "mix_set track=Drums mute=true"),
        ("Turn the tambourine off", "mix_set track=Tambourine mute=true"),
        ("no drums for now", "mix_set track=Drums mute=true"),
        ("Without the base", "mix_set track=Bass mute=true"),
        ("Solo the bass line", "mix_set track=Bass solo=true"),
        ("just the drums", "mix_set track=Drums solo=true"),
        ("Just mute the drums", "mix_set track=Drums mute=true"),
        ("drums only", "mix_set track=Drums solo=true"),
        ("Everything back in", "mix_set track=Drums solo=false"),
        ("bring it all back", "mix_set track=Drums solo=false"),
        ("Make the bass a bit louder", "mix_set track=Bass level=2"),
        ("Turn up the piano", "mix_set track=Piano level=3"),
        ("Turn the arp down a lot", "mix_set track=Arpeggiator level=-6"),
        ("more bass", "mix_set track=Bass level=3"),
        ("a little less organ", "mix_set track=Chords level=-2"),
        ("Lose the tambourine", "track_remove track=Tambourine"),
        ("Take the lead out", "track_remove track=Lead"),
        ("A bit faster, please.", "tempo_set bpm=126"),
        ("Slow it down", "tempo_set bpm=113"),
        ("make it much slower", "tempo_set bpm=104"),
        ("Set the tempo to 128", "tempo_set bpm=128"),
        ("Make it 118 BPM", "tempo_set bpm=118"),
        ("120 beats per minute", "tempo_set bpm=120"),
        ("stop", "playback_set action=pause"),
        ("Stop the music!", "playback_set action=pause"),
        ("Play", "playback_set action=play"),
        ("Play it from the top", "playback_set action=start_over"),
        ("play it again", "playback_set action=start_over"),
        ("Undo that", "undo"),
        ("Show me the timeline", "stage_set view=studio"),
        ("Go back to the ring", "stage_set view=stage look=ring"),
        ("Show me the stage", "stage_set view=stage"),
        ("Can you open the studio?", "stage_set view=studio"),
        ("Show me the bass", "stage_set view=studio track=Bass"),
        ("Let me see the notes of the piano", "stage_set view=studio track=Piano"),
        ("Open the lead track", "stage_set view=studio track=Lead"),
        ("Show me the projector", "stage_set view=projector"),
        ("Put it on the wall", "stage_set project=true"),
        ("Turn on the projector, please", "stage_set project=true"),
        ("Throw the ring onto the TV", "stage_set project=true"),
        ("Turn the projector off", "stage_set project=false"),
        ("take it off the wall", "stage_set project=false"),
        ("Show me the orb", "stage_set look=orb"),
        ("Okay, now switch to the Aurora look, please", "stage_set look=aurora"),
        ("Let me see the northern lights", "stage_set look=aurora"),
        ("Change it to pixel art", "stage_set look=pixel"),
        ("Bloom", "stage_set look=bloom"),
        ("Bring back the ring", "stage_set look=ring"),
        ("Change the look to Dream", "stage_set look=dream"),
        ("Next look", "stage_set look=next"),
        ("Show me another look", "stage_set look=next"),
        ("change the look", "stage_set look=next"),
        ("Go back to the last look", "stage_set look=previous"),
    ])
    func itKnows(_ sentence: String, _ wanted: String) {
        #expect(use(sentence) == wanted)
    }

    @Test(arguments: [
        ("Let me hum a melody", nil), ("I'll hum it", nil), ("I want to hum something.", nil), ("Hum", nil), ("Okay, let me sing you a new tune", nil),
        ("I'll sing it to you", nil), ("Let me hum the bass line", "Bass"), ("can I hum the lead", "Lead"),
    ] as [(String, String?)])
    func itListensToAHum(_ sentence: String, _ track: String?) {
        #expect(Phrases.order(for: sentence, in: disco) == .hum(track: track))
    }

    @Test(arguments: [
        ("Let me sing", nil, false), ("I want to sing something", nil, false), ("Let me sing over it", nil, false), ("Record my vocals", nil, false), ("record my voice, please", nil, false),
        ("I'd like to record myself singing", nil, false), ("Record another voice", nil, true), ("let me add a second voice", nil, true), ("Record the vocals again", nil, false),
    ] as [(String, String?, Bool)])
    func itRecordsAVoice(_ sentence: String, _ track: String?, _ isAnother: Bool) {
        #expect(Phrases.order(for: sentence, in: disco) == .sing(track: track, isAnother: isAnother))
    }

    @Test func itTurnsAVoiceIntoAnother() {
        func voice(_ sentence: String, in session: Session) -> String? {
            guard case .use("vocals_set", let arguments) = Phrases.order(for: sentence, in: session) else { return nil }
            return [arguments["track"], arguments["voice"]].compactMap { $0?.text }.joined(separator: " ")
        }
        var session = disco
        #expect(voice("Make it a choir", in: session) == nil)
        session.add(did: "Added your voice", [.add(.vocals, Track(name: "Vocals", Vocal(take: "one")))])
        for (sentence, wanted) in [
            ("Make my voice a robot", "robot"), ("Turn it into a choir", "choir"), ("Make the vocals sound like helium", "helium"), ("give me a deep voice", "deep"),
            ("Use the whisper voice", "whisper"), ("Turn my singing into harmonies", "harmony"), ("Make the vocals auto-tuned", "tuned"), ("Give me my natural voice back", nil),
        ] { #expect(voice(sentence, in: session) == wanted.map { "Vocals \($0)" }, "\(sentence): \(voice(sentence, in: session) ?? "nothing")") }
        #expect(use("Mute my voice", in: session) == "mix_set track=Vocals mute=true")
        #expect(use("Make the vocals louder", in: session) == "mix_set track=Vocals level=3")
        #expect(Phrases.order(for: "record my vocals over again", in: session) == .sing(track: "Vocals", isAnother: false))
        #expect(voice("Make the bass a robot", in: session) == nil)
        session.add(did: "Added another voice", [.add(.lead, Track(name: "Backing vocals", Vocal(take: "two")))])
        #expect(voice("Make it a choir", in: session) == "Backing vocals choir")
        // With two of them, my voice is the last one.
        #expect(voice("Make my voice a choir", in: session) == "Backing vocals choir")
        #expect(use("mute my voice", in: session) == "mix_set track=Backing vocals mute=true")
        #expect(use("mute the vocals", in: session) == "mix_set track=Vocals mute=true")
        session.add(did: "Muted", [.mute(.lead, true)])
        #expect(Phrases.order(for: "mute my voice", in: session) == .nothingToDo("Backing vocals: already muted"))
        #expect(use("unmute my voice", in: session) == "mix_set track=Backing vocals mute=false")
    }

    @Test(arguments: ["Sing it again", "Let me sing it again", "I want to sing it again", "sing my part again", "let me record that again"])
    func onceMoreMeansWhatWasSungBefore(_ sentence: String) {
        #expect(Phrases.order(for: sentence, in: disco) == .hum(track: nil))
        var session = disco
        session.add(did: "Added your voice", [.add(.vocals, Track(name: "Vocals", Vocal(take: "one")))])
        #expect(Phrases.order(for: sentence, in: session) == .sing(track: nil, isAnother: false))
        #expect(Phrases.order(for: "let me hum it again", in: session) == .hum(track: nil))
    }

    /// Verse, Chorus twice, Verse, Verse 2, Pre-Chorus, Chorus.
    private var song: Session {
        var session = disco
        session.add(did: "Sections", [.renameSection(1, "Verse"), .addSection(2, name: "Chorus", like: 1), .addSection(3, name: "Verse 2", like: 1), .addSection(4, name: "Pre-Chorus", like: 1)])
        session.add(did: "An order", [.order([.init(1), .init(2, times: 2), .init(1), .init(3), .init(4), .init(2)])])
        return session
    }

    @Test(arguments: [
        ("Play the whole song", "playback_set action=start_over mode=song"),
        ("Let me hear the full song from the top, please", "playback_set action=start_over mode=song"),
        ("Play it all the way through", "playback_set action=start_over mode=song"),
        ("play the song from start to finish", "playback_set action=start_over mode=song"),
        ("Go back to the beginning", "playback_set action=start_over"),
        ("Loop the chorus", "playback_set action=play mode=loop section=Chorus"),
        ("Hey Helium, can you loop this?", "playback_set action=play mode=loop"),
        ("Loop this part", "playback_set action=play mode=loop"),
        ("repeat the pre-chorus", "playback_set action=play mode=loop section=Pre-Chorus"),
        ("Stay here", "playback_set action=play mode=loop"),
        ("Stay on the chorus", "playback_set action=play mode=loop section=Chorus"),
        ("Stop looping", "playback_set action=play mode=song"),
        ("okay, go on", "playback_set action=play mode=song"),
        ("Move on with the song", "playback_set action=play mode=song"),
        ("Go to the chorus", "playback_set action=play section=Chorus"),
        ("Take me back to the verse", "playback_set action=play section=Verse"),
        ("Play the chorus again", "playback_set action=play section=Chorus"),
        ("Let me hear verse two", "playback_set action=play section=Verse 2"),
        ("Play verse one", "playback_set action=play section=Verse"),
        ("jump to the second verse", "playback_set action=play section=Verse 2"),
        ("Jump to the second chorus", "playback_set action=play place=6"),
        ("Play the last chorus", "playback_set action=play place=6"),
        ("Loop the last chorus", "playback_set action=play mode=loop place=6"),
        ("skip to the next chorus", "playback_set action=play place=2"),
        ("Play from the chorus", "playback_set action=play mode=song section=Chorus"),
        ("take it from the second verse", "playback_set action=play mode=song section=Verse 2"),
        ("Go on from here", "playback_set action=play mode=song"),
        ("Next part", "playback_set action=play place=2"),
        ("Move on to the next section", "playback_set action=play place=2"),
        ("Skip this part", "playback_set action=play place=2"),
        ("No drums in the chorus", "section_set section=Chorus rest=Drums"),
        ("Take the bass line out of verse two", "section_set section=Verse 2 rest=Bass"),
        ("Mute the drums here", "section_set section=Verse rest=Drums"),
        ("turn the piano off in this part", "section_set section=Verse rest=Piano"),
        ("mute the drums", "mix_set track=Drums mute=true"),
        ("play it again", "playback_set action=start_over"),
    ])
    func itFindsItsWayThroughASong(_ sentence: String, _ wanted: String) {
        #expect(use(sentence, in: song) == wanted)
    }

    @Test func itKnowsWhereInTheSongItIs() {
        var session = song
        #expect(use("next part", in: session, turn: 2) == "playback_set action=play place=4" && use("the previous part", in: session, turn: 2) == "playback_set action=play place=2")
        #expect(use("the next chorus", in: session, turn: 1) == nil && use("go to the next chorus", in: session, turn: 1) == "playback_set action=play place=6")
        #expect(Phrases.order(for: "Next section", in: session, turn: 5) == .nothingToDo("This is the last part"))
        #expect(Phrases.order(for: "go back one section", in: session) == .nothingToDo("This is the first part"))
        #expect(use("Mute the drums in this section", in: session, turn: 5) == "section_set section=Chorus rest=Drums")
        #expect(Phrases.order(for: "Bring the drums back in the chorus", in: session) == .nothingToDo("Drums: already in Chorus"))
        session.add(did: "No drums", [Change.rest(.drums, true).within(2)])
        #expect(Phrases.order(for: "No drums in the chorus", in: session) == .nothingToDo("Drums: already silent in Chorus"))
        #expect(use("Bring the drums back in the chorus", in: session) == "section_set section=Chorus play=Drums")
        #expect(Set(["Chorus", "Verse 2", "Tambourine", "outro"]).isSubset(of: Phrases.expected(in: session.form)))
    }

    /// Two verses at once, one of the times that a chorus comes, or a part that the song doesn't have.
    @Test func itLeavesUnclearSectionsToTheAgent() {
        for sentence in [
            "No drums in the verses", "No drums in the last chorus", "Play the bridge", "Loop the bridge", "Go to verse 4", "play the fourth chorus", "Play the piano part from the chorus", "Add a chorus",
            "the chorus", "Loop the chorus twice", "Drop the drums in the chorus", "Make the chorus louder", "Play the chorus without the drums", "Start with the chorus",
        ] { #expect(Phrases.order(for: sentence, in: song) == nil, "\(sentence)") }
        for sentence in ["Loop the chorus", "Next part", "Stop looping", "go on", "No drums here"] { #expect(Phrases.order(for: sentence, in: disco) == nil, "\(sentence)") }
        #expect(use("Play the whole song") == "playback_set action=play" && use("Loop it") == "playback_set action=play")
        var single = disco
        single.add(did: "Copied", [.addSection(2, name: "Chorus", like: 1), .renameSection(1, "Verse 1")])
        #expect(use("No drums in the verse", in: single) == "section_set section=Verse 1 rest=Drums" && use("no drums in the choruses", in: single) == "section_set section=Chorus rest=Drums")
        #expect(use("go to the first verse", in: single) == "playback_set action=play place=1" && use("go to verse 1", in: single) == "playback_set action=play section=Verse 1")
    }

    @Test func theBassIsNoBase() {
        #expect(Phrases.corrected("Make the base livelier.") == "Make the bass livelier.")
        #expect(Phrases.corrected("Base, cords and a new baseline!") == "Bass, chords and a new bass line!")
        #expect(Phrases.corrected("a basement  record") == "a basement  record")
        #expect(Phrases.expected(in: disco.form).contains("Tambourine"))
    }

    @Test(arguments: [
        ("At a cowbell.", "Add a cowbell."), ("and some strings in the chorus", "add some strings in the chorus"), ("I a high hat on the off-beats", "Add a hi-hat on the off-beats"),
        ("Disco chords in the minor.", "Disco chords in D minor."), ("The organ, no weight, the piano", "The organ, no wait, the piano"), ("I won’t the bus louder", "I want the bass louder"), ("And do that.", "Undo that."),
        ("The cake and the leg on the of beats", "The kick and the lead on the off-beats"), ("More codes and some river in the course", "More chords and some reverb in the chorus"), ("I wanted to sound more likely ballad", "I want it to sound more like a ballad"),
    ]) func theEarHasItsHabits(heard: String, said: String) { #expect(Phrases.corrected(heard) == said) }

    @Test(arguments: ["At the end, add a clap", "At some point the drums come in", "at a slower tempo", "And do that again in the chorus", "Move it to the minor key", "I won’t do that", "Play it in the minor version", "a high voice", "Send it to the drum bus", "Of course", "A song about a birthday cake", "It sounds like a river", "Most likely in the chorus"])
    func whatMakesSenseStays(sentence: String) { #expect(Phrases.corrected(sentence) == sentence) }

    @Test func someWordsAreNeverTheLast() {
        for sentence in ["Add a", "Make the", "Drums and", "Let’s", "a piano with"] { #expect(Phrases.isOpen(sentence), "\(sentence)") }
        for sentence in ["Turn the drums on", "Give me a little more", "bring it back in", ""] { #expect(!Phrases.isOpen(sentence), "\(sentence)") }
    }

    /// These need ears, taste, or a guess, so they are for the agent.
    @Test(arguments: [
        "Make the bass livelier", "Add a house piano on the off-beats", "Mute the drums and add a clap", "Mute the violin", "Drop the bass", "Play something sad", "128", "Make it 300 BPM",
        "Make it look like a flower", "Add a dream pad", "What's playing right now?", "Undo the piano", "louder", "the drums", "", "Bring back the drums", "More reverb on the piano", "Stop the piano after two bars",
    ])
    func itLeavesTheRest(_ sentence: String) {
        #expect(Phrases.order(for: sentence, in: disco) == nil)
    }

    @Test func itKnowsWhatIsMutedAndWhatWasUndone() {
        var session = disco
        session.add(did: "Muted Drums", [.mute(.drums, true)])
        #expect(use("Bring back the drums", in: session) == "mix_set track=Drums mute=false")
        #expect(use("drums back in", in: session) == "mix_set track=Drums mute=false")
        #expect(use("Mute the drums", in: session) == nil)
        #expect(use("Redo", in: session) == nil)
        let last = session.steps.last!.id
        session.setStep(last, isOn: false)
        #expect(use("Put that back", in: session) == "undo step=\(last) on=true")
        #expect(Phrases.order(for: "Never mind", in: session) == .neverMind)
    }

    @Test func itHearsWhichTracksASentenceIsAbout() {
        let song = disco.song
        #expect(Phrases.tracks(in: "Make the bass line follow the kick, and thin out the organ", of: song).map(\.name) == ["Bass", "Chords"])
        #expect(Phrases.tracks(in: "Add strings", of: song).isEmpty)
        var two = song
        two.apply(.add(.lead, Track(name: "Rhodes", instrument: .electricPiano)))
        two.apply(.remove(.piano))
        two.apply(.add(.piano, Track(name: "Stabs", instrument: .housePiano)))
        #expect(Phrases.find("piano", in: two) == nil)
        #expect(Phrases.find("house piano", in: two)?.name == "Stabs")
    }
}
