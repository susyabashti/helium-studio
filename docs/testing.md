# Testing

Helium is built and tried on Macs that [GitHub lends to public projects for free](https://docs.github.com/en/billing/concepts/product-billing/github-actions). Nobody's own Mac has to be awake for it, so work can go on from a phone.

**Everything these Macs make can be seen by anybody**: the log, the pictures, the sounds and the app. So nothing private may go into the repository or into a test, such as somebody's songs, recordings or a clip that belongs to somebody else. The tests make their own music.

## What happens after a push

Any push to any branch starts [Build](../.github/workflows/build.yml). It has two parts that run side by side on macOS 27.

| Part | What it does |
| --- | --- |
| **tests** | Runs all tests of `HeliumKit`, and those that fetch sound files from the web |
| **app** | Builds the app and `helium-lab`, checks the helper that agents start, draws pictures of all looks and scenes, renders the demo song and the example sounds, and then opens the app and plays with it |

[try-app.py](../.github/mac/try-app.py) opens the app on a display like that of a MacBook Pro, with a projector next to it. It does five things there:

1. **A tour.** Every look, the studio with an open track and with sections, the projector and what lands on the wall, the panel with the agents, the settings, an empty song, and an export. It takes a picture of each, and a few small ones while each look becomes the studio and comes back. GitHub's Macs ask apps for less motion, so the test turns that off first. The results say under "asked for less motion" whether that worked.
2. **A whole song.** It clicks on **Make it a song**, chooses a part and a block, starts another version, goes back to the first one, and opens a long part in the studio.
3. **A sentence.** It types "Make it dreamier". An [agent that follows a script](../.github/mac/stand-in-agent.py) stands in for Antigravity, so no account is needed. Helium starts it like the real one, its changes have to arrive in the song, and one undo has to take all of them back.
4. **Sounds of an agent.** It makes one from nothing, looks at it on the Sounds screen, turns a dial, records a plug-in that every Mac has, takes in a zip file with samples, and lets a song play all of them. It measures how long an agent waits for each.
5. **Big songs.** One with 24 tracks, and one with sections and a sound file. It measures pictures a second, processor, memory, gaps in the sound, and how long an agent waits for an answer.

It fails if the app doesn't open, doesn't quit, crashes, can't draw a frame, or loses a sentence. The measurements never make it fail, because these Macs are slow and share their processor with others. Compare them with those of another run, and not with a real Mac.

[Oldest Mac](../.github/workflows/oldest-mac.yml) runs the tests with macOS 26 and Xcode 26, only for pull requests, `native-app` and `dev`. Xcode 26 is stricter in places. The app is tried there in the same way, so there are pictures of it on macOS 26 as well.

## Getting the results

A run has one download, `helium-studio`:

| In it | What it is |
| --- | --- |
| `app/*.jpg` | What the app showed |
| `app/numbers.json` | What was measured. The end of the log says the same |
| `app/*.log`, `app/*.ips` | What the app logged, and a report if it crashed |
| `app/exported by the app.wav` | The demo song, as the app exports it |
| `looks/`, `stage/` | Pictures from `helium-lab`: all looks, somebody who talks or hums, the way to the timeline and to the wall, and voices |
| `sounds/` | The example sounds, each on its own. The log says how soon they are ready |
| `session.wav` | The whole demo session as sound |
| `Helium Studio.zip` | The app. It isn't signed for other Macs, so macOS asks before it opens it |

On the web it is at the bottom of the page of a run, under **Actions**. In Terminal:

```sh
repo=repos/susyabashti/helium-studio
gh api "$repo/actions/runs?branch=<branch>&per_page=1" --jq '.workflow_runs[0] | [.id, .status, .conclusion] | @tsv'
gh api "$repo/actions/runs/<run>/artifacts" --jq '.artifacts[].id'
gh api "$repo/actions/artifacts/<artifact>/zip" > results.zip
```

A new push to the same branch stops the run before it. If a job ends with "The job was not acquired by Runner", no Mac was free, which says nothing about the code. [Try again](../.github/workflows/try-again.yml) then starts it once more by itself, as soon as it is on the main branch. This does the same by hand:

```sh
gh api -X POST "$repo/actions/runs/<run>/rerun-failed-jobs"
```

## What needs a real Mac

GitHub's Macs are virtual ones, and that leaves these things out:

| What | Why |
| --- | --- |
| **The way the picture is drawn on a real Mac** | A virtual Mac has no Metal 4. Helium draws the same picture there with the Metal that came before it ([Chip.swift](../Packages/HeliumKit/Sources/HeliumStage/Chip.swift)). Shaders, layout and motion are the same, so mistakes in them show. Only a change to the class `Metal4` itself has to be tried on a real Mac |
| **120 pictures a second, and light brighter than white** | The display there has 60 and no HDR |
| **Turning a voice into words, and putting them right** | Apple's models for speech and language aren't there |
| **A real microphone, speakers, headphones and Bluetooth** | There are none. The sound goes to a device that nobody hears |
| **Claude, Codex and Antigravity themselves** | They need somebody's account. A stand-in plays their part |
| **A real projector, a television or AirPlay** | The second display is a pretend one |
| **How it sounds and feels** | Somebody has to listen |
