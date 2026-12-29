#!/usr/bin/env python3
"""Stands in for Antigravity's command-line program, so that a test needs no account. Helium starts it like the real one.

It understands no words. Whatever it is asked, it makes the song slower and the bass softer, with the tools that Helium hands it.
"""

import json
import os
import subprocess
import sys
import time

if "--version" in sys.argv:
    print("agy 1.9.9")
    sys.exit(0)


def send(message):
    print(json.dumps({"jsonrpc": "2.0", **message}), flush=True)


class Tools:
    """Helium's tools, over MCP, from the server that Helium names."""

    def __init__(self, server):
        environment = {**os.environ, **{entry["name"]: entry["value"] for entry in server.get("env", [])}}
        self.helper = subprocess.Popen([server["command"], *server.get("args", [])], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env=environment)
        self.count = 0
        self.ask("initialize", {"protocolVersion": "2025-11-25", "capabilities": {}, "clientInfo": {"name": "antigravity-client", "version": "1.9.9"}})
        self.write({"method": "notifications/initialized"})

    def write(self, message):
        self.helper.stdin.write(json.dumps({"jsonrpc": "2.0", **message}) + "\n")
        self.helper.stdin.flush()

    def ask(self, method, params):
        self.count += 1
        self.write({"id": self.count, "method": method, "params": params})
        while (answer := json.loads(self.helper.stdout.readline())).get("id") != self.count:
            pass
        return answer

    def use(self, tool, **arguments):
        return self.ask("tools/call", {"name": tool, "arguments": arguments})


sessions = {}
for line in sys.stdin:
    message = json.loads(line)
    method, params = message.get("method"), message.get("params", {})
    if method == "initialize":
        result = {"protocolVersion": 1, "agentCapabilities": {"_meta": {"antigravity": {"systemPrompt": {"append": True}}}}, "authMethods": []}
    elif method == "session/new":
        name = f"s{len(sessions) + 1}"
        sessions[name] = params["mcpServers"][0]
        result = {"sessionId": name}
    elif method == "session/prompt":
        name = params["sessionId"]
        if isinstance(sessions[name], dict):
            sessions[name] = Tools(sessions[name])
        time.sleep(1)
        sessions[name].use("tempo_set", bpm=100)
        sessions[name].use("mix_set", track="Bass", level=-6)
        send({"method": "session/update", "params": {"sessionId": name, "update": {"sessionUpdate": "agent_message_chunk", "content": {"type": "text", "text": "Slower and softer."}}}})
        result = {"stopReason": "end_turn"}
    else:
        result = {}
    if "id" in message and method:
        send({"id": message["id"], "result": result})
