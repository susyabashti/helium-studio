# Technology stack

Status: approved on 24 December 2026, with the recommended answers below. All seven steps of the build order are done, and so is an eighth that was added later: whole songs.

Helium Studio should be a Swift app for Apple silicon Macs, with its own Metal 4 renderer for the 3D stage and its own real-time sound engine. No part of it is a web view. Any agent plays it through a built-in MCP server, and Helium can also start the agent for you, so you only have to speak.

macOS already has on-device speech recognition, echo cancellation, glass controls and HDR output, so Helium uses Apple's versions of those. That leaves one outside piece: the official MCP library for Swift.

## Decisions

| Decision | Chosen | What the other way means |
| --- | --- | --- |
| Oldest macOS it runs on | macOS 26 Tahoe. Anything that needs macOS 27 switches on when it is there. | Going lower means replacing Apple's speech recognition and drawing the glass controls by hand. |
| How people get the app | A direct download that Apple has checked and signed off (notarised). This needs an Apple Developer account. | The Mac App Store requires a sandbox, and [Apple gives sandboxed apps no way to run tools the user installed](https://developer.apple.com/forums/thread/746478). Helium could then not start an agent. |
| How people usually reach their agent | Helium starts it. You pick Claude, Codex or Antigravity once, then only speak. | You keep the agent open in its own window and ask it there. Both ways will work, so this only sets what the app opens with. |
| Where it gets built and tested | GitHub's Mac machines on every push. They also open the app, play with it and take pictures of it ([Testing](testing.md)). A real Mac is only for what a virtual one can't do: Metal 4, a microphone and listening. | One Mac alone has to be awake for every build. |

GitHub has [Mac machines with Xcode 27](https://github.blog/changelog/2026-10-16-xcode-27-runner-image-generally-available/). They are [free for a public repository](https://docs.github.com/en/billing/concepts/product-billing/github-actions), which this one is.

## The parts

| Part | Choice | Why | Ruled out |
| --- | --- | --- | --- |
| App and windows | Swift 6.4, SwiftUI with AppKit windows | Real glass controls, and full control over a separate window for the projector | Electron and any other web view |
| 3D stage | Our own renderer on Metal 4 | It controls every pixel of the glass, light and black water, and [works on every Mac since the M1](https://developer.apple.com/videos/play/wwdc2025/205/?time=1046) | SceneKit, which [Apple has deprecated](https://developer.apple.com/videos/play/wwdc2025/288?time=303). RealityKit and game engines give less control over light and timing |
| Sound | Our own instruments and effects in C++, running inside Apple's AVAudioEngine | Sound never waits for the interface, and Audio Unit effects run in processes of their own next to it | JUCE, which brings its own interface toolkit and [paid tiers above $20,000 a year](https://forum.juce.com/t/juce-8-is-available-now/61809) |
| Speech | Apple's SpeechAnalyzer, with its [SpeechTranscriber](https://developer.apple.com/documentation/speech/speechtranscriber) model | Audio stays on the Mac. With music as loud as the voice, it got 13 words in a hundred wrong in our test with recorded English speakers, and Apple's older model for dictation 31 | Whisper and cloud speech. The older model on its own. It can be told which words to expect, but that made no difference in our test. It still listens where macOS doesn't have the newer one |
| Putting the words right while you talk | Our own rules for "um", repeated words and typical mishearings, and then [Apple's language model](https://developer.apple.com/documentation/foundationmodels) on the Mac, in English | It knows that "cards" are chords in a studio. Our own code checks each answer, and a word only changes for a reason, such as one that sounds the same. In our test with 479 recordings full of "um" and second thoughts, the wrong words went from 60 in a hundred to 30, and 3 sentences got worse | The language model without a check, which now and then shortened a sentence or answered it. Sending a voice to a cloud service, which takes longer and leaves the Mac |
| Humming | Our own pitch finder, the YIN method from the design preview | Nothing to download or convert. In our test with 96 made-up melodies in four kinds of voice, it read all the notes with music 16 decibels quieter than the voice, and about 98% at 10 decibels, where it also wrote notes that nobody sang | The [SwiftF0 pitch model](https://pypi.org/project/swift-f0/), which was the first choice and is kept for the case that real voices turn out harder. CREPE and cloud services |
| Sounds that an agent makes | Recipes that our own renderer in C++ plays once, away from the audio thread, and that are then used like recorded notes | Nobody is limited to a list of instruments, a recipe is a few lines in the song, and the heaviest sound costs the song as little as a recorded one | An AI model that generates audio, which needs gigabytes on the Mac or a paid service, and which nobody can change bit by bit |
| Instruments that real people play | Recordings of single notes from public collections that anybody may use, played by our own engine: guitars, piano, bass, drums, strings, violin, trumpet, saxophone, flute and choir | About 10 MB in the app, and they are heard the way somebody played them. [Where they come from](../Packages/HeliumKit/Sources/HeliumSound/Tones/Sources.txt) | Large sample libraries of many gigabytes, and downloading instruments when they are needed |
| Changing a recorded voice | Our own, in C++: it takes the voice apart into single vibrations and puts them together at another pitch, with the vowels kept or moved | Made in 15 to 270 milliseconds for the whole loop, so it plays without any work | Apple's pitch effect, which moves the vowels along with the pitch. Voice models, which are large and sound like somebody else |
| Sound files | Apple's decoders, and its [time stretching](https://developer.apple.com/documentation/avfaudio/avaudiounittimepitch), which runs ahead of time | A file keeps to the beat of the song to within 0.3 milliseconds, from half to twice its own speed, and playing it costs no more than playing a recording | Stretching while the song plays, which would keep the processor busy all along |
| Hearing how fast a file is, and in what key | Apple's [Music Understanding](https://developer.apple.com/documentation/musicunderstanding), on macOS 27. On macOS 26 the name of the file and what is written in it | It finds the beats, the bars and the key on the Mac. What it hears in somebody who only talks is ignored | aubio and Essentia, whose licenses would apply to all of Helium |
| Taking the music out of a recording | Apple's sound isolation, only when the microphone heard music | It is part of macOS and works on the Mac | Requiring headphones, though they still sound better |
| Hearing you over the music | The music steps back while you talk: 13 decibels quieter, and without its highs | Music as loud as the voice made about one word in eight wrong in our test with recorded English speakers, so every decibel helps | Requiring headphones. Apple's voice processing, which [takes the Mac's own sound out of the microphone](https://developer.apple.com/videos/play/wwdc2019/510/), is kept for loud rooms |
| Tools for agents | MCP, with the [official Swift library 1.0](https://blog.modelcontextprotocol.io/posts/swift-sdk-tier-1/) | Supports the current MCP version over local and HTTP connections | Writing the protocol by hand |
| Starting an agent | Agent Client Protocol (ACP) | One connection that [60 agents](https://agentclientprotocol.com/get-started/agents) support, including Codex, Antigravity, Cursor and Claude | A separate integration for each agent |
| Songs | A `.helium` document holding the list of steps and your recordings. Sound files lie next to the songs, once each, and go into the document when you save a copy | Any step can be switched off later, songs open from Finder, and saving stays quick | A database |

## How any agent plays it

An agent can reach the song two ways, and both use the same [tools](mcp-tools.md).

```mermaid
flowchart LR
  you([You]) -- speak or hum --> listening
  subgraph helium [Helium Studio, on your Mac]
    listening[Listening: words and notes]
    mcp[MCP tools]
    song[Song: a list of steps]
    stage[Sound and 3D stage]
    mcp --> song --> stage
  end
  listening -- your sentence, over ACP --> agent[Your agent]
  agent -- calls tools, over MCP --> mcp
  you -. or ask the agent in its own window .-> agent
```

**Voice first.** You pick an agent once. Helium starts it over ACP, [hands it Helium's tools](https://agentclientprotocol.com/protocol/session-setup.md) and sends it each sentence you say. MCP alone can't do this, because an MCP server [only answers an agent and never starts one](https://blog.cloudflare.com/mcp-v2). Claude and Codex each need a small adapter for ACP. Helium fetches it once, and it needs Node.js on the Mac. [Antigravity CLI](https://antigravity.google/docs/cli/acp/), which has [taken the place of Gemini CLI](https://developers.googleblog.com/an-important-update-transitioning-gemini-cli-to-antigravity-cli/), speaks ACP by itself.

**Agent first.** You add Helium to an agent you already use and ask for music there. If you want to speak, the agent calls `voice_next`, which waits for your next sentence.

Short commands such as "mute the drums" run on the Mac at once, with no agent involved.

**Who listens.** The Mac turns your voice into words, and the agent gets those. If you'd rather have the agent listen itself, you can choose that in the settings, and it gets a recording of each sentence. ACP [has a place for sound](https://agentclientprotocol.com/protocol/v1/content.md), and [Antigravity takes it](https://antigravity.google/docs/ide/extensions/acp). [Claude](https://code.claude.com/docs/en/voice-dictation) and [ChatGPT](https://learn.chatgpt.com/docs/features/voice) have good dictation too, but no way for another app to use it. Helium asks every agent whether it can listen, so one that learns it later can be chosen without a new version.

The agent gets no files and no commands. It may search the web and read pages, because that is where it finds sound files such as vocals. Helium itself has no search. It fetches a file when an agent hands it the link, only over https and never from an address in your own network.

## Performance targets

Measured so far on an M3 Max with its 120 Hz screen, in a 1280 × 800 window.

| What | Target | Measured |
| --- | --- | --- |
| 3D stage on the Mac's own screen | 120 frames a second on ProMotion screens, 60 on the rest | 120 a second, from two tracks up to the full song, with none missed in 41 seconds of playing. Also 120 with a choir and two plug-ins, for two minutes. With 24 tracks and six sections it was 119.8 on average for a minute, and 109 in the slowest second. A few other runs had single gaps of 17 to 67 milliseconds |
| 3D stage on a projector | 60 frames a second at the projector's own resolution | 120 a second at 3840 × 2160 in a window that stands in for a projector, with the studio open next to it. Not yet on a real one |
| Sound | A 128-sample buffer, which is 2.7 milliseconds at 48 kHz, with no dropouts while the stage runs | No dropouts in five minutes with a choir and two plug-ins, and none in two runs of a minute with 24 tracks |
| Words on screen | Within 300 milliseconds of you saying them | Missed, with recorded voices: the first word is there about 540 milliseconds after you begin, and later ones about 650 after you said them. The whole sentence, with its words put right, is there half a second after you stop |
| Short commands | Heard on the next bar | Yes, with a recorded "mute the drums" |
| Paused in the background | Close to 0% processor use | 0% |

## Risks

| Risk | Way around it |
| --- | --- |
| Apple's echo cancellation takes over the speakers as well as the microphone, and [can't be switched on while sound is running](https://developer.apple.com/videos/play/wwdc2019/510/). It may dull the music. | Give the microphone its own path, and lower the music while Space is held. |
| Agents differ in how well they support ACP. Cursor [ignored the tools an app handed it](https://forum.cursor.com/t/acp-agent-silently-ignores-mcpservers-in-session-new/153623) until users reported it working in April. | Test each agent before listing it in the app, and keep the one-line way of adding Helium by hand. |
| The next version of ACP is [still a draft](https://classicdba.com/generative-ai/agent-client-protocol-in-october-2026-what-acp-stabilized-what-v2-draft-adds-and-how-it-differs-from-mcp). | Build on version 1 and keep it in one small part of the app. |
| Real voices and rooms are less steady than the recordings that humming and singing were tested with. | Every hum is kept with its song, so a better method can read it again. The SwiftF0 pitch model is the next one to try. |

## Build order

Each step ends with an app you can open on a Mac.

1. **The ring and the sound.** You can play the disco track and watch it.
2. **The MCP server and its tools.** You can build a track by typing to Claude Code, Codex or Antigravity.
3. **Voice.** Helium starts the agent, and you only speak.
4. **Humming.** A hummed line becomes a melody.
5. **The timeline.** You can edit by hand, switch steps off, save and open songs.
6. **The projector.** The stage fills your wall, fitted at the corners.
7. **Vocals.** You can record a voice, change it, and load Audio Unit plug-ins.
8. **Whole songs.** A loop grows into verses and choruses with up to 24 tracks, sound files play along, and the finished song is exported.
