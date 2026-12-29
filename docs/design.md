# Design

The song is one object: a ring made of strips of glass, one strip for each track, with the notes glowing inside. Everything else gets out of its way. There is one control, a glass pill at the bottom of the window. The bar at the top fades away while the music plays.

## One object, three poses

| Pose | When | What it looks like |
| --- | --- | --- |
| Playing | Most of the time | The ring lies over black water and turns past a fixed needle at the front. Pitch stands up as height. Notes light up at the needle and cool as they move away. |
| Listening | While you talk | The ring rises to face you and the tracks draw aside. A white circle moves with your voice, and your words appear inside it. |
| Studio | When you want to edit | The same ring unrolls into a timeline, with track names, levels, a ruler and the list of steps. Above it lies the song from start to end. |

Moving between them is one movement of the same shape. There is never a cut to another screen.

## How a change looks

1. You speak, and your words appear in the ring. While you go on, a misheard word turns into the right one, and an "um" goes again.
2. A light runs around the track the agent is about to change.
3. The new notes are written at the needle over one full turn, with sparks where they land.
4. The change joins the list of steps as "what you said" and "what was done". Any step can be switched off later without losing the ones after it.

One sentence is one change, also when the agent needs several steps for it. They are heard together on the same bar, the captions follow one another, and one undo takes all of them back. In the list they stand together under what you said: a click on the sentence takes out all of it, and a click on a line only that. If you said it in the agent's own app, Helium doesn't know the words, so only the lines stand together.

A hummed line is drawn in white light exactly as you sang it. Then it settles onto the notes of the key and takes the colour of its track.

A recorded voice stays white. It is drawn as the line you sang on a ring of its own, inside all of the others. When you turn it into a choir or a harmony, the line parts into as many lines as there are voices, and each keeps to what that voice sings.

## From a loop to a song

A song starts as a loop, and the loop stays what everything is made of. A longer song is a row of loops, such as verses and choruses, so nothing has to be learned twice: the ring shows the one that plays, and the timeline edits it.

The strip above the timeline is all there is to see of the rest. Each section is as wide as it is long and carries a thin line of light for every track that is heard in it, so a quiet intro and a full chorus look different at a glance. As long as there is only a loop, the strip is one button, **+ Section**.

- Either one section goes round, or the song plays on. The Loop button says which. A new song loops, because that is how people write. An open track keeps its section going round until you close it, or the next one would take it out of your hands.
- When the song goes on to the next section, its notes come into view at the far side of the ring and reach the needle on the beat. When you go somewhere else in a loop, the ring turns over to it on the next bar. A song that plays on begins there at once.
- A click on the ruler moves the needle within the four bars that play. It finds everything as it is now, also what has only just changed, so you can listen to a change from the start.
- Take out the section that plays, and the next one follows on the next bar. If it was the last one, the song is over then.
- A track that has nothing to play in a section stays where it is, in the half dark. Rings only move when a track joins or leaves the song.
- A track sounds the same in every section. What it plays may differ. That is how a band works, and it keeps the mix in one place.

A sound file is drawn as a line of light that swells with its loudness, on the ring and in the timeline. Silence between two phrases is a gap in the line, so you can see where the words are.

## Song, History and Sounds

These screens were tried out in `design/song.html` before they were built in the app. Where the two differ, the app is right.

Stage, Studio and Projector keep their look, their place and their keys. Two screens come after them, Song on 4 and Sounds on 5, and the history takes the place of the steps beside the timeline. The pill stays the one place to talk to, on every screen.

### Song

The whole song from left to right, one row for each track, in the colours that the tracks have everywhere else.

Every instrument keeps the look it has on the ring and in Studio. A block is a strip of the same glass, its notes glow in the light of the track, and what the needle has just passed shines on for a moment. Nothing in it is a flat coloured box.

- **Blocks.** A track plays blocks. A block can begin anywhere and be as long as it needs to be. What it plays has a length of its own, and a longer block plays it again. A recording of sixteen bars is one block.
- **Parts.** Verse, chorus and the others lie on top, each with a length of its own. Drag a part and everything in it comes along. Drag its edge and it gets longer. A double click opens it in Studio.
- **By hand.** Drag a block to move it, drag its edge to stretch it, hold Option to copy it, and drop it on another track so that this instrument plays it. What else can be done with a block appears right next to it.
- **By voice.** Select a block, a part or an empty stretch, and say what should happen there.
- **From the loop.** As long as there is only a loop, unlit glass behind it shows the rest of the song. **Make it a song** builds it, with the instruments coming in one after another as they did while the loop was made.

