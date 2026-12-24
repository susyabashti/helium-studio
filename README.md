# Helium Studio

A native Mac music studio that you play by talking and humming. Ask for disco chords and a track appears. Hum a line and it becomes a melody. The whole song is a ring of glass and neon light, and a projector can put it on your wall.

Any AI agent that supports MCP can play it, including the Claude app, Claude Code, Codex, Gemini CLI and Cursor.

## Where it stands

The first four steps are here: a Mac app with the ring and the sound, the tools that let an agent play it, your voice, and humming. Hold Space, ask for a beat, and it appears on the ring on the next bar. Hum over it, and your melody joins in. The timeline is the next step in the [build order](docs/stack.md).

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

## Play it from another agent

Choose **Agent > Choose an Agent > Use another agent** and pick yours: Claude and Cursor are added with a click, and agents in Terminal with a line to paste. Then ask for music there. Every change starts on the next bar. To talk to that agent through Helium, ask it to listen to you. It then waits for what you say while you hold Space.

Your songs are kept in `~/Library/Application Support/Helium Studio/Songs` as you go. The first change to the disco demo makes a copy, so the demo itself stays as it is.

## Keys

| Key | What it does |
| --- | --- |
| Space | Play or pause |
| Hold Space | Talk. Or click the microphone, or press ⌘T, and talk until you are done |
| ⇧⌘H | Hum a melody. Space keeps what you have so far |
| Esc | Never mind |
| ⇧⌘T | Type instead of talking |
| ⌘→ | Bring in all the tracks on the next bar |
| ⌘R | Start over |
| ⌘1 to ⌘7 | Mute a track, or bring it back |
| ⌘0 | Hear all tracks |
| ⇧⌘S | Turn the sound off or on |
| ⌘N | New song |
| ⌘K | Choose an agent |

Drag the ring to turn it.

## Find your way around the code

The app itself is small. The song, the sound, the 3D stage and the tools live in `Packages/HeliumKit`, the program that agents start is in `Helper`, and `helium-lab` in the package draws pictures and renders sound to files without opening a window.

To try a second copy with songs of its own, start the app with the environment variable `HELIUM_HOME` set to an empty folder. A helper started with the same variable talks to that copy.

To see how smoothly the stage runs, start the app and then `log stream --level debug --predicate 'subsystem == "HeliumStudio"'`. The app starts playing by itself with `--args -playOnLaunch YES`. With `-microphone <recording> -talkOnLaunch YES` it listens to a recording instead of you, and with `-humOnLaunch YES` it takes the recording for a hum.

## Try the design preview

The preview is a web page only so that it was quick to review. It shows more than the app does so far: the timeline and the projector.

```sh
cd design/prototype
python3 -m http.server 8000
```

Open http://localhost:8000 in Chrome, turn the sound on and press **Play the session**. Other browsers have not been tested.

No agent is connected. The preview plays a sample session, and afterwards it understands a few phrases by itself, such as "mute the drums", "faster" and "undo".
