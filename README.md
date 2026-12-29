# Helium Studio

A native Mac music studio that you play by talking, humming and singing. Ask for disco chords and a track appears. Hum a line and it becomes a melody. Drop a recording and ask for it with other instruments. Sing, and turn your voice into a choir. Turn the loop into verses and choruses, put a vocal from a file or from the web over it, and export the finished song. All of it is a ring of glass and neon light, or one of six other looks, and a projector can put it on your wall.

Any AI agent that supports MCP can play it, including the Claude app, Claude Code, Codex, Antigravity and Cursor.

## Where it stands

All eight steps of the [build order](docs/stack.md) are here: a Mac app with the ring and the sound, the tools that let an agent play it, your voice, humming, the timeline, the projector, vocals with plug-ins, and whole songs with sound files. Hold Space, ask for a beat, and it appears on the ring on the next bar. Hum over it, and your melody joins in. Press 2, and the ring unrolls into a timeline where you can move the notes yourself. Press 3, and you can put the ring on your wall.

- [Design](docs/design.md): how the studio looks and behaves, and why
- [Technology stack](docs/stack.md): what the app is built with, what was ruled out, and the build order
- [MCP tools](docs/mcp-tools.md): what an agent can do, and how it reaches the app
- [Design preview](design/prototype): the working preview
- [Song and Sounds](design/song.html): the preview that the screens Song, History and Sounds were built from
- [Testing](docs/testing.md): what GitHub's Macs try after every push, how to get at the results, and what needs a real Mac

## Build the app

You need a Mac with Apple silicon, macOS 26 or later, and Xcode 26 or later. If Xcode has no Metal compiler yet, `xcodebuild -downloadComponent MetalToolchain` gets it.

Open `HeliumStudio.xcodeproj` and press Run.

## Play it with your voice

Hold Space and say what you want, such as "a late-night house loop with a warm bass". You don't need to know music: "something sad, like driving alone in the rain" and "not like that, it should hit harder" work too. The first time, macOS asks whether Helium may use the microphone, and Helium asks which agent should play. It can start these, which you install and sign in to yourself:

| Agent | What it needs |
| --- | --- |
| [Claude Code](https://claude.com/product/claude-code) 2.1.327 or later | [Node.js](https://nodejs.org) 22 or later |
| [Codex](https://openai.com/codex) 0.166 or later | Node.js 22 or later |
| [Antigravity CLI](https://antigravity.google/download) 1.5 or later | Nothing else. The Antigravity app doesn't bring it |

Press ⌘K to see which model it plays with. Next to the agent you chose is a menu with its models and how long they may think, and with its speed if it has more than one. It starts with the model from the agent's own settings and with low thinking, so that the music comes quickly. What you choose here only counts in Helium, and Helium remembers it for each agent.

Your Mac turns your voice into words. If you speak English, it tidies them up while you go on: an "um" and a word said twice go, and a misheard word turns into the right one. For that it asks Apple's language model on your Mac, which needs Apple Intelligence to be on. None of this leaves your Mac.

The words go to your agent with a summary of the song, and it works through your own account. Helium gives it the tools for the song and lets it search the web, which it needs to find a vocal or another sound for you. It gets no files and no commands.

If you'd rather have your agent listen to your voice itself, press ⌘, and choose it under **Dictation**. It then gets a recording of each sentence, which takes a few seconds longer. Antigravity CLI can do this from version 1.5.27. Claude and Codex listen well in their own apps, but don't let another app use that, so they always get the words from your Mac.

With wireless headphones on, Helium listens with your Mac's own microphone. Theirs would make the music stutter and sound like a phone call.

If you can't talk where you are, click the keyboard next to the microphone and write what you want.

Short commands work at once and without an agent: "mute the drums", "only the bass", "a bit faster", "more piano", "loop the chorus", "no drums in the intro", "play the whole song", "undo", "stop".

## Hum a melody

Click the waveform, press ⇧⌘H, or say "let me hum a melody". Helium counts you in and listens for one time round the loop, which is four bars. Your voice appears on the ring as a white line. When the loop comes round again, the line settles onto the notes, and the lead plays them.

To hum for another track, say which: "let me hum the bass line". Press Space to stop early and keep what you have, or Esc to forget it. Hum clearly and close to the microphone. If the music is loud in the room, headphones help.

## Make sounds of your own

If none of the instruments is what you hear in your head, ask for it: "I want huge brass, like in a film", "make me a drum that shakes the floor", "something like a flute, but made of glass". The agent builds the sound from nothing, plays it to you, and changes it until you like it. Say what should be different: darker, bigger, softer at the start, rougher, longer, farther away.

A sound can also start with something real: "find a free recording of an oud and make it huge", "use the door slam in my Downloads folder as a snare", or drop a recording and say "take the horn at the start and let me play it".

You can bring whole sample packs too. Drop the folder or the zip file on Helium, and all of its sounds are yours to play, with its drums as a kit.

Say "keep it" to put a sound into your own pack. Every song can use what is in there: "play the melody with my desert horn".

## Make music from a recording

Drop a sound file on the ring, or on the controls at the bottom of any view. It waits above them until you say or type what to make of it, such as "play this with guitars", "make it slower and dreamy" or "write a chorus that goes with this". The agent then listens to the recording itself and plays its own version on Helium's instruments. That takes about a minute.

Not every agent can listen:

| Agent | Can it listen to a recording? |
| --- | --- |
| Codex | Yes, and well, with the model GPT-6.3 Astra. ⌘K shows which model it plays with |
| Antigravity | Yes, from version 1.5.27, if Helium starts it. It catches the chords and the beat, but often misses the tune |
| Claude | Not yet |

The recording goes to the company behind your agent, like everything you say to it. It doesn't become part of the song. To hear the file itself in the song, drop it on the timeline.

## Record your voice

Click the microphone with a note, press ⇧⌘R, or say "record my voice". Helium counts you in and records for one time round the loop. When the loop comes round again, your voice is part of the song, as a white line on a ring of its own. Space stops early, as long as you have sung for a bar, and Esc forgets it.

Then choose what it should be, or say it, such as "make my voice a choir":

| Voice | What it does |
| --- | --- |
| Natural | You, as you sang it |
| Tuned | Every note pulled onto the key, as in modern pop |
| Helium | The same notes from a tiny throat |
| Deep | A big, low voice |
| High | A small, high voice |
| Choir | Six people who sing the same |
| Harmony | Two more voices, above and below, that follow the chords |
| Robot | A machine that sings the chords of the song |
| Whisper | All breath and no tone |

The recording itself is never changed, so you can go back to **Natural** at any time. "Sing it again" replaces it, and "add a second voice" records another one next to it.

If you wear headphones, the music plays on as it is. With speakers it steps back a little, and Helium takes what the microphone still hears of it out of the recording. Headphones sound better.

## Make a whole song

A song starts as a loop of four bars, and it can stay one. To make more of it, press 2 for the studio and click **+ Section** above the timeline, or ask for it: "add a chorus". The new section starts as a copy of the one that plays, so you only change what should be different.

The strip above the timeline is the song from start to end. Each section is as wide as it is long, with a coloured line for every track that is heard in it.

- **Loop**, or the key L, stays with one section while you work on it. Without it, the song goes on to the next one. An open track switches it on until you close the track.
- Click a section to go there. In a loop, it takes over on the next bar, so the beat goes on. A song that plays on jumps there at once.
- Drag a section to move it. The same one can come back later, and then it changes everywhere at once.
- Right-click it to rename it, to repeat it up to eight times, to let tracks rest in it, or to copy it to a new section.

Every section has the same tracks, and a track sounds the same in all of them. What it plays is up to each section. There is room for 24 tracks.

To hear it from the start, turn **Loop** off and press ⌘R, or say "play the whole song".

## Add vocals and other sound files

Press 2 and drop a sound file on the timeline, or press ⌘I in any view. It becomes a track like any other, with a level, effects and plug-ins. WAV, AIFF, CAF, MP3, M4A, FLAC and WebM files of up to ten minutes work.

Helium finds out how fast the file is, where its bars begin and what key it is in. Then it stretches the file to the speed of your song, bar on bar, without changing its pitch. A long vocal runs on through the sections that follow, like a tape next to the song. On macOS 26, Helium can't hear the speed and the key. It goes by the name of the file there, such as `vocals_120bpm_Am.wav`, and you can set the speed yourself.

You can also let your agent do the searching: "find a soulful vocal that we can use, and put it over the chorus". It looks for one on the web, adds it with the name of whoever made it, and can move it into the key of your song. Do check the license yourself before you publish a song with it.

Open the track to change the file. Drag either end of the part that plays, or all of it. Next to it are its speed, its pitch, and a menu with how often it starts again and where it is from. Your file itself never changes, and Helium keeps a copy, so you can move it or delete it. If a song comes from another Mac without its files, Helium says so. Drop them on the window, and they are heard again.

## Export your song

Press ⌘E, or ask your agent for it. Helium writes the whole song as WAV or M4A, as you hear it at that moment, so tracks that are muted are left out. A song that is only a loop comes out so that it can go round without a gap.

You don't have to look after the volume. Helium turns a full song down until it is about as loud as music services play everything (−14 LUFS), here and in the file. The drums keep their punch that way.

## Use your plug-ins

Open a track in the studio and click the plug next to its name. The menu lists the Audio Unit effects on your Mac, and each opens in its own window. You can also ask your agent for one by name. Plug-ins run outside of Helium, so one that crashes doesn't take your song with it.

## Edit it by hand

Press 2, or choose **Studio** at the top. The ring unrolls into a timeline with a lane for each track. Each has a level, **M** to mute it and **S** to hear it alone. Click the ruler to move the needle.

Click a track to open it. A right-click has more, such as letting it rest in one section. The notes of an open track sit on rows, one for every semitone or every drum:

- Drag a note to move it, and drag its right end to make it longer or shorter.
- Double-click an empty place to add a note, and a note to remove it.
- Drag over an empty place to select several notes, or hold Shift and click them.
- Hold Option while you drag to copy, or ⌘ to ignore the grid.

What you change by hand is heard at once. ⌘Z takes it back. What an agent does for one sentence is heard together, and one ⌘Z takes back all of it.

Everything you or an agent did is in the list of steps on the right. Click a step to leave it out of the song, and again to put it back. If one sentence led to several steps, click the sentence for all of them. The steps after it stay as they are.

Songs save themselves. The menu under the song's name opens, renames and copies them, and you can open a `.helium` file from Finder. To take a song to another Mac, use **Save a Copy**, because the copy has the sound files in it.

## Choose how it looks

The ring is one of seven ways to draw the same song. Choose another one in the menu bar under **View > Look**, or press ⌘, to see small pictures of all of them. ⌘L goes on to the next one. It works by voice too: "show me the orb", "next look".

| Look | What the song is |
| --- | --- |
| Ring | Strips of glass that lie over black water, one for each track |
| Orb | A drop of liquid glass, lit by the tracks around it |
| Aurora | A curtain of light over black water, low notes at the hem and high notes at the top |
| Bloom | A flower woven from points of light, with a shape for every chord |
| Cell | A drop of glass that divides into the notes of every chord |
| Pixel | A sky over the sea in pixel art, where four bars are one day |
| Dream | A drop that divides forever, into cells, then dots, then pixels |

Helium remembers your choice, and a projector shows the same look. The timeline is always the ring, unrolled.

## Put it on your wall

Connect a projector or a television with a cable, or with AirPlay from Control Center. Then press 3, or choose **Projector** at the top, and click **Project**. The ring, or the look you chose, fills that screen without any controls, and the window on your Mac stays free for the timeline. The black around it is no light at all, so on a wall it floats.

If the picture is crooked or too large for the wall, drag its four corners to where they belong, in the window or on the wall itself. The arrow keys move the last corner you clicked by single points, and by ten with Shift. **Brightness** and **Motion** suit the picture to the room. Helium remembers all of this for each screen.

Without a second screen, **Fill This Display** shows the ring over the whole Mac until you press Esc. "Put it on the wall" and "turn the projector off" work by voice.

## Play it from another agent

Choose **Agent > Choose an Agent > Use another agent** and pick yours: Claude and Cursor are added with a click, and agents in Terminal with a line to paste. Then ask for music there. Every change starts on the next bar. To talk to that agent through Helium, ask it to listen to you. It then waits for what you say while you hold Space.

Your songs are kept in `~/Library/Application Support/Helium Studio/Songs` as you go. The first change to the disco demo makes a copy, so the demo itself stays as it is.

## Keys

| Key | What it does |
| --- | --- |
| Space | Play or pause |
| 1, 2 and 3 | Show the stage, the studio with its timeline, or the projector |
| ⇧⌘P | Put the ring on the projector, or take it off |
| ⌘L and ⇧⌘L | Next look, and the one before |
| ⌘, | Settings: how it looks, and who listens to you |
| Hold Space | Talk. Or click the microphone, or press ⌘T, and talk until you are done |
| ⇧⌘H | Hum a melody. Space keeps what you have so far |
| ⇧⌘R | Record your voice. Space keeps what you have so far |
| Esc | Never mind |
| ⇧⌘T | Type instead of talking. Or click the keyboard next to the microphone |
| ⌘→ and ⌘← | Next section, and the one before. While the session is told step by step, ⌘→ brings in all the tracks |
| L | Stay with this section, or let the song go on |
| ⌘R | Start over |
| ⌘1 to ⌘9 | Mute a track, or bring it back |
| ⌘0 | Hear all tracks |
| ⇧⌘S | Turn the sound off or on |
| ⌘Z and ⇧⌘Z | Undo, and redo |
| ⌘N and ⌘O | New song, and open one |
| ⌘I and ⌘E | Add a sound file, and export the song |
| ⌘K | Choose an agent, its model and its thinking |

With a track open in the studio, these move the selected notes:

| Key | What it does |
| --- | --- |
| ← and → | Move by a sixteenth, or by a bar with Shift |
| ↑ and ↓ | Move by a semitone or a drum, or by an octave with Shift |
| Delete | Remove them |
| ⌘A | Select all notes |
| Esc | Select nothing, then close the track |

On the stage, drag the ring to turn it.

## Find your way around the code

The app itself is small. The song, the sound, the 3D stage and the tools live in `Packages/HeliumKit`, the program that agents start is in `Helper`, and `helium-lab` in the package draws pictures and renders sound to files without opening a window.

A song is a list of steps (`Session`). Together they make its sections and their order (`SongForm`), and laid out in time that says which track plays what from which beat on (`Arrangement`). The sound and the picture both read that.

To try a second copy with songs of its own, start the app with the environment variable `HELIUM_HOME` set to an empty folder. A helper started with the same variable talks to that copy.

To see how smoothly the stage runs, start the app and then `log stream --level debug --predicate 'subsystem == "HeliumStudio"'`. The app starts playing by itself with `--args -playOnLaunch YES`. With `-microphone <recording> -talkOnLaunch YES` it listens to a recording instead of you, with `-humOnLaunch YES` it takes the recording for a hum, and with `-singOnLaunch YES` for singing. If the recording begins with three seconds of the room, add `-microphoneLead 3`. With `-viewOnLaunch studio -trackOnLaunch bass` it starts in the timeline with the bass open, and with `-look orb` in another look. With `-pretendProjector 960x540` there is a second screen to try the projector with, which is a window of that size.

## Try the design preview

The preview is a web page only so that it was quick to review. The app now does all of it, and more.

```sh
cd design/prototype
python3 -m http.server 8000
```

Open http://localhost:8000 in Chrome, turn the sound on and press **Play the session**. Other browsers have not been tested.

No agent is connected. The preview plays a sample session, and afterwards it understands a few phrases by itself, such as "mute the drums", "faster" and "undo".

For the preview of the Song, History and Sounds screens, start the server in `design` instead and open http://localhost:8000/song.html.