### History

A click on a step no longer takes it out. It goes back to that moment, and the song plays as it was then.

- **Go on from here** begins a new version. The other one stays as it is. A change made while looking back does the same.
- **Leave out only this** takes one step out and keeps all the later ones. That is what a click did before.
- Versions are a row of buttons on top. A click switches to another one at the same place in the song, also while it plays. A thin line shows where two versions part.
- A part can be taken from another version.
- Undo and redo are buttons, too, not only keys.

### Sounds

One sound is large. Everything that is done to it is heard at once.

- Say what it should sound like, and three ideas come back. Never more than three.
- Six dials in everyday words: darker or brighter, smaller or bigger, soft or hard start, clean or rough, short or long, close or far away.
- The picture is the sound itself. Its height is the loudness, its colour is how bright it sounds, and a big sound has more strands. The strands glow like the notes do.
- **Keep it** puts the sound into your own pack at the right. There can be several packs.
- **Use in the song** gives the sound a track of its own, or puts it in place of the sound that a track has now. The song keeps its own copy, so turning a dial later doesn't change a finished song.
- Whoever asks for a sound on another screen stays there. The versions stand above the pill with a number, a small picture and their name, so nobody has to remember them while the song goes on. A click plays one again, **Use It** puts the one that was heard last into the song, and "use the second one" works, too. They go once one of them is in the song. If undo takes it out again, they are back.
- Undo covers this screen, too: a dial, a sound that was kept, moved or removed, and a pack that is gone. What an agent has made or changed as well, on every screen and by voice: the last thing goes first, whether it was a sound or a step of the song.

### The reasons

