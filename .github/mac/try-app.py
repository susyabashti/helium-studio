"""Opens the built app the way a person would, plays with it, and takes pictures of what it shows. Made for GitHub's Macs.

try-app.py <Helium Studio.app> <helium-lab> <folder for the results>

It clicks and types, puts a program called agy into ~/.local/bin, and fills the screen. So it refuses to run on
a Mac that belongs to somebody.
"""

import json
import math
import os
import pathlib
import re
import shutil
import statistics
import struct
import subprocess
import sys
import tempfile
import time
import wave

if os.environ.get("GITHUB_ACTIONS") != "true":
    sys.exit("This is only for GitHub's Macs. It types, and it puts a program into ~/.local/bin.")

APP, LAB, OUT = pathlib.Path(sys.argv[1]), sys.argv[2], pathlib.Path(sys.argv[3])
HERE = pathlib.Path(__file__).parent
WORK = pathlib.Path(tempfile.mkdtemp(prefix="helium-"))
REPORTS = pathlib.Path.home() / "Library/Logs/DiagnosticReports"
NAME = "Helium Studio"
numbers, problems = {}, []


def run(*command, **more):
    return subprocess.run([str(part) for part in command], capture_output=True, text=True, **more)


def press(key, *modifiers):
    """Types on the keyboard, into whatever is in front. `key` is a text, or the number of a key."""
    what = f"key code {key}" if isinstance(key, int) else f"keystroke {json.dumps(key)}"
    using = f" using {{{', '.join(f'{name} down' for name in modifiers)}}}" if modifiers else ""
    answer = run("osascript", "-e", f'tell application "System Events" to {what}{using}')
    if answer.returncode:
        problems.append(f"The keyboard doesn't work: {answer.stderr.strip()}")


def click(x, y, to=None):
    """Clicks on a place of the display, or drags from there to another one. The window is always at the same place of this display, so
    the places can be read off a picture: what is at 1000, 500 there is at 756, 378 here if the picture is 2000 wide."""
    ways = [(5, x, y), (1, x, y)]
    if to:
        ways += [(6, x + (to[0] - x) * step / 12, y + (to[1] - y) * step / 12) for step in range(1, 13)]
    ways.append((2, *(to or (x, y))))
    script = "ObjC.import('CoreGraphics');" + "".join(
        f"$.CGEventPost(0, $.CGEventCreateMouseEvent(null, {kind}, {{x: {left}, y: {top}}}, 0)); delay(0.05);" for kind, left, top in ways
    )
    answer = run("osascript", "-l", "JavaScript", "-e", script)
    if answer.returncode:
        problems.append(f"The pointer doesn't work: {answer.stderr.strip()}")


def names():
    """What the buttons are called for people who can't see them."""
    found = run("pgrep", "-x", NAME).stdout.split() or ["0"]
    answer = run("swift", HERE / "names.swift", found[-1], timeout=300)
    (OUT / "names of the buttons.txt").write_text(answer.stdout + answer.stderr)


def duration(file):
    found = re.search(r"estimated duration: ([\d.]+)", run("afinfo", file).stdout)
    return round(float(found[1]), 1) if found else None


