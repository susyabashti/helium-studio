import HeliumSong

/// Every tool, and the few things to know before using them.
public enum Tools {
    /// For agents that people start themselves. Codex may go by the first 512 characters alone, and Claude Code cuts off what comes
    /// after 4,096.
    public static let instructions = instructions(plainWords)
    /// For the one that Helium starts. Its briefing has the rest.
    public static let instructionsForPartner = instructions()

    private static func instructions(_ more: String...) -> String {
        ([basics] + more + [craft]).joined(separator: "\n\n")
    }

    private static let basics = """
        Helium Studio is a music studio that is open on this person's Mac. They hear and see every change as you make it, so \
        this is a live performance: act first, talk little, and make one musical move at a time. Call session_get once before your \
        first change. Say what you did in everyday words.

        Time is counted in beats, from 0 at the start of a section. A bar has 4 beats, so bar 3 starts at 8, at any \
        speed. A song starts as a loop of 4 bars, beats 0 to 16, and can be as long as it needs: section_set sets the bars. What you \
        change is heard from the next bar on, and all that belongs to one request is heard and undone together. Every answer tells you \
        what changed, so read the session again only if the person changed something. Independent changes can be made in parallel.

        A loop can become a song with sections, such as verses. Each has its own length, notes and chords. Instruments, mix and effects \
        are for the whole song. Name the section you mean, because the song moves on while you work. session_get says what they have \
        chosen on the screen, which is what “this” means.
        """

    private static let craft = """
        What makes it sound good:
        - Give each track its own space: bass between D1 and D3, chords between C3 and C5, sparkle and melodies above that.
        - Follow the chords. Start a phrase on a chord tone, and lead from one chord to the next.
        - Leave gaps. Off-beats and rests make people move more than more notes do.
        - Vary velocity: strong beats near 1, ghost notes near 0.4.
        - Change one thing when asked for one thing, and keep what already works.
        - For a whole song, use song_arrange on a good loop, or section_add. Then let the sections differ: less in the intro and the \
        verse, everything and something new in the chorus, a break before the last one.
        - For a bold idea, start a version with version_set, so that the old one stays.

        When the person wants to hum a line, call hum_get with listen set to true right away and say nothing first. For their own \
        voice in the song, with words, call vocals_record instead. vocals_set then turns it into other voices.

        If no instrument is what they mean, make the sound from nothing with sound_make, and try again until it fits.

        For a voice, or a recording of something real, use audio_add with a file they name, or one from the web that everybody may \
        use, such as Creative Commons, in the tempo and key of the song if you can.

        session_get says when they dropped a recording for you. Listen to it with reference_get first.

        Give each change a caption of two to six words.
        """

