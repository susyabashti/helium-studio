# Helium Studio

A native Mac music studio that you play by talking and humming. Ask for disco chords and a track appears. Hum a line and it becomes a melody. The whole song is a ring of glass and neon light, and a projector can put it on your wall.

Any AI agent that supports MCP can play it, including Claude Code, Codex, Gemini CLI and Cursor.

## Where it stands

The app has not been written yet. This repository holds the design, which you can try in a browser, and the proposed technology stack. Both are waiting for review.

- [Design](docs/design.md): how the studio looks and behaves, and why
- [Technology stack](docs/stack.md): what the app will be built with, what was ruled out, and the build order
- [MCP tools](docs/mcp-tools.md): what an agent will be able to do
- [Design preview](design/prototype): the working preview

## Try the design preview

The preview is a web page only so that it is quick to review. The app itself will be native, with no web view in it.

```sh
cd design/prototype
python3 -m http.server 8000
```

Open http://localhost:8000 in Chrome, turn the sound on and press **Play the session**. Other browsers have not been tested.

No agent is connected. The preview plays a sample session, and afterwards it understands a few phrases by itself, such as "mute the drums", "faster" and "undo".
