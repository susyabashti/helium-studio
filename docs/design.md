# Design

The song is one object: a ring made of strips of glass, one strip for each track, with the notes glowing inside. Everything else gets out of its way. There is one control, a glass pill at the bottom of the window. The bar at the top fades away while the music plays.

## One object, three poses

| Pose | When | What it looks like |
| --- | --- | --- |
| Playing | Most of the time | The ring lies over black water and turns past a fixed needle at the front. Pitch stands up as height. Notes light up at the needle and cool as they move away. |
| Listening | While you talk | The ring rises to face you and the tracks draw aside. A white circle moves with your voice, and your words appear inside it. |
| Studio | When you want to edit | The same ring unrolls into a timeline, with track names, levels, a ruler and the list of steps. |

Moving between them is one movement of the same shape. There is never a cut to another screen.

## How a change looks

1. You speak, and your words appear in the ring.
2. A light runs around the track the agent is about to change.
3. The new notes are written at the needle over one full turn, with sparks where they land.
4. The change joins the list of steps as "what you said" and "what was done". Any step can be switched off later without losing the ones after it.

A hummed line is drawn in white light exactly as you sang it. Then it settles onto the notes of the key and takes the colour of its track.

A recorded voice stays white. It is drawn as the line you sang on a ring of its own, inside all of the others. When you turn it into a choir or a harmony, the line parts into as many lines as there are voices, and each keeps to what that voice sings.

## Colour

Each track has the colour of one line in the light that helium gives off. The longest wavelength is on the outside of the ring.

| Track | Line |
| --- | --- |
| Drums | 706.5 nm |
| Bass | 667.8 nm |
| Chords | 587.6 nm |
| Piano | 501.6 nm |
| Tambourine | 492.2 nm |
| Arpeggiator | 471.3 nm |
| Lead | 447.1 nm |
| Vocals | White, because a voice is not a gas |

The background is pure black. A projector shows black as no light at all, so on a wall the ring floats with no rectangle around it.

## Projector

The stage goes to the projector as its own full-screen picture, with no controls and no edge. You drag its four corners until it fits the wall, either on the wall itself or in the window, where the picture hangs in a drawn room. Brightness and motion are set there too. The ring stays round when you make the picture narrower.

## Keys

| Key | What it does |
| --- | --- |
| Space | Play or pause |
| Hold Space | Talk |
| 1, 2, 3 | Stage, Studio, Projector |
| Command Z | Undo the last step |
| Drag on the ring | Look around it |

## What is real in the preview

| Part | In the preview |
| --- | --- |
| Sound | Real. Every instrument is generated live. |
| 3D stage | Real, drawn with WebGL. The app will use Metal. |
| Humming | Real. It reads your microphone, finds the pitch and writes notes. |
| Short phrases | Real, but only a small set. |
| The spoken session and the agent | A sample. Nothing is connected. |

## Preview source

| File | What it holds |
| --- | --- |
| `js/song.js` | The tracks, their notes, and the session as a list of steps |
| `js/stage.js` | The renderer |
| `js/scene.js` | Turns the song into shapes for the renderer |
| `js/audio.js` | The instruments and effects |
| `js/pitch.js` | Finds the pitch of a hum and turns it into notes |
| `js/commands.js` | The phrases it understands by itself |
| `js/room.js` | The projector view and fitting the corners |
| `js/app.js` | The session, the movement between poses, and the controls |
