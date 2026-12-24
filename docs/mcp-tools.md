# MCP tools

Status: draft. Argument names will settle when the server is built and tested with real agents.

## Rules every tool follows

- Time is counted in beats from the start of the loop, so nothing depends on the tempo.
- Pitch is a note name such as `D4`, or a MIDI number.
- A call that changes the song becomes a step in the session. A step can be switched off later without losing the ones after it.
- Changes start on the next bar, so an edit never breaks the beat.
- Each answer says what changed and when it will be heard. The agent does not have to read the whole song again.
- An error says how to fix the call. For example: "There is no track called keys. The tracks are drums, bass and chords."

## Tools

| Tool | Arguments | What it does |
| --- | --- | --- |
| `session_get` | `detail`: `summary` or `notes` | Reads the tempo, key, chords, tracks and list of steps |
| `track_add` | `name`, `instrument`, optional `notes` | Adds a track with an instrument |
| `track_update` | `track`, optional `instrument`, optional `settings` | Changes a track's instrument or its settings |
| `track_remove` | `track` | Takes a track out |
| `chords_set` | `chords`: a list of `name` and `beats` | Sets the chords and how long each one lasts |
| `notes_write` | `track`, `notes`: a list of `beat`, `length`, `pitch` and `velocity`, `mode`: `replace` or `add` | Writes or replaces the notes in a track |
| `effect_add` | `track`, `effect`, optional `settings` | Adds an effect to a track |
| `mix_set` | `track`, optional `level`, `pan`, `mute`, `solo` | Sets volume, pan, mute and solo |
| `tempo_set` | `bpm` | Changes the speed |
| `voice_next` | optional `wait_seconds`, up to 50 | Waits for the next spoken sentence and returns it |
| `hum_get` | `feel`: `tight`, `natural` or `loose` | Returns the last hummed line as notes |
| `stage_set` | optional `view`, `brightness`, `motion` | Changes the view, the look or the projector |
| `undo` | optional `step`, optional `on` | Switches a step off, or back on. Without a step it takes the last one |

`voice_next` is for people who talk to their agent in its own window. It returns within a minute even if nobody has spoken, because [Codex stops waiting for a tool after 60 seconds](https://learn.chatgpt.com/docs/extend/mcp.md?surface=cli), and the agent then calls it again.

## Adding Helium to an agent

The app will show the line to paste for each agent.

```sh
HELIUM="/Applications/Helium Studio.app/Contents/Helpers/helium-mcp"
claude mcp add --scope user helium -- "$HELIUM"
codex mcp add helium -- "$HELIUM"
gemini mcp add helium "$HELIUM"
```
