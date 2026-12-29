# MCP tools

These are the tools an agent plays Helium Studio with. The texts that agents read are in [Tools.swift](../Packages/HeliumKit/Sources/HeliumAgent/Tools.swift).

## Adding Helium to an agent

Helium starts Claude, Codex or Antigravity by itself and hands it these tools, so there is nothing to add for talking to Helium. This is for using Helium from an agent that runs somewhere else.

Choose **Agent > Choose an Agent > Use another agent** in the app. The Claude app, Antigravity and Cursor are added with a click. Claude and Cursor ask you to confirm, and Antigravity sees Helium once you quit it and open it again. For agents in Terminal it copies a line to paste. These are the lines when the app is in Applications:

```sh
HELIUM="/Applications/Helium Studio.app/Contents/Helpers/helium-mcp"
claude mcp add --scope user helium -- "$HELIUM"
codex mcp add helium -- "$HELIUM"
agy mcp add helium -- "$HELIUM"
```

Antigravity keeps its servers in one file, `~/.gemini/config/mcp_config.json`, for the app, the editor and the command-line program, so adding Helium once is enough.

Any other agent needs only the path of the helper. If you move the app later, add it again, because the path is then a different one.

## Rules every tool follows

- A song starts as one loop of four bars, beats 0 to 16, and can be made longer. Time is counted in beats, so nothing depends on the tempo.
- A longer song has sections, such as verses and choruses, and each has a length of its own, from 1 bar up to 400. Beats are counted from the start of the section. All of them have the same tracks, and a track sounds the same everywhere. Its notes are written for each section.
- Tools that write notes take a `section`: its name, or `all`. Without it, they change the one that plays.
- A pitch is a note name such as `D4`, or a MIDI number. C4 is middle C.
- A call that changes the song becomes a step in the session. A step can be switched off later without losing the ones after it.
- A change starts on the next bar, so it never breaks the beat. The first change to a song also starts it playing.
- Everything an agent does for one request is one change, however many calls that takes. It is heard together and undone together; see [One request, one change](#one-request-one-change).
- Each answer says what changed and when it will be heard. The agent does not have to read the whole song again.
- An error says how to fix the call. For example: "There is no track called keys. The tracks are Drums, Bass and Chords."
- Tools that change the song take an optional `caption`, a few words that appear under the ring when the change is heard.

## Tools

| Tool | Arguments | What it does |
| --- | --- | --- |
| `session_get` | optional `detail`: `summary`, `notes` or `steps`, `track`, `section` | Reads the tempo, sections and their order, chords, tracks and the last 24 steps, or all of them |
| `session_new` | `title`, optional `bpm` | Starts an empty song. The one that was open is kept |
| `track_add` | `name`, `instrument`, `notes`, optional `repeat_every`, `section`, `level`, `pan`, `effects` | Adds a track, up to 24 |
| `track_update` | `track`, optional `instrument`, `brightness`, `attack`, `release` | Changes a track's instrument or bends its sound |
| `track_remove` | `track` | Takes a track out |
| `sound_make` | `sounds`: one to three with a `name` and a `recipe`, or the `hits` of a kit, optional `track`, `play` | Makes new sounds from nothing and plays them to you. With a `track`, the first one is put into the song right away. See [Sounds from nothing](#sounds-from-nothing) |
| `sounds_get` | optional `search`, `sound`, `play` | Lists the sounds that you have made or brought, and the names of those that nobody has kept, which can still be used. With `sound`, the agent gets its recipe and hears it |
| `sound_set` | `sound`, optional `dials`, `name`, `about`, `keep`, `remove`, `play` | Turns the dials of a sound, renames it, keeps it in a pack or throws it away |
| `pack_add` | `file`: a folder, a SoundFont, a zip, 7z or tar file, or an https link to one, optional `name`, `credit` | Takes in a whole pack of samples. See [Sample packs](#sample-packs) |
| `chords_set` | `chords`: a list of `name` and `beats`, optional `track`, `section` | Sets the chords and plays them |
| `notes_write` | `track`, `notes`, optional `mode`: `replace` or `add`, `from`, `to`, `repeat_every`, `section` | Writes the notes of a track, or of a part of it |
| `effect_set` | `track`, `effect`, `amount` | Sets how much of an effect a track goes through |
| `mix_set` | `track`, optional `level`, `pan`, `mute`, `solo` | Sets volume, pan, mute and solo |
| `tempo_set` | `bpm` | Changes the speed |
| `section_add` | `name`, optional `like`, `after`, `bars`, `times` | Adds a section. It starts as a copy of another one, or with nothing to play |
| `section_set` | optional `section`, `bars`, `rest`, `play`, `like`, `from_version`, `name`, `remove` | Says how long a section is and which tracks are heard in it, lets it play the same as another one or as in another version, renames it or takes it out |
| `song_arrange` | none | Makes a whole song out of a loop: intro, verses, choruses, a break and an ending. The button **Make it a song** does the same |
| `blocks_set` | `track`, optional `action`: `copy`, `move` or `remove`, `from`, `to`, `section`, `at`, `to_section`, `to_track`, `times` | Copies a stretch of what a track plays to another place, moves it, or takes it out. That works for notes, voices and sound files |
| `version_set` | optional `action`: `new`, `open` or `rename`, `name`, `after`, `version` | Starts another version of the song, from how it is now or was after a step, or opens one. Only you can throw one away |
| `order_set` | `order`: a list of `section` and `times` | Sets the order of the song. A section can come more than once |
| `audio_add` | `file`: a path, an https link, or `recording` for the one that you dropped on Helium, optional `name`, `section`, `credit`, `source`, `from`, `to`, `at`, `bpm`, `key`, `fit_key`, `shift`, `repeat_every`, `runs_on` | Adds a sound file as a track, at the speed of the song. The answer says how long and how fast it is, in what key, and when there is something to hear in it |
| `audio_set` | optional `track`, `section`, and the same as above from `credit` on | Changes which part of a file plays, when, how fast and how high. Without a `section`, that is the part that is heard, or every part of the file if none is |
| `reference_get` | optional `from`, `to`, in seconds | Plays the recording that you dropped on Helium to the agent, so that it can make music from it. Without `from` and `to` that is all of it, or the first four minutes |
| `playback_set` | optional `action`: `play`, `pause`, `start_over` or `replay`, `mode`: `loop` or `song`, `section`, `place` | Plays or pauses the song, goes to a section, and says whether it stays there or plays on. `replay` plays the session again from its first step |
| `session_export` | optional `format`: `wav` or `m4a` | Writes the finished song to a file in `Music/Helium Studio` |
| `stage_set` | optional `view`: `stage`, `studio`, `projector`, `song` or `sounds`, `track`, `look`, `project`, `brightness`, `motion` | Shows the ring, the timeline or the wall, and opens a track in the timeline. `look` draws the song another way: `ring`, `orb`, `aurora`, `bloom`, `cell`, `pixel` or `dream`, or the `next` or `previous` one. `project` puts it on a second screen or takes it off. It changes nothing in the song |
| `undo` | optional `step`, optional `on` | Switches a step off, or back on. Without a step it takes all of those that were made for the last request. If the last thing was a sound that was made or changed, it takes back that, and the song stays as it is |
| `vocals_record` | optional `track`, `section` | Counts you in, records you for one time round the loop, and adds your voice to the song. With the name of a recorded voice it replaces that one |
| `vocals_set` | optional `track`, `voice`, `shift`, `delay_ms`, `clean`, `section` | Turns a recorded voice into another one: `natural`, `tuned`, `helium`, `deep`, `high`, `choir`, `harmony`, `robot` or `whisper`. Moves it up, down, earlier or later |
| `plugins_find` | optional `search` | Lists the Audio Unit effects and instruments on this Mac. If only one instrument matches, it also lists its presets |
| `plugin_set` | `track`, `plugin`, optional `parameters`, `search`, `on`, `remove` | Puts a plug-in on a track, sets its parameters, switches it off or takes it away. With only the track and the plug-in, it lists the parameters |
| `voice_next` | optional `wait_seconds`, up to 50 | Waits for the next thing you say, and returns it with the song as it is by then |
| `hum_get` | optional `listen`, `track`, `section`, `feel`: `tight`, `natural` or `loose` | With `listen`, counts you in, listens to you hum for one time round the loop, and gives the melody to a track. Without it, returns the last hum as notes |

`voice_next` is for agents that run somewhere else. While one of them waits in it, what you say goes there instead of to the agent that Helium started. It returns within a minute even if nobody has spoken, because [Codex stops waiting for a tool after 60 seconds](https://learn.chatgpt.com/docs/extend/mcp.md?surface=cli), and the agent then calls it again. The agent that Helium starts doesn't get this tool, because it is handed every sentence.

`hum_get` with `listen` turns the microphone on. You see a count-in first, and Esc stops it. The agent gets the notes, never the sound. A hum is kept with its song, so an agent can read it again with another `feel`: `tight` puts the notes on the grid, `loose` leaves them as you sang them.

`vocals_record` turns the microphone on in the same way. The recording stays on your Mac, inside the song. The agent learns which notes you sang and never gets the sound.

## Sounds from nothing

An agent isn't limited to Helium's instruments. It can write a sound of its own as a recipe, and Helium turns that into real audio in a moment. You say what you want in everyday words, such as "huge brass, like in a film" or "a drum you feel in your stomach", and never see the recipe.

A recipe has up to twelve layers and a finish. A layer starts with something that vibrates: a wave, noise, a plucked string, a body that rings, or one of the instruments that people recorded. It says how many play at once and how unevenly, how loudness, pitch and brightness move, and what the body of the instrument does to it. The finish is what the whole sound goes through, such as drive, echo and a hall.

```json
{
  "sounds": [{
    "name": "Valley horns",
    "about": "Many horns, far apart, in a wide valley",
    "note": "C3",
    "recipe": {
      "layers": [
        { "source": "saw", "players": 7, "detune": 14, "loose": 0.8, "width": 0.9, "cutoff": [[0, 350], [0.12, 1500]], "shape": [[0, 0], [0.09, 1]], "drive": 0.2 },
        { "source": "sine", "octave": -1, "level": -8 }
      ],
      "finish": { "space": 0.45, "space_time": 3.2 }
    }
  }]
}
```

- **The agent listens.** The answer has the sound itself for an agent with ears, and what Helium measured for every agent: how bright it is, how fast it starts, how long it lasts, how wide it is. If you dropped a recording, it also says in which octaves the sound is unlike it. So the agent can try again before it answers you.
- **You listen too.** New sounds are played to you one after another, while the song is silent for a moment.
- **Six dials do the rest.** Darker or brighter, smaller or bigger, softer or harder start, cleaner or rougher, shorter or longer, closer or farther away. Each works on every sound, whatever its recipe is.
- **Good ones are kept in packs.** A pack is a file in `~/Library/Application Support/Helium Studio/Sounds`, and any song can use what is in it. A song has its own copy of the sounds that it plays, so it sounds the same on another Mac and long after you have changed a sound.
- **Real recordings can be part of it.** A layer can be a sound file: a free one from the web, one on your Mac, or a few seconds of the recording that you dropped. Helium cuts out the part where something is heard, finds the note in it, and plays it in tune on every key ([Cutting.swift](../Packages/HeliumKit/Sources/HeliumSound/Cutting.swift)). Who made it and what they allow is kept with the sound.
- **Instrument plug-ins are material too.** Name one as a source, with a preset, and Helium plays it note by note and keeps the recordings ([PlugInPlayer.swift](../Packages/HeliumKit/Sources/HeliumSound/PlugInPlayer.swift)). The song then plays on a Mac without the plug-in as well.
- **Three kinds.** `notes` is played higher and lower. `hit` is one event that always plays to its end, such as an impact or a riser. `kit` has a sound for each drum.

Helium plays a recipe once for every third note and then uses that like the recordings of its other instruments ([Baking.swift](../Packages/HeliumKit/Sources/HeliumSound/Baking.swift)). So a sound with 40 voices costs the song no more than a flute does. While a new version is on its way, the one before it is still heard.

## Sample packs

Drop a folder or a packed file with samples on Helium, or let the agent find a free one on the web. Every sound file in it of up to 20 seconds becomes a sound that any track can play, up to 600 of them. Helium sorts them by their names and by what it hears ([PackPlan.swift](../Packages/HeliumKit/Sources/HeliumSong/PackPlan.swift)):

- `Kick 01`, `OpenHat_2` or anything in a folder called `Snares` is a drum. The first of each kind together are a kit, so the pack can play a beat right away.
- What has a note, in its name or in its sound, can be played on every key.
- `Top_loop_124bpm` is a loop. Everything else is a hit.

Many free instruments on the web come as a SoundFont (`.sf2`) or in the SFZ format, which says which file is played by which key. From those Helium takes every instrument under its own name, up to 300 of them, with one loudness and the way it is played when nobody asks for more ([SampleMap.swift](../Packages/HeliumKit/Sources/HeliumSong/SampleMap.swift), [SoundFont.swift](../Packages/HeliumKit/Sources/HeliumSong/SoundFont.swift)).

The files are copied, so the pack still works when the folder is gone. Links inside a folder that lead somewhere else are ignored, and nothing in a pack is ever run.

## Recordings to make music from

A recording that you drop on the ring is no part of the song. `session_get` says that it is there, and `reference_get` answers with the sound itself, in one channel, as [audio content](https://modelcontextprotocol.io/specification/latest/schema). The agent has to work out the notes by ear, so it needs a model that can listen. Helium adds what it knows about the length, the speed and the key.

- Codex hands the sound on to GPT-6.3 Astra. Its other models get only the text.
- Antigravity leaves out the sound that a tool answers with. When Helium starts it, it gets the recording together with the sentence instead.
- Claude can't listen to sound yet. The answer tells an agent without ears to say so instead of guessing.

## One request, one change

"Make it dreamier" can take an agent five calls: slower, a softer bass, new chords, more room. Heard one by one, a bar apart, some of them clash with what is still to come. So whatever changes the music that plays waits until the agent is done, and then all of it is heard from the next bar on. No change waits longer than 20 seconds.

- A new track doesn't wait, unless something else does already. It can only add to what is there. That is why an empty song still grows track by track while you listen.
- Sections are heard at once too, and take along what has waited.
- What you do by hand never waits.
- One undo takes back the whole request, by voice, with ⌘Z or with the `undo` tool. In the list of steps each part of it can still be left out by itself.
- "Never mind" while the agent is at work takes back what it has done for that sentence.

Helium knows when the agent that it started is done with a sentence. With an agent that runs somewhere else, a change is heard once three seconds have passed without another one, or when the agent asks for the next sentence with `voice_next`. Codex says which of its calls belong to one request. With other agents, a new request begins after ten seconds without a call.

## Long sessions

An agent reads everything that was ever said in a conversation again for each new sentence, so its answers get slower and use up more of your plan. The song says most of it anyway. So after 15 sentences, or once a lot has piled up, the agent that Helium starts gets a fresh conversation.

- The new one is made while nobody is waiting, and the old one answers until it is ready. Then the old one is closed.
- It begins with the song as it is, your first sentence about it and the last few, and what the agent said to them. The model and the thinking that you chose stay. A recording that the song was made from is still there to listen to.
- It also happens after you open another song.
- An agent that can't close a conversation keeps each of them for 40 sentences, because the old ones stay behind until you quit.

An agent that you started yourself keeps its own conversation. For it as well, `session_get` lists only the latest steps of a long session, unless it asks for all.

## Playing for people who never learned music

Most people know what they want when they hear it, but not what it is called. An agent knows the words, but it can't hear what it does. So the texts that every agent gets, without anything to install, close both gaps, and Helium listens for the agent:

- [PlainWords.swift](../Packages/HeliumKit/Sources/HeliumAgent/PlainWords.swift) says how to work with somebody who asks for a mood, a place or a band: play something first, make changes big enough to notice, keep what they liked when it isn't right yet, and write captions in everyday words.
- `effect_set`, `mix_set` and `track_update` say what can be heard. A lowpass of 0.5 is clear on a super saw and hardly there on a warm pad, and drive takes the punch out of drums. The numbers are measured with Helium's own sounds, and [HeardTests.swift](../Packages/HeliumKit/Tests/HeliumSoundTests/HeardTests.swift) fails when they are no longer true. A new instrument needs its place in both.
- The answer to a change says what Helium heard. If nobody would notice it, if the other tracks cover a new one, or if the drums stand out less than before, the agent learns it while the change still waits, and can put it right before you hear it.
- `sound_make` tells an agent how real sounds come about: many players who are a little apart, a bottom an octave below, a start that opens. [MakingSoundsTests.swift](../Packages/HeliumKit/Tests/HeliumAgentTests/MakingSoundsTests.swift) plays the example that it gives.
- `track_add` describes each instrument with words that people use for it, such as "a music box" for a high bell.

To know this, Helium plays the section to itself, many times faster than you would hear it, once with the change and once without. It compares how loud, how bright and how wide a track is, and how far it comes through in the song ([Listening.swift](../Packages/HeliumKit/Sources/HeliumAgent/Listening.swift)). That takes less than a second, stays on your Mac, and never touches what is playing. It can tell that a change is there, not that it is beautiful. Plug-ins are left out, because they only work in the song that plays. In a big song it plays only the tracks that have changed, and adds the difference to the sound that it knows already.

After a guess at a mood, an agent may ask one short question, such as "Calmer, or more to dance to?" The agent that Helium starts has its last line shown for that, even though a change is usually told by its caption alone.

## Sound files

Helium has no search of its own. An agent looks for a voice or a sound wherever it can, and hands the link to the file to `audio_add`. That can also be a file on your Mac. Only links that begin with https work. With a link to a web page nothing is added, but the answer lists the sound files that the page links to, because many agents get to read a page without seeing where its links lead. A file can be 250 MB large and ten minutes long.

The agent doesn't hear the file. The answer tells it what Helium found out: length, speed, where the bars begin, key, and the parts where something is to be heard. If it knows better, it says so with `bpm` and `key`. `credit` and `source` are kept with the song, so you can see who made the file and where it is from.

A song that comes from another Mac may not have its files with it. `session_get` says so then, and `audio_add` with the same file brings it back without another track.

The agent that Helium starts may search the web and read pages for this. It still gets no files and no commands.

## Notes

The less an agent has to write, the sooner you hear it. So an entry in `notes` can be one of two things.

For drums and chords, it has beats and pitches. All of the pitches play together at each of the beats, and `repeat_every` repeats the entry through the loop.

```json
{
  "track": "Drums",
  "notes": [
    { "pitches": ["kick"], "beats": [0], "repeat_every": 1 },
    { "pitches": ["clap"], "beats": [1], "repeat_every": 2, "velocity": 0.7 },
    { "pitches": ["open hat"], "beats": [0.5], "repeat_every": 1, "velocity": 0.5 }
  ]
}
```

For melodies and bass lines, it has a line: one pitch for each step of a grid, `"."` for a rest and `"-"` to hold the note before it. This is a bar of eighth notes with a held note, a rest and an accent on every beat:

```json
{
  "track": "Lead",
  "notes": [
    { "line": ["A4", "-", "C5", "D5", ".", "C5", "A4", "G4"], "grid": 0.5, "velocities": [0.9, 0.6] }
  ]
}
```

## How a call reaches the app

The agent starts `helium-mcp`, a small program inside the app, and talks MCP to it over standard input and output. The helper answers what the tools are by itself, so starting an agent does not open Helium. The first call that needs the song opens the app if it is closed.

Calls that an agent sends together are carried out in the order it wrote them.

The helper hands each call to the app through a socket in your own Library folder that only your account can use. Nothing listens on the network. Each call has a connection of its own, so you can close and open the app while the agent keeps running.
