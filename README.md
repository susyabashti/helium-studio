# Helium Studio

A native Mac music studio that you play by talking, humming and singing. Ask for disco chords and a track appears. Hum a line and it becomes a melody. Sing, and turn your voice into a choir. The whole song is a ring of glass and neon light, or one of six other looks, and a projector can put it on your wall.

Any AI agent that supports MCP can play it, including the Claude app, Claude Code, Codex, Gemini CLI and Cursor.

## Where it stands

All seven steps of the [build order](docs/stack.md) are here: a Mac app with the ring and the sound, the tools that let an agent play it, your voice, humming, the timeline, the projector, and vocals with plug-ins. Hold Space, ask for a beat, and it appears on the ring on the next bar. Hum over it, and your melody joins in. Press 2, and the ring unrolls into a timeline where you can move the notes yourself. Press 3, and you can put the ring on your wall.

- [Design](docs/design.md): how the studio looks and behaves, and why
- [Technology stack](docs/stack.md): what the app is built with, what was ruled out, and the build order
- [MCP tools](docs/mcp-tools.md): what an agent can do, and how it reaches the app
- [Design preview](design/prototype): the working preview

## Build the app

You need a Mac with Apple silicon, macOS 26 or later, and Xcode 26 or later. If Xcode has no Metal compiler yet, `xcodebuild -downloadComponent MetalToolchain` gets it.

Open `HeliumStudio.xcodeproj` and press Run.

## Play it with your voice

Hold Space and say what you want, such as "a late-night house loop with a warm bass". The first time, macOS asks whether Helium may use the microphone, and Helium asks which agent should play. It can start these, which you install and sign in to yourself:

| Agent | What it needs |
| --- | --- |
| [Claude Code](https://claude.com/product/claude-code) 2.1.327 or later | [Node.js](https://nodejs.org) 22 or later |
| [Codex](https://openai.com/codex) 0.166 or later | Node.js 22 or later |
| [Gemini CLI](https://geminicli.com) | Nothing else |

Your voice is turned into words on your Mac. The words go to your agent with a summary of the song, and it works through your own account. Helium gives it nothing but the tools for the song: no files, no commands, no web.

Short commands work at once and without an agent: "mute the drums", "only the bass", "a bit faster", "more piano", "undo", "stop".

## Hum a melody

Click the waveform next to the microphone, press ⇧⌘H, or say "let me hum a melody". Helium counts you in and listens for one time round the loop, which is four bars. Your voice appears on the ring as a white line. When the loop comes round again, the line settles onto the notes, and the lead plays them.

To hum for another track, say which: "let me hum the bass line". Press Space to stop early and keep what you have, or Esc to forget it. Hum clearly and close to the microphone. If the music is loud in the room, headphones help.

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

## Use your plug-ins

Open a track in the studio and click the plug next to its name. The menu lists the Audio Unit effects on your Mac, and each opens in its own window. You can also ask your agent for one by name. Plug-ins run outside of Helium, so one that crashes doesn't take your song with it.

## Edit it by hand

Press 2, or choose **Studio** at the top. The ring unrolls into a timeline with a lane for each track. Each has a level, **M** to mute it and **S** to hear it alone. Click the ruler to move the needle.

Click a track to open it. Its notes then sit on rows, one for every semitone or every drum:

- Drag a note to move it, and drag its right end to make it longer or shorter.
- Double-click an empty place to add a note, and a note to remove it.
- Drag over an empty place to select several notes, or hold Shift and click them.
- Hold Option while you drag to copy, or ⌘ to ignore the grid.

What you change by hand is heard at once. ⌘Z takes it back.

Everything you or an agent did is in the list of steps on the right. Click a step to leave it out of the song, and again to put it back. The steps after it stay as they are.

Songs save themselves. The menu under the song's name opens, renames and copies them, and you can open a `.helium` file from Finder.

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
| ⌘, | Settings, with a picture of every look |
| Hold Space | Talk. Or click the microphone, or press ⌘T, and talk until you are done |
| ⇧⌘H | Hum a melody. Space keeps what you have so far |
| ⇧⌘R | Record your voice. Space keeps what you have so far |
| Esc | Never mind |
| ⇧⌘T | Type instead of talking |
| ⌘→ | Bring in all the tracks on the next bar |
| ⌘R | Start over |
| ⌘1 to ⌘8 | Mute a track, or bring it back |
| ⌘0 | Hear all tracks |
| ⇧⌘S | Turn the sound off or on |
| ⌘Z and ⇧⌘Z | Undo, and redo |
| ⌘N and ⌘O | New song, and open one |
| ⌘K | Choose an agent |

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