class Helium:
    """One copy of the app, with songs and settings of its own, and an agent that plays it over MCP."""

    count = 0

    def __init__(self, name, *arguments, song=None, settings={}):
        Helium.count += 1
        self.home = WORK / f"{Helium.count}"
        self.home.mkdir()
        run("defaults", "delete", "HeliumStudioTest")
        for key, value in {"hasMetAgent": True, **settings}.items():
            run("defaults", "write", "HeliumStudioTest", key, *(["-bool", str(value)] if isinstance(value, bool) else ["-string", value]))
        self.name, self.started = name, time.time()
        self.log = open(self.home / "log", "w+")
        self.listener = subprocess.Popen(
            ["log", "stream", "--level", "debug", "--style", "compact", "--predicate", f'process == "{NAME}" AND (subsystem == "HeliumStudio" OR eventMessage CONTAINS "overload")'],
            stdout=self.log, stderr=subprocess.DEVNULL,
        )
        time.sleep(1)
        file = [song] if song else []
        opened = run("open", "-n", "--env", f"HELIUM_HOME={self.home}", "-a", APP, *file, "--args", *arguments)
        assert opened.returncode == 0, opened.stderr
        for _ in range(300):
            if (self.home / "agent.sock").exists():
                break
            time.sleep(0.1)
        else:
            raise AssertionError(f"{name}: the app did not open within 30 seconds.")
        numbers.setdefault("seconds until the app answers", []).append(round(time.time() - self.started, 1))
        self.process = int(run("pgrep", "-n", "-x", NAME).stdout or 0)
        self.helper = subprocess.Popen(
            [APP / "Contents/Helpers/helium-mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env={**os.environ, "HELIUM_HOME": str(self.home)}
        )
        self.asked = 0
        self.ask("initialize", {"protocolVersion": "2025-11-25", "capabilities": {}, "clientInfo": {"name": "try-app", "version": "1"}})
        self.tell({"method": "notifications/initialized"})

    def tell(self, message):
        self.helper.stdin.write(json.dumps({"jsonrpc": "2.0", **message}) + "\n")
        self.helper.stdin.flush()

    def ask(self, method, params):
        self.asked += 1
        self.tell({"id": self.asked, "method": method, "params": params})
        while True:
            line = self.helper.stdout.readline()
            assert line, f"{self.name}: the helper stopped."
            answer = json.loads(line)
            if answer.get("id") == self.asked:
                assert "result" in answer, answer
                return answer["result"]

    def use(self, tool, **arguments):
        """Uses one of the agent's tools. The answer is its text."""
        answer = self.ask("tools/call", {"name": tool, "arguments": arguments})
        text = "\n".join(part.get("text", "") for part in answer["content"])
        assert not answer.get("isError"), f"{self.name}: {tool} {arguments}: {text}"
        return text

    def wait(self, words, seconds=20):
        """Until the song says these words about itself."""
        for _ in range(seconds * 5):
            if words in (song := self.use("session_get")):
                return
            time.sleep(0.2)
        raise AssertionError(f"{self.name}: “{words}” is not in the song: {song[:200]}")

    def steps(self):
        """What was done to the song and still counts."""
        return {line.split(". ", 1)[1] for line in self.use("session_get", detail="steps").split("\nSteps:\n")[-1].splitlines() if ". " in line}

    def picture(self, name, after=1.5, second=False):
        """What the display shows, or the one behind it."""
        time.sleep(after)
        shots = [self.home / "1.png", self.home / "2.png"]
        shot = shots[1 if second else 0]
        for _ in range(3):                                                    # now and then macOS takes none, whatever the app does
            taken = run("screencapture", "-x", *shots)
            if shot.exists():
                break
            print(f"No picture of “{name}” yet: {taken.stderr.strip() or taken.returncode}")
            time.sleep(1)
        else:
            return problems.append(f"There is no picture of “{name}”. macOS says: {taken.stderr.strip() or taken.returncode}")
        run("sips", "-s", "format", "jpeg", "-s", "formatOptions", "82", shot, "--out", OUT / f"{name}.jpg")
        for shot in shots:
            shot.unlink(missing_ok=True)

    def way(self, name, view, count=6):
        """A few small pictures, one right after the other, while one view becomes another."""
        shots = [self.home / f"way {number}.png" for number in range(count)]
        self.use("stage_set", view=view)
        for shot in shots:
            run("screencapture", "-x", "-m", shot)
        (OUT / "on the way").mkdir(exist_ok=True)
        for number, shot in enumerate(shots):
            run("sips", "-Z", "900", "-s", "format", "jpeg", "-s", "formatOptions", "78", shot, "--out", OUT / "on the way" / f"{name}, {number + 1}.jpg")
            shot.unlink(missing_ok=True)
        time.sleep(1)

    def lines(self, since=0):
        self.log.flush()
        return pathlib.Path(self.log.name).read_text(errors="replace").splitlines()[since:]

    def watch(self, seconds):
        """How smoothly it runs for a while: pictures a second, share of one processor core, memory, and gaps in the sound."""
        since = len(self.lines())
        shares = []
        for _ in range(seconds):
            time.sleep(1)
            shares.append(run("ps", "-o", "pcpu=,rss=", "-p", self.process).stdout.split())
        lines = self.lines(since)
        rates = [float(found[1]) for line in lines if (found := re.search(r"([\d.]+) pictures a second", line))]
        shares = [share for share in shares if len(share) == 2]
        return {
            "pictures a second": round(statistics.median(rates), 1) if rates else None,
            "slowest second": min(rates) if rates else None,
            "% of a core": round(statistics.median(float(share[0]) for share in shares)) if shares else None,
            "MB of memory": round(int(shares[-1][1]) / 1024) if shares else None,
            "gaps in the sound": sum("overload" in line for line in lines),
        }

    def explain(self, name):
        """What this Mac is busy with, and what Helium does all the time."""
        busy = run("ps", "-Ao", "pcpu,comm", "-r").stdout.splitlines()[:12]
        run("sample", self.process, "4", "-mayDie", "-file", OUT / f"{name}, time.txt")
        (OUT / f"{name}, busy.txt").write_text("\n".join(busy))

    def quit(self):
        """As with ⌘Q. It has to come to an end by itself."""
        self.helper.stdin.close()
        self.helper.wait(timeout=10)
        press("q", "command")
        for _ in range(100):
            if not run("ps", "-p", self.process, "-o", "pid=").stdout.strip():
                break
            time.sleep(0.1)
        else:
            problems.append(f"{self.name}: the app did not quit within 10 seconds.")
            run("kill", "-9", self.process)
        self.listener.terminate()
        text = "\n".join(self.lines())
        if "A frame failed" in text or "can't be drawn" in text:
            problems.append(f"{self.name}: " + next(line for line in text.splitlines() if "A frame failed" in line or "can't be drawn" in line))
        shutil.copy(self.log.name, OUT / f"{self.name}.log")


# MARK: - What a person sees

def wants_less_motion():
    """Whether apps are asked for less motion, as macOS tells them."""
    return run("osascript", "-l", "JavaScript", "-e", 'ObjC.import("AppKit"); $.NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion').stdout.strip() == "true"


def allow_motion():
    """GitHub's Macs ask for less motion, and then every way from one view to the other is only a plain dissolve."""
    first = wants_less_motion()
    if first:
        run("defaults", "write", "com.apple.universalaccess", "reduceMotion", "-bool", "false")
        run("killall", "cfprefsd")
        time.sleep(1)
    numbers["asked for less motion"] = {"before": first, "during the test": wants_less_motion()}


def tour():
    """Every view, every look, and every panel, with the song that comes with the app."""
    app = Helium("tour", "-playOnLaunch", "YES")
    app.use("playback_set", action="play")
    time.sleep(3)
    for look in ["ring", "orb", "aurora", "bloom", "cell", "pixel", "dream"]:
        app.use("stage_set", view="stage", look=look)
        app.picture(f"stage, {look}", after=3)
        app.way(f"{look} to studio", "studio")
        app.way(f"{look} from studio", "stage")
    app.use("stage_set", look="ring", view="studio")
    app.picture("studio", after=3)
    app.use("stage_set", view="studio", track="Bass")
    app.picture("studio, open track", after=2)
    app.use("section_add", name="Chorus")
    app.use("stage_set", view="studio", track="Drums")
    app.picture("studio, two sections", after=3)
    app.use("stage_set", view="projector")
    app.picture("projector", after=3)
    app.use("stage_set", project=True)
    app.picture("projector, on the second screen", after=3, second=True)
    app.use("stage_set", project=False, view="stage")
    print(app.use("session_export", format="wav"))
    files = list(app.home.glob("Exports/*.wav"))
    if files:
        shutil.copy(files[0], OUT / "exported by the app.wav")
        numbers["seconds of music in the exported song"] = duration(files[0])
    else:
        problems.append("tour: the exported song is not there.")
    press("k", "command")
    app.picture("agents", after=3)
    press(53)                                                                 # Esc
    time.sleep(1)
    press(",", "command")
    app.picture("settings", after=2)
    press("w", "command")
    time.sleep(1)
    app.use("session_new", title="Something new", bpm=100)
    app.picture("empty song", after=3)
    app.use("stage_set", look="orb")
    time.sleep(2)
    app.way("empty song, orb to studio", "studio")
    app.way("empty song, orb from studio", "stage")
    app.use("stage_set", look="ring")
    app.use("stage_set", view="sounds")
    app.picture("sounds, empty", after=3)
    app.use("stage_set", view="song")
    app.picture("song, empty", after=3)
    app.quit()


def song():
    """A loop becomes a whole song. Its blocks, its parts, its versions, and a long part of it in the studio."""
    app = Helium("song", "-playOnLaunch", "YES")
    app.use("playback_set", action="play")
    app.use("stage_set", view="song")
    app.picture("song, only a loop", after=4)
    click(724, 514)                                                           # "Make it a song"
    app.wait("It goes Intro, Verse, Chorus")
    app.picture("song, made of the loop", after=4)
    click(478, 175)                                                           # the first verse, over its blocks
    app.picture("song, a part is chosen", after=1)
    press(53)                                                                 # Esc
    click(580, 515)                                                           # the piano in the first chorus
    app.picture("song, a block is chosen", after=1)
    press(53)
    before = app.steps()
    click(973, 743, to=(768, 743))                                            # the drums of the outro go into the break
    app.picture("song, a block was moved", after=1.5)
    if not app.steps() - before:
        problems.append("song: dragging a block did nothing.")
    press("z", "command")
    time.sleep(1)
    if app.steps() != before:
        problems.append(f"song: one undo left something of the drag behind: {app.steps() - before}.")
    click(1234, 487)                                                          # something that was said long before
    app.picture("song, looking back", after=2)
    press("z", "command")
    app.picture("song, back again", after=2)
    app.use("version_set", name="With less")
    app.use("blocks_set", track="Drums", section="Verse", action="remove", to=16)
    app.use("blocks_set", track="Lead", section="Chorus", to_section="Verse 2", at=16, to=16)
    app.use("playback_set", section="Verse", mode="song")
    app.picture("song, another version", after=5)
    click(640, 400)
    app.picture("song, after a click", after=1)
    press(53)
    app.use("stage_set", view="studio")
    app.picture("studio, a long part", after=3)
    app.use("playback_set", section="Verse", mode="loop")
    app.use("stage_set", view="studio", track="Bass")
    app.picture("studio, an open track in a long part", after=3)
    app.use("stage_set", view="stage")
    app.picture("stage, a long part", after=3)
    app.use("version_set", action="open", name="First version")
    app.wait("version “First version”")
    app.use("stage_set", view="song")
    app.picture("song, back in the first version", after=3)
    numbers["the whole song"] = app.watch(8)
    names()
    app.quit()


def talk():
    """Somebody types a sentence, an agent that Helium starts plays it, and one undo takes it back."""
    folder = pathlib.Path.home() / ".local/bin"
    folder.mkdir(parents=True, exist_ok=True)
    shutil.copy(HERE / "stand-in-agent.py", folder / "agy")
    (folder / "agy").chmod(0o755)
    app = Helium("agent", settings={"musician": "agy", "hasTalked": True})
    app.use("playback_set", action="play")
    app.wait("122 BPM, playing")
    press("t", "command", "shift")
    time.sleep(1)
    press("Make it dreamier")
    app.picture("typing", after=0.5)
    press(36)                                                                 # Return
    start = time.time()
    app.picture("the agent at work", after=0.5)
    app.wait("Bass quieter", 40)
    numbers["seconds until the agent's change is there"] = round(time.time() - start, 1)
    if not {"100 beats per minute", "Bass quieter"} <= app.steps():
        problems.append(f"agent: the sentence did not reach the song: {app.steps()}")
    app.picture("after the agent")
    if not any("Make it dreamier" in file.read_text() for file in app.home.rglob("*.helium")):
        problems.append("agent: the song doesn't remember what was said.")
    press("z", "command")
    app.wait("122 BPM")
    if left := {"100 beats per minute", "Bass quieter"} & app.steps():
        problems.append(f"agent: one undo left something of the sentence behind: {', '.join(sorted(left))}.")
    app.quit()


def sounds():
    """An agent makes sounds, out of nothing and out of what other people made, and the song plays them."""
    app = Helium("sounds")

    def timed(what, tool, **arguments):
        start = time.time()
        text = app.use(tool, **arguments)
        numbers[f"seconds until {what}"] = round(time.time() - start, 1)
        return text

    # Three to choose from. They stay above the pill until one of them is in the song.
    def drums(name, low, dirt):
        kick = {"layers": [{"source": "sine", "pitch": [[0, 24], [0.08, 0]], "shape": [[0, 1], [0.25, 0]], "drive": dirt}]}
        snare = {"layers": [{"source": "noise", "cutoff": low, "shape": [[0, 1], [0.18, 0]]}]}
        return {"name": name, "hits": [{"drum": "kick", "recipe": kick}, *({"drum": drum, "recipe": snare} for drum in ("clap", "open hat"))]}
    app.use("playback_set", action="play")
    print(app.use("sound_make", sounds=[drums("Dry drums", 2500, 0), drums("Wet drums", 5000, 0.2), drums("Big drums", 9000, 0.6)]))
    app.picture("versions of a sound, the first is heard", after=0.5)
    time.sleep(16)
    click(703, 784)                                                           # the second one
    app.picture("versions of a sound, one again", after=0.6)
    time.sleep(5)
    click(939, 784)                                                           # "Use It"
    app.picture("versions of a sound, where to", after=1)
    press(53)                                                                 # Esc
    app.use("track_update", track="Drums", instrument="Wet drums")
    app.picture("versions of a sound, one is chosen", after=2)
    press("z", "command")
    app.picture("versions of a sound, back again", after=1.5)
    app.use("playback_set", action="pause")

    horns = {"layers": [
        {"source": "saw", "players": 7, "detune": 14, "loose": 0.8, "width": 0.9, "cutoff": [[0, 350], [0.12, 1500]], "shape": [[0, 0], [0.09, 1]], "drive": 0.2},
        {"source": "trumpet", "players": 3, "level": -6},
    ], "finish": {"space": 0.4, "space_time": 2.8}}
    print(timed("a new sound is there", "sound_make", sounds=[{"name": "Valley horns", "note": "C3", "recipe": horns}]))
    app.picture("a new sound on its own", after=0.7)
    app.use("stage_set", view="sounds")
    app.picture("sounds, an idea", after=3)
    timed("a dial has turned it", "sound_set", sound="Valley horns", dials={"size": 0.5, "distance": 0.2}, keep=True, play=False)

    # Every Mac has this plug-in, with 128 instruments in it.
    print(timed("a plug-in is recorded", "sound_make", sounds=[{"name": "Slow strings", "recipe": {"layers": [{"source": {"plugin": "DLSMusicDevice", "program": 49}}]}}], play=False))

    folder = WORK / "Dusty drums"
    folder.mkdir()
    for name, start, end, fall in [("Kick 1", 160, 48, 9), ("Kick 2", 210, 42, 12), ("Snare 1", 900, 190, 16), ("Glass A4", 440, 440, 3)]:
        turn, samples = 0.0, bytearray()
        for index in range(44_100):
            second = index / 44_100
            turn += (end + (start - end) * math.exp(-second * 30)) / 44_100
            samples += struct.pack("<h", int(24_000 * math.sin(2 * math.pi * turn) * math.exp(-second * fall)))
        with wave.open(str(folder / f"{name}.wav"), "wb") as file:
            file.setparams((1, 2, 44_100, 0, "NONE", ""))
            file.writeframes(samples)
    run("ditto", "-c", "-k", "--keepParent", folder, f"{folder}.zip")
    shutil.rmtree(folder)
    print(timed("a pack is taken in", "pack_add", file=f"{folder}.zip", credit="Made by the test"))

    app.picture("sounds, their packs", after=3)
    click(872, 652)                                                           # "Keep It"
    app.picture("sounds, kept", after=1)
    click(1146, 291)                                                          # the horns, in the pack
    time.sleep(1.5)
    press("g")
    app.picture("sounds, while one is heard", after=0.3)
    click(287, 720, to=(370, 720))                                            # brighter
    app.picture("sounds, a dial was turned", after=2)
    press("z", "command")
    app.picture("sounds, turned back", after=2)
    press("z", "command")                                                     # and once more: not in the pack after all
    app.picture("sounds, not kept after all", after=1)
    press("z", "command", "shift")
    time.sleep(1)

    app.use("track_remove", track="Drums")
    app.use("track_add", name="Beat", instrument="Dusty drums kit", notes=[{"pitches": ["kick"], "beats": [0, 4, 8, 12]}, {"pitches": ["snare"], "beats": [2, 6, 10, 14]}])
    app.use("track_add", name="Horns", instrument="Valley horns", notes=[{"pitches": ["D3", "A3", "D4"], "beats": [0, 8], "length": 6}])
    app.use("track_add", name="Strings", instrument="Slow strings", notes=[{"pitches": ["D4", "F4", "A4"], "beats": [0], "length": 16}])
    app.use("playback_set", action="play", mode="loop")
    app.use("stage_set", view="studio", track="Horns")
    app.wait("“Valley horns”")
    time.sleep(4)
    numbers["sounds of an agent"] = app.watch(8)
    app.picture("studio, sounds of an agent", after=0)
    kept = [file.name for file in app.home.glob("Sounds/*.heliumpack")]
    if len(kept) != 2:
        problems.append(f"sounds: there should be two packs, and there are {kept}.")
    app.use("session_export", format="wav")
    for file in app.home.glob("Exports/*.wav"):
        shutil.copy(file, OUT / "sounds of an agent, in a song.wav")
    if not any('"Valley horns"' in file.read_text() for file in app.home.rglob("*.helium")):
        problems.append("sounds: the song has no copy of the sound that it plays.")
    app.quit()


# MARK: - What it takes

def heavy():
    """24 tracks at once, for one loop and for a whole song, and a song with sections and a sound file."""
    made = WORK / "songs"
    assert not (grown := run(LAB, "grow", made)).returncode, grown.stderr
    for title, name in [("Everybody", "24 tracks"), ("Sections", "sections and a sound file")]:
        app = Helium(name, song=made / f"{title}.helium")
        app.wait(f"“{title}”")
        app.use("playback_set", action="play", mode="loop")
        app.wait("playing")
        time.sleep(5)
        numbers[f"{name}: ring"] = app.watch(15)
        app.picture(f"{name}, ring", after=0)
        app.use("stage_set", view="studio")
        time.sleep(3)
        numbers[f"{name}: timeline"] = app.watch(15)
        app.picture(f"{name}, timeline", after=0)
        numbers[f"{name}: seconds for an answer to an agent"] = answers(app)
        if title == "Everybody":
            app.use("song_arrange")
        app.use("stage_set", view="song")
        app.use("playback_set", mode="song")
        time.sleep(3)
        numbers[f"{name}: whole song"] = app.watch(15)
        app.explain(f"{name}, whole song")
        app.picture(f"{name}, whole song", after=0)
        if title == "Everybody":
            numbers[f"{name}: seconds for an answer to an agent, in a whole song"] = answers(app)
        app.quit()


def answers(app):
    """How long an agent waits after it changed something."""
    waits = []
    for level in [-3, -6, -9, -4, -7, -10, -5, -8]:
        start = time.time()
        app.use("mix_set", track="Bass", level=level)
        waits.append(time.time() - start)
    return {"usual": round(statistics.median(waits), 2), "longest": round(max(waits), 2)}


def crashes(since):
    for report in REPORTS.glob("*.ips"):
        if NAME in report.name or "helium" in report.name.lower():
            if report.stat().st_mtime > since:
                shutil.copy(report, OUT)
                problems.append(f"Something crashed: {report.name}")


began = time.time()
OUT.mkdir(parents=True, exist_ok=True)
allow_motion()
for part in [tour, song, talk, sounds, heavy]:
    try:
        part()
    except Exception as error:                                                # the other parts can still say something
        problems.append(f"{part.__name__}: {type(error).__name__}: {error}")
        run("screencapture", "-x", OUT / f"{part.__name__}, when it failed.png")
        run("pkill", "-9", "-x", NAME)
        time.sleep(2)
crashes(began)

(OUT / "numbers.json").write_text(json.dumps(numbers, indent=2, ensure_ascii=False))
rows = [f"| {name} | {', '.join(f'{key} {value}' for key, value in result.items()) if isinstance(result, dict) else result} |" for name, result in numbers.items()]
summary = "\n".join(["## The app on a virtual Mac", "", *(f"- ❌ {problem}" for problem in problems), "", "| What | Result |", "| --- | --- |", *rows, ""])
print(summary)
if place := os.environ.get("GITHUB_STEP_SUMMARY"):
    open(place, "a").write(summary)
sys.exit(1 if problems else 0)
