import HeliumAgent
import HeliumSong
import Testing
@testable import HeliumTalk

@Suite struct PhraseTests {
    private var disco: Session { DiscoSession.session }

    private func use(_ sentence: String, in session: Session? = nil) -> String? {
        guard case .use(let tool, let arguments) = Phrases.order(for: sentence, in: session ?? disco) else { return nil }
        let words = ["view", "track", "look", "action", "level", "bpm", "mute", "solo", "step", "on", "project"].compactMap { name -> String? in
            guard let value = arguments[name] else { return nil }
            if case .bool(let flag) = value { return "\(name)=\(flag)" }
            return "\(name)=\(value.text ?? "?")"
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

    @Test func theBassIsNoBase() {
        #expect(Phrases.corrected("Make the base livelier.") == "Make the bass livelier.")
        #expect(Phrases.corrected("Base, cords and a new baseline!") == "Bass, chords and a new bass line!")
        #expect(Phrases.corrected("a basement  record") == "a basement  record")
        #expect(Phrases.expected(in: disco.song).contains("Tambourine"))
    }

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
