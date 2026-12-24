import HeliumSong

/// Every tool, and the few things to know before using them.
public enum Tools {
    public static let instructions = """
        Helium Studio is a music studio that is open on this person's Mac. They hear and see every change as you make it, so \
        this is a live performance: act first, talk little, and make one musical move at a time.

        The song is one loop of 4 bars with 4 beats each. Time is counted in beats from 0 up to 16, so bar 1 starts at 0, bar 2 \
        at 4, bar 3 at 8 and bar 4 at 12. Nothing depends on the tempo. A change starts on the next bar, so it never breaks the beat.

        Call session_get once before your first change. After that every answer tells you what changed, so there is no need to \
        read the session again unless the person changed something themselves. Independent changes can be made in parallel.

        What makes it sound good:
        - Give each track its own space: bass between D1 and D3, chords between C3 and C5, sparkle and melodies above that.
        - Follow the chords. Start a phrase on a chord tone, and lead from one chord to the next.
        - Leave gaps. Off-beats and rests make people move more than more notes do.
        - Vary velocity: strong beats near 1, ghost notes near 0.4.
        - Change one thing when asked for one thing, and keep what already works.

        When the person wants to sing or hum a line, call hum_get with listen set to true right away and say nothing first. Helium \
        counts them in, and what they hum plays the moment they stop. When they want their own voice in the song, with words, call \
        vocals_record instead. vocals_set then turns it into other voices.

        Give each change a caption of two to six words. It appears under the picture, for example "Bass walks between the chords".
        """