The choices follow the [Laws of UX](https://lawsofux.com) collected by Jon Yablonski. The button **Why it looks like this** shows them in place. It belongs to the preview, not to the app.

| Law | What follows from it |
| --- | --- |
| Jakob's Law | The screens people know stay where they are. The new ones come after them. |
| Occam's Razor | Stage stays one picture and one control. |
| Zeigarnik Effect | The unfinished song is visible behind the loop. |
| Tesler's Law | Helium does the first round of arranging, and people only move what they don't like. |
| Chunking | A song is a handful of parts with names, not eighty bars. |
| Law of Similarity | One instrument has one colour on every screen. |
| Fitts's Law | What can be done with a block is right next to it. |
| Mental Model | Versions work like branches: going back never deletes anything. |
| Law of Uniform Connectedness | One line joins the steps, and a branch leaves it where two versions part. |
| Postel's Law | People say it in their own words. Helium turns them into music terms. |
| Hick's Law | One sound at a time can be changed. |
| Working Memory | The versions of a sound keep their names on the screen until one is chosen. |
| Choice Overload | Three ideas, never a list of hundreds. |
| Doherty Threshold | A dial is heard in less than 0.4 seconds. |
| Law of Common Region | Everything inside the panel is yours. |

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

There is room for 24 tracks, three of each kind. The second one lies right inside the first and has a paler shade of its colour. The third is darker and halfway to the colour of the next kind, so no ring is taken for its neighbour. A second voice is the colour of apricots, and a third one is pink. The more tracks there are, the closer together the rings lie.

The background is pure black. A projector shows black as no light at all, so on a wall the ring floats with no rectangle around it.

## Projector

The stage goes to the projector as its own full-screen picture, with no controls and no edge. You drag its four corners until it fits the wall, either on the wall itself or in the window, where the picture hangs in a drawn room. Brightness and motion are set there too. The ring stays round when you make the picture narrower.

## Looks

The song can be drawn in more than one way. Helium opens with the Ring, the look that this design began with. The other six draw the same song from the same tracks, and nothing else about the studio changes with them.

| Look | What the song is | While you talk |
| --- | --- | --- |
| Ring | An object: strips of glass lying over black water | The ring rises to face you |
| Orb | A drop of liquid glass, lit from all around | The drop calms down to one clean band of colour, and a white band inside it trembles with your voice |
| Aurora | A curtain of light hanging over black water | The curtain parts, and your voice is a white line on the water |
| Bloom | A flower woven from thousands of points of light | The flower turns to face you and thins to rays around your words |
| Cell | A drop of glass that divides into the notes of every chord | The cells flow together into one ring of glass, which trembles with your voice |
| Pixel | A sky over the sea in pixel art, where four bars are one day | The sun goes down, and your voice stands on the horizon as columns of light |
| Dream | A disc in which one drop divides forever, into cells of glass, then dots, then pixels | The disc opens around your words |

### Choosing a look

The choice sits where a Mac app keeps its choices. Nothing on the studio screen shows it.

| Where | How it works |
| --- | --- |
| View > Look, in the menu bar | All seven by name, with a checkmark beside the one you see. ⌘L goes on to the next one, and ⇧⌘L back. |
| Settings, ⌘, | One row with a small picture of each. Point at one, and the line below tells what it is. A click or an arrow key changes the stage behind the window at once. |
| Your voice, or an agent | "Show me the orb", "next look". Agents use `stage_set`. |

The old look fades into the new one in just under a second, and the music goes on. Helium remembers the choice on this Mac. It isn't a part of the song, so undo leaves it alone and a song you give away doesn't carry it. The wall shows the same look as the window.

### From a look to the Studio

The timeline is the same in every look, and every look has its own way of becoming it. It takes about a second.

| Look | On the way to the Studio |
| --- | --- |
| Ring | It is cut open and straightens out |
| Orb | The drop is drawn out into a pane of glass, with the tracks inside it, bent by its edge. Then the glass is gone. |
| Aurora | The curtain opens like in a theatre, and the tracks lie behind it |
| Bloom | Its points fly out of the flower into the tracks, and light them up |
| Cell | The cells divide once more, into as many as there are tracks, and each one becomes a strip |
| Pixel | The sky falls into its pixels, from the disc outward. Large pixels of the tracks take their place and become finer and finer. |
| Dream | The disc opens and you fly through it, toward the tracks |

- The way back is the same movement backwards. Whoever turns round halfway goes back from there.
- The same goes for the whole song: a look becomes all of it at once. The Ring straightens out into sixteen beats first, and opens up from there.
- The Ring itself is never to be seen on the way of another look.
- With Reduce Motion on, one picture dissolves into the other.

### Orb and Aurora

| In the music | Orb | Aurora |
| --- | --- | --- |
| A track | A lamp at its own place around the drop. The colours come from the glass splitting its light. | Light at its own height in the cloth, low notes at the hem and high notes at the top |
| The kick | Waves climb through the glass, one step for each beat | A swell runs through the cloth and a ring spreads on the water |
| The melody | A thread inside the drop, with a bright bead at the note you hear now | A line drawn across the cloth |
| Time | Turns past the front | Flows out from the middle to both sides |
| The agent at work | A white lamp circles the drop | A white pulse runs along the hem |
| A new track | Its lamp flares, and a ripple crosses from that side | Its light starts in the middle and spreads outward |

### Bloom, Cell, Pixel and Dream

These four change their shape with the chords. They read the chords from the notes, so they work for any song.

| In the music | Bloom | Cell | Pixel | Dream |
| --- | --- | --- | --- | --- |
| A new chord | The petals fold up just before it and fall open on the beat. The new shape grows from the heart to the tips. | One drop divides, and divides again, into one cell for each note. A note that was in the last chord keeps its cell. | The moon becomes the sun, and the new light runs outward from it, pixel by pixel | A drop is born every two beats. It takes the shape and colours of its chord and keeps them on its way out, so the disc shows the last few bars. |
| The kind of chord | The number of petals and the way they wind | How the cells stand together. Every note has its own colour, and neighbours on the circle of fifths get neighbouring colours. | The time of day. Minor is night, a major seventh is dawn, a plain major chord is the golden hour. | How many cells the drop divides into |
| The kick | A ring of light runs outward through the petals | The outline of the glass runs outward | The disc pulses and a ring crosses the sky | The whole disc moves outward by half a step |
| The clap | | The neon in the channels flashes | Lightning in the clouds | The light at the rim splits into its colours |
| The bass | The flower swells | Neon in the channels, in the colour of the note | Waves roll in from the horizon | Neon in the channels |
| The piano | The petals flare | A cell turns by a quarter, so the channels join in a new way | The light on the water glitters | The channels turn |
| The arpeggio | Sparks climb a spiral, once round for each bar | Beads roll through the channels | A constellation is drawn across the sky, once for each bar | Cells light up one after another and carry the light outward |
| Hats and tambourine | Glitter at the tips | Dots in the gaps between cells | Stars, and the wings of the birds | Pixels fly off the rim |
| The melody | A thread over the flower | A line behind the glass, which bends it | A trail across the sky | Three threads from the heart to the rim, which also bend the arms |
| The agent at work | A white comet circles the heart | A white droplet runs round the ring | A light runs along the horizon | A white light runs round the disc |
| A touch | A ring of light runs outward | The cell turns | A ring crosses the sky | The cell lights up, and then the cells that came from it |

### Rules for every look

- A recorded voice is a white line, drawn beside the melody. A choir or a harmony has as many lines as it has voices.
- Every part of a song can be seen, also in a song without chords.
- Nothing cuts. A shape is worked out from the clock, and it changes into the next one without a sudden frame. The light of a hit takes about 60 ms to come up.
- Shapes begin to change a little before the chord, so that they arrive on it.
- With Reduce Motion on, or motion turned down to nothing, shapes hold still. A new chord comes in while the old one goes dark.
- Studio shows the same timeline in every look, because editing needs one. Every look has its own way there and back, and at both ends of it the picture is just what it is without it.
- A look that is not on screen gives its picture memory back.

On an M3 Max, one picture of a finished song takes the graphics chip this long:

| Pixels | Ring | Orb | Aurora | Bloom | Cell | Pixel | Dream |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 2560 by 1600 | 1.5 ms | 2.2 ms | 1.8 ms | 0.6 ms | 1.7 ms | 0.7 ms | 1.5 ms |
| 3840 by 2160 | 2.4 ms | 3.1 ms | 3.1 ms | 0.8 ms | 3.1 ms | 0.9 ms | 2.7 ms |
| 2560 by 1600, with 24 tracks | 2.9 ms | 2.1 ms | 2.2 ms | 0.5 ms | 2.1 ms | 0.6 ms | 1.6 ms |

A 120 Hz display leaves 8.3 ms, for the window and the projector together. With 24 tracks, every look holds 120 pictures a second in a window of 2560 by 1600 and on a wall of 3840 by 2160 at once. In a window as large as the screen next to such a wall, the Ring just misses that, with about 118. Once the chip is warm, both fall there: a version of the Ring that was a little faster still fell to about 85, and Aurora to about 98. Most projectors only show 60.

The looks were designed in a web page first. To see it, serve the `design` folder and open `looks.html`. The switch is at the top, and the left and right arrow keys work too. Where the app and the page differ, the app is newer.

## Keys

| Key | What it does |
| --- | --- |
| Space | Play or pause |
| Hold Space | Talk |
| 1, 2, 3 | Stage, Studio, Projector |
| L | Stay with this section, or play on |
| Command Z | Undo the last change, with everything that was done for it |
| Command L | Next look. With Shift, the one before |
| Command comma | The settings, with a picture of every look |
| Drag on the picture | Look around it |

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

The six looks beside the Ring are in `design/looks` and leave the preview's files as they are.

| File | What it holds |
| --- | --- |
| `looks/gpu.js` | The pieces of WebGL the looks share, such as bloom and the last pass to the screen |
| `looks/ear.js` | What a look can hear: the notes that are ringing, how hard each track is playing, the chord now, before and next, and the colour of each note |
| `looks/orb.js` | The Orb |
| `looks/aurora.js` | The Aurora |
| `looks/bloom.js` | Bloom |
| `looks/cell.js` | Cell |
| `looks/pixel.js` | Pixel |
| `looks/dream.js` | Dream |
| `looks/looks.js` | The switch, and the crossfade between looks |

The preview of Song, History and Sounds is `design/song.html`. It uses the prototype's instruments and its ring as they are, and the light of the other looks (`looks/gpu.js`).

| File | What it holds |
| --- | --- |
| `song/song.js` | Parts, tracks and blocks, and every step as a function from one song to the next |
| `song/light.js` | Draws glass, notes and their glow, with the same numbers as the ring |
| `song/draw.js` | Lays out what a block shows |
| `song/sound.js` | Makes a sound from a recipe, and its picture |
| `song/ring.js` | Lets the ring play a whole song |
| `song/app.js` | Versions, the clock, dragging, and the sample sentences |
| `song/lab.js` | The Sounds screen and the packs |
| `song/why.js` | The laws behind the choices |
