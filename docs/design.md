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

The background is pure black. A projector shows black as no light at all, so on a wall the ring floats with no rectangle around it.

## Projector

The stage goes to the projector as its own full-screen picture. You drag its four corners until it fits the wall, and set brightness and motion there.

## Looks

The song can be drawn in more than one way. The ring is the approved look. The Orb and the Aurora are two proposals beside it, waiting for a decision. All three play the same session from the same tracks, and nothing else about the studio changes with them.

| Look | What the song is | While you talk |
| --- | --- | --- |
| Ring | An object: strips of glass lying over black water | The ring rises to face you |
| Orb | A drop of liquid glass, lit from all around | The drop calms down to one clean band of colour, and a white band inside it trembles with your voice |
| Aurora | A curtain of light hanging over black water | The curtain parts, and your voice is a white line on the water |

| In the music | Orb | Aurora |
| --- | --- | --- |
| A track | A lamp at its own place around the drop. The colours come from the glass splitting its light. | Light at its own height in the cloth, low notes at the hem and high notes at the top |
| The kick | Waves climb through the glass, one step for each beat | A swell runs through the cloth and a ring spreads on the water |
| The melody | A thread inside the drop, with a bright bead at the note you hear now | A line drawn across the cloth |
| Time | Turns past the front | Flows out from the middle to both sides |
| The agent at work | A white lamp circles the drop | A white pulse runs along the hem |
| A new track | Its lamp flares, and a ripple crosses from that side | Its light starts in the middle and spreads outward |

Studio shows the ring's timeline in every look, because editing needs a timeline.

On an M3 Max at 2048 by 1536, one frame took 3.3 ms for the Ring, 2.8 ms for the Orb and 3.3 ms for the Aurora. A 120 Hz display leaves 8.3 ms. The Aurora was measured before the last change to its reflection.

To compare them, serve the `design` folder and open `looks.html`. The switch is at the top, and the left and right arrow keys work too.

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

The two proposed looks are in `design/looks` and leave the preview's files as they are.

| File | What it holds |
| --- | --- |
| `looks/gpu.js` | The pieces of WebGL both looks share, such as bloom and the last pass to the screen |
| `looks/ear.js` | What a look can hear: which notes are ringing and how hard each track is playing |
| `looks/orb.js` | The Orb |
| `looks/aurora.js` | The Aurora |
| `looks/looks.js` | The switch, and the crossfade between looks |