    public static let all: [Tool] = [
        Tool(
            name: "session_get", title: "Read the song",
            about: "Reads the song: tempo, chords, tracks with their instrument, mix and effects, and the numbered steps that led here. Ask for the notes only when you need them to write something that fits.",
            schema: object([
                ("detail", #"{"type":"string","enum":["summary","notes"],"description":"summary is the default. notes adds what every track plays."}"#),
                ("track", #"{"type":"string","description":"Only the notes of this track."}"#),
            ]),
            isReadOnly: true
        ),
        Tool(
            name: "session_new", title: "Start a new song",
            about: "Opens an empty song and starts playing it. The song that was open is kept, and the person can open it again from the Song menu. Use it only when they want to start over or make something new.",
            schema: object([
                ("title", #"{"type":"string","description":"A short name for the song."}"#),
                ("bpm", #"{"type":"number","description":"Beats per minute, 40 to 240. 122 if you leave it out."}"#),
            ], required: ["title"])
        ),
        Tool(
            name: "track_add", title: "Add a track",
            about: "Adds a track with an instrument, its notes, and its place in the mix. There is room for 7 tracks, and one more for a voice.\n\nInstruments: " + Instrument.played.map { "\($0.name) (\($0.about))" }.joined(separator: "; ") + ".",
            schema: object([
                ("name", #"{"type":"string","description":"What to call it, such as Bass or Strings."}"#),
                ("instrument", choice(Instrument.played.map(\.name))),
                ("notes", notes),
                ("repeat_every", repeatEvery),
                ("level", level),
                ("pan", pan),
                ("effects", #"{"type":"object","additionalProperties":{"type":"number"},"description":"Amounts from 0 to 1 by the name of the effect, such as {\"echo\":0.4}. Every instrument comes with a little of what suits it, so most tracks need none. See effect_set."}"#),
                ("caption", caption),
            ], required: ["name", "instrument", "notes"])
        ),
        Tool(
            name: "track_update", title: "Change a track’s sound",
            about: "Changes a track's instrument, or bends its sound. The notes, mix and effects stay. See track_add for the instruments.",
            schema: object([
                ("track", track),
                ("instrument", choice(Instrument.allCases.map(\.name))),
                ("brightness", #"{"type":"number","description":"-1 is dark, 0 is as it was made, 1 is bright."}"#),
                ("attack", #"{"type":"number","description":"Seconds a note takes to start. 0.002 is a click, 0.5 swells."}"#),
                ("release", #"{"type":"number","description":"Seconds a note takes to die away."}"#),
                ("caption", caption),
            ], required: ["track"])
        ),
        Tool(
            name: "track_remove", title: "Take a track out",
            about: "Takes a track out of the song. To silence it for a while, use mix_set with mute.",
            schema: object([("track", track), ("caption", caption)], required: ["track"])
        ),
        Tool(
            name: "chords_set", title: "Set the chords",
            about: "Sets the chords of the song and plays them as held chords on the chords track, which is added if there is none. Other tracks keep their notes, so rewrite the ones that no longer fit. For a rhythm of stabs, use notes_write.",
            schema: object([
                ("chords", #"{"type":"array","description":"Played in order, and repeated until the loop of 16 beats is full.","items":{"type":"object","properties":{"name":{"type":"string","description":"Such as Dm7, Fmaj7, G, Bb6, F#m7b5, Csus4 or C/E."},"beats":{"type":"number","description":"How long it lasts. One bar is 4."}},"required":["name","beats"]}}"#),
                ("track", #"{"type":"string","description":"The track that plays them, if it isn't the one called Chords."}"#),
                ("caption", caption),
            ], required: ["chords"])
        ),
        Tool(
            name: "notes_write", title: "Write notes",
            about: "Writes the notes of a track. It replaces everything the track played, or only what starts between two beats, or adds to it.",
            schema: object([
                ("track", track),
                ("notes", notes),
                ("mode", #"{"type":"string","enum":["replace","add"],"description":"replace is the default."}"#),
                ("from", #"{"type":"number","description":"With replace: the first beat to replace. 0 if you leave it out."}"#),
                ("to", #"{"type":"number","description":"With replace: replace up to this beat. 16 if you leave it out."}"#),
                ("repeat_every", repeatEvery),
                ("caption", caption),
            ], required: ["track", "notes"])
        ),
        Tool(
            name: "effect_set", title: "Set an effect",
            about: "Sets how much of an effect a track goes through. 0 takes it off.\n\nEffects: " + Effect.allCases.map { "\($0.rawValue) (\($0.about))" }.joined(separator: "; ") + ".",
            schema: object([
                ("track", track),
                ("effect", choice(Effect.allCases.map(\.rawValue))),
                ("amount", #"{"type":"number","description":"0 to 1. Around 0.3 is subtle and 0.7 is plenty."}"#),
                ("caption", caption),
            ], required: ["track", "effect", "amount"])
        ),
        Tool(
            name: "mix_set", title: "Set the mix",
            about: "Sets a track's volume, its place between left and right, and whether it is heard.",
            schema: object([
                ("track", track),
                ("level", level),
                ("pan", pan),
                ("mute", #"{"type":"boolean","description":"true silences the track until false brings it back."}"#),
                ("solo", #"{"type":"boolean","description":"true mutes every other track, false brings them all back."}"#),
                ("caption", caption),
            ], required: ["track"])
        ),
        Tool(
            name: "tempo_set", title: "Set the tempo",
            about: "Changes how fast the song goes.",
            schema: object([("bpm", #"{"type":"number","description":"Beats per minute, 40 to 240."}"#), ("caption", caption)], required: ["bpm"])
        ),
        Tool(
            name: "playback_set", title: "Play or pause",
            about: "Plays or pauses the song. The first change to a song starts it, so this is only needed when the person asks for it.",
            schema: object([("action", #"{"type":"string","enum":["play","pause","start_over"],"description":"start_over plays the session from its first step, adding one step each time round the loop."}"#)], required: ["action"])
        ),
        Tool(
            name: "stage_set", title: "Show the stage, the studio or the projector",
            about: "Chooses what the person sees, in the window and on the wall. The stage is the song as a ring of light, or in another look. The studio is the same song as a timeline, with the tracks one above the other, where they can move notes by hand. A projector or any second screen can show the stage at the same time, over the whole screen and without controls. Use this when they ask to see something, and leave it alone otherwise. It changes nothing in the song.\n\nLooks:" + Look.allCases.map { "\n- \($0.rawValue): \($0.about)" }.joined(),
            schema: object([
                ("view", #"{"type":"string","enum":["stage","studio","projector"],"description":"What the window on the Mac shows. projector is where they fit the picture to their wall by dragging its corners."}"#),
                ("track", #"{"type":"string","description":"The name of a track to open in the studio, so that they can read and edit its notes. Without it, no track is open."}"#),
                ("look", choice(Look.allCases.map(\.rawValue) + ["next", "previous"], "How the song is drawn on the stage and on the wall. next and previous go through all of them.")),
                ("project", #"{"type":"boolean","description":"true puts the stage on the projector, and false takes it off."}"#),
                ("brightness", #"{"type":"number","description":"How bright the picture on the wall is, 0.4 to 1.8. 1 is as designed."}"#),
                ("motion", #"{"type":"number","description":"How much the picture on the wall moves with the music, 0 to 1.5. 1 is as designed, and 0 is calm."}"#),
            ])
        ),
        Tool(
            name: "undo", title: "Undo a step",
            about: "Leaves a step out of the song, or puts it back. The steps after it stay. Without a step it undoes the last one. When someone says \"undo the piano\", they usually mean the step that added it.",
            schema: object([
                ("step", #"{"type":"integer","description":"The number of the step, from session_get or from the answer that made it."}"#),
                ("on", #"{"type":"boolean","description":"true puts the step back. false is the default."}"#),
            ])
        ),
        Tool(
            name: "voice_next", title: "Listen to the person",
            about: "Waits for the next thing the person says to Helium Studio, and returns it as text with the song as it is by then. Use it when they want to talk to you while they play: make the change they ask for, then call it again. It returns without a sentence when nobody has spoken for a while.",
            schema: object([("wait_seconds", #"{"type":"number","description":"How long to wait, 1 to 50. 50 if you leave it out."}"#)]),
            isReadOnly: true
        ),
        Tool(
            name: "hum_get", title: "Listen to a hum",
            about: "Listens while the person hums a melody, or reads the last one they hummed.\n\nWith listen, Helium counts them in, listens for one time round the loop, and puts the melody on a track by itself, as a step. It answers when they are done, which takes about 15 seconds. Without listen, it gives you the notes of the last hum and changes nothing. Use that to read it again with another feel, or to give it to another instrument with notes_write.",
            schema: object([
                ("listen", #"{"type":"boolean","description":"true when the person is about to hum. false is the default."}"#),
                ("track", #"{"type":"string","description":"The track it is for. With listen, a track by that name is changed, or added if there is none. Lead if you leave it out. The notes are moved by whole octaves to where that track plays."}"#),
                ("feel", #"{"type":"string","enum":["tight","natural","loose"],"description":"How closely the notes keep to the beat. tight puts them on the grid and is the default, natural leaves some of how it was sung, loose leaves all of it."}"#),
            ])
        ),
        Tool(
            name: "vocals_record", title: "Record the person singing",
            about: "Records the person's own voice for one time round the loop, and plays it with the song from then on. Helium counts them in, takes the music out of the recording if the microphone hears it, and adds it as a step. It answers when they are done, which takes about 15 seconds. Call it right away and say nothing first.",
            schema: object([
                ("track", #"{"type":"string","description":"A recorded voice to sing again, or a new name for one more voice. Vocals if you leave it out."}"#),
            ])
        ),
        Tool(
            name: "vocals_set", title: "Change a recorded voice",
            about: "Turns a recorded voice into another one, or moves it. The recording itself is kept, so everything can be taken back. Effects, level and plug-ins work on it like on any track.\n\nVoices: " + Voice.allCases.map { "\($0.rawValue) (\($0.about))" }.joined(separator: "; ") + ".",
            schema: object([
                ("track", #"{"type":"string","description":"Which voice. It can be left out if there is only one."}"#),
                ("voice", choice(Voice.allCases.map(\.rawValue))),
                ("shift", #"{"type":"number","description":"Semitones up or down, -24 to 24, on top of what the voice does. Only 12 and -12 stay in the key for sure."}"#),
                ("delay_ms", #"{"type":"number","description":"Plays it this much later, or earlier below 0, when it doesn't sit on the beat. -500 to 500."}"#),
                ("clean", #"{"type":"boolean","description":"true leaves out the music and the room that the microphone heard. false plays the whole recording."}"#),
                ("caption", caption),
            ])
        ),
        Tool(
            name: "plugins_find", title: "Look for plug-ins",
            about: "Lists the Audio Unit effects that are installed on this Mac. Use it when the person asks for one, or for something the effects of Helium can't do.",
            schema: object([("search", #"{"type":"string","description":"Words from the name or the maker, such as reverb."}"#)]),
            isReadOnly: true
        ),
        Tool(
            name: "plugin_set", title: "Use a plug-in",
            about: "Puts an Audio Unit effect on a track, changes its parameters, switches it off, or takes it away. A track can have several, and its sound goes through them in the order they were added. With only a track and a plug-in it adds it, or lists the parameters of one that is there already. The person can also open the plug-in's own window from the track.",
            schema: object([
                ("track", track),
                ("plugin", #"{"type":"string","description":"The name of the plug-in, from plugins_find."}"#),
                ("parameters", #"{"type":"object","description":"What to set, by the names of the parameters, such as {\"Dry/Wet Mix\":30}.","additionalProperties":{"type":["number","string","boolean"]}}"#),
                ("search", #"{"type":"string","description":"Lists only the parameters with this in their name."}"#),
                ("on", #"{"type":"boolean","description":"false lets the sound pass by it, until true."}"#),
                ("remove", #"{"type":"boolean","description":"true takes it off the track."}"#),
                ("caption", caption),
            ], required: ["track", "plugin"])
        ),
    ]

    /// These wait for the person or for something to load, and other calls can come in meanwhile.
    public static func waits(_ tool: String) -> Bool { ["voice_next", "hum_get", "vocals_record", "plugin_set"].contains(tool) }

    /// What the agent that Helium starts gets to see. It is handed every sentence, so it doesn't have to wait for one.
    public static let forPartner = all.filter { $0.name != "voice_next" }

    /// Set for the helper when Helium starts the agent. Its value doesn't matter.
    public static let partnerVariable = "HELIUM_PARTNER"

    // MARK: - Arguments that several tools share

    private static let track = #"{"type":"string","description":"The name of the track."}"#
    private static let caption = #"{"type":"string","description":"Two to six words that say what changed, shown under the picture."}"#
    private static let level = #"{"type":"number","description":"In decibels, -40 to 12. 0 is as the instrument was made, which suits most songs. 3 is a clear step."}"#
    private static let pan = #"{"type":"number","description":"-1 is left, 0 is the middle, 1 is right."}"#
    private static let repeatEvery = #"{"type":"number","description":"Write one bar and pass 4 to repeat it through the loop, or 8 to repeat two bars. Every note must start before this beat."}"#
    private static let notes = #"""
        {"type":"array","description":"Each entry is one of two things. For drums and chords: beats and pitches, where all the pitches play together at each of the beats. For melodies and bass lines: line, with one pitch after another.","items":{"type":"object","properties":{\#
        "beats":{"type":"array","items":{"type":"number"},"description":"When it is played, in beats from 0 up to 16. 0.5 is an eighth note and 0.25 a sixteenth."},\#
        "pitches":{"type":"array","items":{"type":"string"},"description":"Note names such as D2, F#3 or Bb4, where C4 is middle C. For a kit: kick, snare, clap, hat, open hat, tom, low tom, high tom, rim, cowbell, crash. Leave it out for tambourine and shaker."},\#
        "line":{"type":"array","items":{"type":"string"},"description":"One pitch for each step of the grid. \".\" is a rest, and \"-\" holds the note before it. [\"A4\",\"-\",\".\",\"C5\"] is an eighth note, a sixteenth rest and a sixteenth note. \"C5 E5\" plays both."},\#
        "grid":{"type":"number","description":"With line: the beats from one step to the next. 0.25 if you leave it out."},\#
        "from":{"type":"number","description":"With line: the beat it starts on. 0 if you leave it out."},\#
        "velocities":{"type":"array","items":{"type":"number"},"description":"How hard each of the beats, or each step of the line, is played, when that changes. They start again when they run out, so [1,0.5] accents every other one."},\#
        "repeat_every":{"type":"number","description":"Repeats this entry alone, so a kick on every beat is beats [0] with repeat_every 1."},\#
        "length":{"type":"number","description":"In beats. If you leave it out, 0.25, or as long as the line says. Drums ring for as long as they do."},\#
        "velocity":{"type":"number","description":"How hard, 0 to 1. 0.8 if you leave it out."}}}}
        """#

    private static func choice(_ names: [String], _ about: String? = nil) -> String {
        #"{"type":"string","enum":[\#(names.map { "\"\($0)\"" }.joined(separator: ","))]\#(about.map { #","description":"\#($0)""# } ?? "")}"#
    }

    private static func object(_ properties: [(String, String)], required: [String] = []) -> String {
        let list = properties.map { "\"\($0)\":\($1)" }.joined(separator: ","), needed = required.map { "\"\($0)\"" }.joined(separator: ",")
        return #"{"type":"object","properties":{\#(list)},"required":[\#(needed)]}"#
    }
}
