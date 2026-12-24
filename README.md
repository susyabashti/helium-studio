# Helium Studio

A native Mac music studio that you play by talking and humming. Ask for disco chords and a track appears. Hum a line and it becomes a melody. The whole song is a ring of glass and neon light, and a projector can put it on your wall.

Any AI agent that supports MCP can play it, including the Claude app, Claude Code, Codex, Gemini CLI and Cursor.

## Where it stands

The first two steps are here: a Mac app with the ring and the sound, and the tools that let an agent play it. Ask Claude, Codex, Gemini CLI or Cursor for a beat, and it appears on the ring on the next bar. The app can't listen yet, so you type to your agent. Talking and humming are the next steps in the [build order](docs/stack.md).

- [Design](docs/design.md): how the studio looks and behaves, and why
- [Technology stack](docs/stack.md): what the app is built with, what was ruled out, and the build order
- [MCP tools](docs/mcp-tools.md): what an agent can do, and how it reaches the app
- [Design preview](design/prototype): the working preview

## Build the app

You need a Mac with Apple silicon, macOS 26 or later, and Xcode 26 or later. If Xcode has no Metal compiler yet, `xcodebuild -downloadComponent MetalToolchain` gets it.

Open `HeliumStudio.xcodeproj` and press Run.

## Play it with your agent

Choose **Agent > Connect an Agent** and pick yours: Claude and Cursor are added with a click, and agents in Terminal with a line to paste. Then ask for something, such as "a late-night house loop with a warm bass". Every change starts on the next bar.

Your songs are kept in `~/Library/Application Support/Helium Studio/Songs` as you go. The first change to the disco demo makes a copy, so the demo itself stays as it is.

## Keys

| Key | What it does |
| --- | --- |
| Space | Play or pause |
| ⌘→ | Bring in all the tracks on the next bar |
| ⌘R | Start over |
| ⌘1 to ⌘7 | Mute a track, or bring it back |
| ⌘0 | Hear all tracks |
| ⇧⌘S | Turn the sound off or on |
| ⌘N | New song |
| ⌘K | Connect an agent |

Drag the ring to turn it.

## Find your way around the code

The app itself is small. The song, the sound, the 3D stage and the tools live in `Packages/HeliumKit`, the program that agents start is in `Helper`, and `helium-lab` in the package draws pictures and renders sound to files without opening a window.

To try a second copy with songs of its own, start the app with the environment variable `HELIUM_HOME` set to an empty folder. A helper started with the same variable talks to that copy.

To see how smoothly the stage runs, start the app and then `log stream --level debug --predicate 'subsystem == "HeliumStudio"'`. The app starts playing by itself with `--args -playOnLaunch YES`.

## Try the design preview

The preview is a web page only so that it was quick to review. It shows more than the app does so far: talking, humming, the timeline and the projector.

```sh
cd design/prototype
python3 -m http.server 8000
```

Open http://localhost:8000 in Chrome, turn the sound on and press **Play the session**. Other browsers have not been tested.

No agent is connected. The preview plays a sample session, and afterwards it understands a few phrases by itself, such as "mute the drums", "faster" and "undo".