    public static let all: [Tool] = [
        Tool(
            name: "session_get", title: "Read the song",
            about: "Reads the song: tempo, sections and their order, chords, tracks with their instrument, mix and effects, and the last of the numbered steps that led here. Ask for the notes only when you need them to write something that fits.",
            schema: object([
                ("detail", #"{"type":"string","enum":["summary","notes","steps"],"description":"summary is the default. notes adds what every track plays, and steps lists all steps from the first one on."}"#),
                ("track", #"{"type":"string","description":"Only the notes of this track, or all about its sound file."}"#),
                ("section", section),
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
            about: "Adds a track with an instrument, its notes, and its place in the mix. There is room for \(Lane.count) tracks. In a song with sections, it plays in the one you name, and has nothing to play in the others yet.\n\nInstruments: " + Instrument.played.map { "\($0.name) (\($0.about))" }.joined(separator: "; ") + ". And every sound that was made with sound_make, by its name.",
            schema: object([
                ("name", #"{"type":"string","description":"What to call it, such as Bass or Strings."}"#),
                ("instrument", #"{"type":"string","description":"One of the instruments above, or the name of a sound from sounds_get."}"#),
                ("notes", notes),
                ("repeat_every", repeatEvery),
                ("section", section),
                ("level", level),
                ("pan", pan),
                ("effects", #"{"type":"object","additionalProperties":{"type":"number"},"description":"Amounts from 0 to 1 by the name of the effect, such as {\"echo\":0.4}. Every instrument comes with a little of what suits it, so most tracks need none. See effect_set."}"#),
                ("caption", caption),
            ], required: ["name", "instrument", "notes"])
        ),
        Tool(
            name: "track_update", title: "Change a track’s sound",
            about: "Changes a track's instrument, or bends its sound, in all sections. The notes, mix and effects stay. See track_add for the instruments.\n\nWhat can be heard: another instrument is always a big change. With brightness, 0.3 up or down is a clear step for bright sounds and a very large one for drums, and soft ones such as warm pad, organ and analog bass need 0.6. Electric piano, marimba, bell, sub bass and bass guitar hardly answer to it, and trumpet and rock guitar only a little, so play them an octave lower or higher, or take another instrument. A sub bass is hardly there on small speakers, however loud it is, and an analog bass is.",
            schema: object([
                ("track", track),
                ("instrument", #"{"type":"string","description":"One of the instruments in track_add, or the name of a sound from sounds_get."}"#),
                ("brightness", #"{"type":"number","description":"-1 is dark, 0 is as it was made, 1 is bright."}"#),
                ("attack", #"{"type":"number","description":"Seconds a note takes to start. 0.002 is a click, 0.5 swells."}"#),
                ("release", #"{"type":"number","description":"Seconds a note takes to die away."}"#),
                ("caption", caption),
            ], required: ["track"])
        ),
        Tool(
            name: "track_remove", title: "Take a track out",
            about: "Takes a track out of the whole song. To silence it for a while, use mix_set with mute, and to leave it out of one section, section_set with rest.",
            schema: object([("track", track), ("caption", caption)], required: ["track"])
        ),
        Tool(
            name: "sound_make", title: "Make a new sound",
            about: makingSounds,
            schema: object([
                ("sounds", soundsSchema),
                ("track", #"{"type":"string","description":"A track that plays the first of them from the next bar on, in all sections. Leave it out to try them outside of the song first."}"#),
                ("play", #"{"type":"boolean","description":"false keeps them to yourself, to get closer before the person hears anything."}"#),
                ("caption", caption),
            ], required: ["sounds"])
        ),
        Tool(
            name: "sounds_get", title: "Look at their sounds",
            about: "Lists the sounds that they have made here: the last ideas, and those they keep in packs, which every song can use. Of a large pack it only says what kinds there are, so search in it. With sound, it gives you the recipe of one, what Helium hears in it, and the sound itself.",
            schema: object([
                ("search", #"{"type":"string","description":"Only sounds with these words in their name, their line or their pack, such as clap."}"#),
                ("sound", #"{"type":"string","description":"The name of a sound, or of a track that plays one."}"#),
                ("play", #"{"type":"boolean","description":"true plays it to the person, too."}"#),
            ]),
            isReadOnly: true
        ),
        Tool(
            name: "sound_set", title: "Change one of their sounds",
            about: "Turns the dials of a sound that was made here, renames it, keeps it in a pack or throws it away. The dials are the quickest way when somebody says darker, bigger, softer, rougher, longer or farther away. Tracks of the open song that play it change along, and other songs keep what they have. For anything the dials can't do, write another version with sound_make and like. For Helium's own instruments, use track_update and effect_set.",
            schema: object([
                ("sound", #"{"type":"string","description":"The name of the sound, or of a track that plays it."}"#),
                ("dials", dialsSchema),
                ("name", #"{"type":"string","description":"Another name for it."}"#),
                ("about", #"{"type":"string","description":"Another line about it, in everyday words."}"#),
                ("keep", #"{"type":["boolean","string"],"description":"true puts it into their pack, or give the name of a pack, which is made if there is none. Do it when they like a sound."}"#),
                ("remove", #"{"type":"boolean","description":"true throws it away. A song that plays it keeps it."}"#),
                ("play", #"{"type":"boolean","description":"true plays it to them on its own. That is the default when the dials change and no track plays it."}"#),
                ("caption", caption),
            ], required: ["sound"])
        ),
        Tool(
            name: "pack_add", title: "Take in a sample pack",
            about: "Takes in a whole pack of samples: a folder, a zip, 7z or tar file, or a SoundFont (sf2) on this Mac, or an https link to one of these. Every sound file of up to 20 seconds in it becomes a sound that tracks can play by its name, and the drums become a kit as well. Of a pack with SFZ or SoundFont instruments, every instrument does. Use it when they name a pack that they have, or when you find a free one on the web that everybody may use. For a single file, use sound_make.",
            schema: object([
                ("file", #"{"type":"string","description":"The path of a folder or a file with a pack in it, or the link to one."}"#),
                ("name", #"{"type":"string","description":"What to call the pack. Its own name if you leave it out."}"#),
                ("credit", #"{"type":"string","description":"Who made it, and the license."}"#),
            ], required: ["file"])
        ),
        Tool(
            name: "chords_set", title: "Set the chords",
            about: "Sets the chords of a section and plays them as held chords on the chords track, which is added if there is none. Other tracks keep their notes, so rewrite the ones that no longer fit. For a rhythm of stabs, use notes_write.",
            schema: object([
                ("chords", #"{"type":"array","description":"Played in order, and repeated until the section is over.","items":{"type":"object","properties":{"name":{"type":"string","description":"Such as Dm7, Fmaj7, G, Bb6, F#m7b5, Csus4 or C/E."},"beats":{"type":"number","description":"How long it lasts. One bar is 4."}},"required":["name","beats"]}}"#),
                ("track", #"{"type":"string","description":"The track that plays them, if it isn't the one called Chords."}"#),
                ("section", section),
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
                ("to", #"{"type":"number","description":"With replace: replace up to this beat. The end of the section if you leave it out."}"#),
                ("repeat_every", repeatEvery),
                ("section", section),
                ("caption", caption),
            ], required: ["track", "notes"])
        ),
        Tool(
            name: "effect_set", title: "Set an effect",
            about: "Sets how much of an effect a track goes through, in all sections. 0 takes it off.\n\nEffects: " + Effect.allCases.map { "\($0.rawValue) (\($0.about))" }.joined(separator: "; ") + ".\n\n" + """
                What can be heard:
                - lowpass depends on how bright the sound is. The first clear step is 0.3 for drums, which lose their hats, 0.4 for super saw, \
                bright lead and acoustic guitar, 0.6 for brass, poly synth, strings, acid bass and everything that real people play, 0.7 for organ, house piano, glass pluck and soft lead, and 0.8 for \
                warm pad and analog bass. Below that, nothing seems to happen. Under water, or behind a wall, is 0.8 and more on everything. \
                Electric piano, marimba, bell, sub bass and bass guitar are dark already and only get quieter.
                - reverb: every instrument comes with some, up to 0.4. 0.6 is a clearly larger room, and 1 is far away once the track is \
                turned down as well.
                - chorus makes a sound wide from 0.6 on.
                - drive makes chords and melodies thicker and rougher from 0.3 on. It flattens drums and basses, so it takes away their \
                punch. For drums that hit harder, use mix_set.
                """,
            schema: object([
                ("track", track),
                ("effect", choice(Effect.allCases.map(\.rawValue))),
                ("amount", #"{"type":"number","description":"0 to 1. What can be heard is different for each effect."}"#),
                ("caption", caption),
            ], required: ["track", "effect", "amount"])
        ),
        Tool(
            name: "mix_set", title: "Set the mix",
            about: "Sets a track's volume, its place between left and right, and whether it is heard, in all sections.\n\nThe song as a whole always comes out about as loud as other music, so only the differences between tracks count. To bring something out, or to make the drums hit harder, turn it up by 3 to 6, or turn all the others down by as much, the bass too.",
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
            name: "section_add", title: "Add a section",
            about: "Adds a section to the song, such as a chorus. It starts as a copy of another one, so that you only change what should be different. The first one makes a song with sections out of the loop, which becomes the verse.",
            schema: object([
                ("name", #"{"type":"string","description":"What to call it, such as \#(SongForm.names.dropLast().joined(separator: ", ")) or \#(SongForm.names.last!)."}"#),
                ("like", #"{"type":"string","description":"The section it starts as a copy of. The one that plays if you leave it out. none starts it with nothing to play."}"#),
                ("after", #"{"type":"string","description":"The section it comes after. It comes last if you leave it out."}"#),
                ("bars", bars),
                ("times", times),
                ("caption", caption),
            ], required: ["name"])
        ),
        Tool(
            name: "section_set", title: "Change a section",
            about: "Says how long a section is and which tracks are heard in it, lets it play the same as another one, renames it, or takes it out. Its notes and chords are changed with notes_write and chords_set. The loop that a song starts with is a section, too.",
            schema: object([
                ("section", #"{"type":"string","description":"The name of the section. The one that plays if you leave it out."}"#),
                ("bars", bars),
                ("rest", #"{"type":"array","items":{"type":"string"},"description":"Tracks that are silent in it from now on. They keep their notes."}"#),
                ("play", #"{"type":"array","items":{"type":"string"},"description":"Tracks that are heard in it again."}"#),
                ("like", #"{"type":"string","description":"Another section. The tracks in play get the same to play as there. Without play, all of them do, and the chords come along."}"#),
                ("from_version", #"{"type":"string","description":"The name of another version of the song. The section plays from now on what it does there."}"#),
                ("name", #"{"type":"string","description":"Another name for it."}"#),
                ("remove", #"{"type":"boolean","description":"true takes it out of the song."}"#),
                ("caption", caption),
            ])
        ),
        Tool(
            name: "order_set", title: "Set the order of the song",
            about: "Sets the order in which the sections are played, from start to end. The same section can come more than once. Give the whole order, because it replaces the one there is.",
            schema: object([
                ("order", #"{"type":"array","description":"Such as [{\"section\":\"Intro\"},{\"section\":\"Verse\",\"times\":2},{\"section\":\"Chorus\",\"times\":2}].","items":{"type":"object","properties":{"section":{"type":"string","description":"The name of the section."},"times":\#(times)},"required":["section"]}}"#),
                ("caption", caption),
            ], required: ["order"])
        ),
        Tool(
            name: "song_arrange", title: "Make a song of the loop",
            about: "Makes a whole song out of a loop that they like: an intro, verses, choruses, a break and an ending, each 8 or 16 bars long, with tracks that come in and leave. It is the quickest way to a first draft, and the person has the same button. Change the sections afterwards, so that no two are the same. It only works as long as the song is a single loop.",
            schema: object([("caption", caption)])
        ),
        Tool(
            name: "blocks_set", title: "Copy, move or take out what a track plays",
            about: "Changes where a track plays, without writing it again: copies a stretch of what it plays to another place, once or many times in a row, moves it, or takes it out. That works for notes, voices and sound files alike, in one section or from one to another. What was in the new place makes way. The person sees these stretches as blocks, and can drag them.\n\nFor example, bass that plays on beats 0 to 16 of 64 goes on to the end with action copy, to 16, at 16 and times 3. A track that should come in later is taken out at the start with action remove, to 16.",
            schema: object([
                ("track", track),
                ("action", #"{"type":"string","enum":["copy","move","remove"],"description":"copy is the default."}"#),
                ("from", #"{"type":"number","description":"The first beat of the stretch, in its section. 0 if you leave it out."}"#),
                ("to", #"{"type":"number","description":"The beat on which the stretch is over. The end of the section if you leave it out."}"#),
                ("section", stay),
                ("at", #"{"type":"number","description":"For copy and move: the beat it starts on in its new place."}"#),
                ("to_section", #"{"type":"string","description":"For copy and move: the section it goes to. The same one if you leave it out."}"#),
                ("to_track", #"{"type":"string","description":"For copy and move: another track that plays it, such as a second instrument for the same melody."}"#),
                ("times", #"{"type":"integer","description":"For copy: how many times in a row. 1 if you leave it out. What goes past the end of the section is left out."}"#),
                ("caption", caption),
            ], required: ["track"])
        ),
        Tool(
            name: "version_set", title: "Start or open a version",
            about: "A song can have several versions, like branches. A new one begins as a copy, and the old one stays as it was, so that both can be compared. Start one before you try something bold, or when they ask for another take on the song. session_get names the versions there are. To bring one section over from another version, use section_set with from_version.",
            schema: object([
                ("action", #"{"type":"string","enum":["new","open","rename"],"description":"new is the default."}"#),
                ("name", #"{"type":"string","description":"For new and rename: what to call it, such as Slower or With brass. For open: the version to open."}"#),
                ("after", #"{"type":"integer","description":"For new: the number of a step. The version goes on from how the song was after it. From how it is now if you leave it out."}"#),
                ("version", #"{"type":"string","description":"For rename: the version that gets the name. The one that is open if you leave it out."}"#),
            ])
        ),
        Tool(
            name: "playback_set", title: "Play, pause, or go somewhere",
            about: "Plays or pauses the song, goes to a section, and says whether that one goes round or the whole song is played. The first change to a song starts it, and a change to a section goes there, so this is only needed when the person asks for it. The whole song from the start is mode song with action start_over.",
            schema: object([
                ("action", #"{"type":"string","enum":["play","pause","start_over","replay"],"description":"play is the default. start_over begins at the first beat of a song with sections. replay shows how the song came to be: it adds one step each time round the loop."}"#),
                ("mode", #"{"type":"string","enum":["loop","song"],"description":"loop stays with one section, and song plays all of them in their order. It stays as it is if you leave it out."}"#),
                ("section", #"{"type":"string","description":"The name of a section to go to."}"#),
                ("place", #"{"type":"integer","description":"Instead of section: its place in the order, counted from 1, for one that comes several times."}"#),
            ])
        ),
        Tool(
            name: "stage_set", title: "Show the stage, the studio or the projector",
            about: "Chooses what the person sees, in the window and on the wall. The stage is the song as a ring of light, or in another look. The studio is the same song as a timeline, with the tracks one above the other, where they can move notes by hand. song is the whole song from its start to its end, where they move blocks and parts, and sounds is where they keep the sounds you make together, in packs. A projector or any second screen can show the stage at the same time, over the whole screen and without controls. Use this when they ask to see something, and leave it alone otherwise. It changes nothing in the song.\n\nLooks:" + Look.allCases.map { "\n- \($0.rawValue): \($0.about)" }.joined(),
            schema: object([
                ("view", #"{"type":"string","enum":["stage","studio","projector","song","sounds"],"description":"What the window on the Mac shows. projector is where they fit the picture to their wall by dragging its corners."}"#),
                ("track", #"{"type":"string","description":"The name of a track to open in the studio, so that they can read and edit its notes. As long as it is open, the song stays with its section. Without it, no track is open."}"#),
                ("look", choice(Look.allCases.map(\.rawValue) + ["next", "previous"], "How the song is drawn on the stage and on the wall. next and previous go through all of them.")),
                ("project", #"{"type":"boolean","description":"true puts the stage on the projector, and false takes it off."}"#),
                ("brightness", #"{"type":"number","description":"How bright the picture on the wall is, 0.4 to 1.8. 1 is as designed."}"#),
                ("motion", #"{"type":"number","description":"How much the picture on the wall moves with the music, 0 to 1.5. 1 is as designed, and 0 is calm."}"#),
            ])
        ),
        Tool(
            name: "undo", title: "Undo a step",
            about: "Leaves steps out of the song, or puts them back. The steps after them stay. Without a step it undoes everything that was done for the last request, however many steps that took, so call it once. If the last thing was a sound that you made or changed, it takes back that. To take back a single step of your own, name it. When someone says \"undo the piano\", they usually mean the step that added it.",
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
                ("section", stay),
            ])
        ),
        Tool(
            name: "vocals_record", title: "Record the person singing",
            about: "Records the person's own voice for one time round the loop, and plays it with the song from then on. Helium counts them in, takes the music out of the recording if the microphone hears it, and adds it as a step. It answers when they are done, which takes about 15 seconds. Call it right away and say nothing first.",
            schema: object([
                ("track", #"{"type":"string","description":"A recorded voice to sing again, or a new name for one more voice. Vocals if you leave it out."}"#),
                ("section", stay),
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
                ("section", section),
                ("caption", caption),
            ])
        ),
        Tool(
            name: "reference_get", title: "Listen to a recording",
            about: "Plays you the recording that the person dropped on Helium, so that you can make music from it: play it with other instruments, in another style, or write something like it. The answer has the sound itself, what Helium knows about its speed and key, and how to go about it. session_get says when there is one.",
            schema: object([
                ("from", #"{"type":"number","description":"Where to begin, in seconds, to listen to one part again. The start if you leave it out."}"#),
                ("to", #"{"type":"number","description":"Where to end, in seconds."}"#),
            ]),
            isReadOnly: true
        ),
        Tool(
            name: "audio_add", title: "Add a sound file",
            about: "Adds a sound file as a track of its own: a voice, a loop, or any other sound. It is stretched to the speed of the song, with its bars on the bars of the song, and it stays in tune. A long one runs on through the sections that follow. The answer says how long it is, how fast, in what key, and when there is something to hear in it. That can take a few seconds for a file from the web.\n\nWAV, AIFF, CAF, MP3, M4A, FLAC and WebM work, up to 10 minutes long.",
            schema: object([
                ("file", #"{"type":"string","description":"A full path on this Mac, such as ~/Downloads/vocals.wav, the https link to a sound file, or recording, for the one that they dropped on Helium for you. With the link to a web page nothing is added, but the answer lists the sound files that the page links to."}"#),
                ("name", #"{"type":"string","description":"What to call the track, such as Vocals. The name of the file if you leave it out."}"#),
                ("section", section),
                ("credit", #"{"type":"string","description":"For a file from the web: who made it and what the license is, such as \"Jane Doe, CC BY 4.0\". The person gets to see it."}"#),
                ("source", #"{"type":"string","description":"The page that says so."}"#),
            ] + clip + [("caption", caption)], required: ["file"])
        ),
        Tool(
            name: "audio_set", title: "Change a sound file",
            about: "Changes which part of a sound file a track plays, when, how fast and how high. Without anything to change it says what there is to know about the file. Its effects, level and plug-ins are those of any track.",
            schema: object([
                ("track", #"{"type":"string","description":"The track that plays it. It can be left out if there is only one."}"#),
                ("section", #"{"type":"string","description":"The name of the section it is about, or all for every one of them. If you leave it out, it is about the part that is heard now, or every part of the file if none is."}"#),
            ] + clip + [
                ("credit", #"{"type":"string","description":"Who made it and what the license is."}"#),
                ("source", #"{"type":"string","description":"The page that says so."}"#),
                ("caption", caption),
            ])
        ),
        Tool(
            name: "session_export", title: "Export the song",
            about: "Writes the finished song to a sound file in the Helium Studio folder in Music, as the person hears it now, and says where it is. Use it only when they ask for it.",
            schema: object([("format", #"{"type":"string","enum":["wav","m4a"],"description":"wav keeps everything and is the default. m4a is small enough to send."}"#)])
        ),
        Tool(
            name: "plugins_find", title: "Look for plug-ins",
            about: "Lists the Audio Unit plug-ins that are installed on this Mac: effects for tracks, and instruments that sound_make can use. Use it when the person asks for one, or for something Helium can't do. If only one instrument matches, you also get its presets.",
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
    public static func waits(_ tool: String) -> Bool { ["voice_next", "hum_get", "vocals_record", "plugins_find", "plugin_set", "audio_add", "audio_set", "session_export", "sound_make", "sounds_get", "sound_set", "pack_add"].contains(tool) }

    /// What the agent that Helium starts gets to see. It is handed every sentence, so it doesn't have to wait for one.
    public static let forPartner = all.filter { $0.name != "voice_next" }

    /// Set for the helper when Helium starts the agent. Its value doesn't matter.
    public static let partnerVariable = "HELIUM_PARTNER"

    // MARK: - Arguments that several tools share

    private static let track = #"{"type":"string","description":"The name of the track."}"#
    private static let section = #"{"type":"string","description":"The name of the section it is about, or all for every one of them. The one that plays if you leave it out."}"#
    private static let stay = #"{"type":"string","description":"The section to do it in. The one that plays if you leave it out."}"#
    private static let times = #"{"type":"integer","description":"How many times round it goes before the next one begins. 1 if you leave it out."}"#
    private static let bars = #"{"type":"integer","description":"How many bars it has, 1 to 400. A bar is 4 beats. If it gets longer, what plays at its end goes on."}"#
    /// What is heard of a sound file.
    private static let clip = [
        ("from", #"{"type":"number","description":"The second of the file it begins at. From the first sound on if you leave it out."}"#),
        ("to", #"{"type":"number","description":"The second of the file it ends at."}"#),
        ("at", #"{"type":"number","description":"The beat of the section it begins on. If you leave it out, the bars of the file lie on the bars of the song."}"#),
        ("bpm", #"{"type":"number","description":"How fast the file is, if you know that better than Helium does. 0 leaves it at its own speed, which is right for talking and for single sounds."}"#),
        ("key", #"{"type":"string","description":"The key it is in, if you know, such as A minor."}"#),
        ("fit_key", #"{"type":"boolean","description":"true moves it up or down into the key of the song. Good for voices and melodies, and wrong for drums."}"#),
        ("shift", #"{"type":"number","description":"Semitones up or down, -12 to 12. More than 4 sounds like somebody else."}"#),
        ("repeat_every", #"{"type":"number","description":"Starts it again after so many beats, such as 4 for a loop of one bar. If you leave it out, it starts again with the loop in which it is over."}"#),
        ("runs_on", #"{"type":"boolean","description":"true lets it carry on through the sections that follow, like a tape. false starts it again each time the section goes round."}"#),
    ]
    private static let caption = #"{"type":"string","description":"Two to six words that say what changed, shown under the picture."}"#
    private static let level = #"{"type":"number","description":"In decibels, -40 to 12. 0 is as the instrument was made, which suits most songs. 3 is a clear step."}"#
    private static let pan = #"{"type":"number","description":"-1 is left, 0 is the middle, 1 is right."}"#
    private static let repeatEvery = #"{"type":"number","description":"Write one bar and pass 4 to repeat it to the end of the section, or 8 to repeat two bars. Every note must start before this beat."}"#
    private static let notes = #"""
        {"type":"array","description":"Each entry is one of two things. For drums and chords: beats and pitches, where all the pitches play together at each of the beats. For melodies and bass lines: line, with one pitch after another.","items":{"type":"object","properties":{\#
        "beats":{"type":"array","items":{"type":"number"},"description":"When it is played, in beats from the start of the section, which is 0. 0.5 is an eighth note and 0.25 a sixteenth."},\#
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
