"""Starts the built helper the way an agent does, and checks that it says what the tools are without opening the app."""

import json
import subprocess
import sys

TOOLS = {
    "session_get", "session_new", "track_add", "track_update", "track_remove", "chords_set", "sound_make", "sounds_get", "sound_set", "pack_add",
    "notes_write", "effect_set", "mix_set", "tempo_set", "playback_set", "stage_set", "undo", "voice_next", "hum_get",
    "vocals_record", "vocals_set", "plugins_find", "plugin_set", "section_add", "section_set", "order_set", "song_arrange", "blocks_set", "version_set", "audio_add", "audio_set", "session_export", "reference_get",
}

helper = subprocess.Popen([sys.argv[1]], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)


def send(message):
    helper.stdin.write(json.dumps({"jsonrpc": "2.0", **message}) + "\n")
    helper.stdin.flush()


def ask(number, method, params):
    send({"id": number, "method": method, "params": params})
    answer = json.loads(helper.stdout.readline())
    assert answer["id"] == number and "result" in answer, answer
    return answer["result"]


client = {"name": "check", "version": "1"}
started = ask(1, "initialize", {"protocolVersion": "2025-11-25", "capabilities": {}, "clientInfo": client})
assert started["instructions"], "The helper has no instructions for the agent."
send({"method": "notifications/initialized"})
tools = {tool["name"] for tool in ask(2, "tools/list", {})["tools"]}
assert tools == TOOLS, f"Missing: {sorted(TOOLS - tools)}. Not expected: {sorted(tools - TOOLS)}."
assert subprocess.run(["pgrep", "-x", "Helium Studio"], stdout=subprocess.DEVNULL).returncode, "The app was opened."
helper.stdin.close()
assert helper.wait(timeout=10) == 0, "The helper did not close with the agent."
print(f"{started['serverInfo']['title']} {started['serverInfo']['version']}: {len(tools)} tools")
