#!/usr/bin/env python3
"""Shared test harness: runs the real daemon against stub tools under umask 022."""
import json
import os
import stat
import subprocess
import sys
import tempfile
import time
import unittest

DAEMON = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bin", "omarchy-voice")

# Like Claude Code in stream-JSON mode. "DO:<command>" asks the daemon for
# permission to run <command> in Bash, "WRITE:<path>" to write a file, the way
# --permission-prompt-tool stdio does, and replies with the decision and the input
# it would run with.
CLAUDE = """#!/usr/bin/env python3
import json, os, sys
open("agent-file", "w").close()
json.dump(sys.argv[1:], open("agent-args", "w"))
print("stub stderr", file=sys.stderr, flush=True)
print(json.dumps({"type": "system", "subtype": "init"}), flush=True)
for line in sys.stdin:
    message = json.loads(line)
    if message.get("type") == "control_request":
        with open("agent-controls", "a") as f:
            f.write(json.dumps(message["request"]) + "\\n")
        request = message["request"]
        # Like Claude Code: a mode switch is confirmed with the mode now in force
        # ("manual" reads back as "default"), unless the test makes it hang.
        if request.get("subtype") == "set_permission_mode" and not os.path.exists("agent-ignores-mode"):
            mode = "default" if request["mode"] == "manual" else request["mode"]
            print(json.dumps({"type": "control_response", "response": {
                "subtype": "success", "request_id": message["request_id"], "response": {"mode": mode}}}), flush=True)
        continue
    text = message.get("message", {}).get("content")
    if not text:
        continue
    if text.startswith(("DO:", "WRITE:")):
        if text.startswith("DO:"):
            tool, inp = "Bash", {"command": text[3:]}
        else:
            tool, inp = "Write", {"file_path": text[6:], "content": "hello"}
        print(json.dumps({"type": "control_request", "request_id": "r1", "request": {
            "subtype": "can_use_tool", "tool_name": tool, "input": inp}}), flush=True)
        # Other control messages (an interrupt) may arrive before the answer.
        while True:
            reply = json.loads(sys.stdin.readline())
            if reply.get("type") == "control_response":
                break
        answer = reply["response"]["response"]
        if answer["behavior"] == "allow":
            updated = answer["updatedInput"]
            result = "allowed: " + (updated.get("command") or updated.get("file_path"))
        else:
            result = "denied: " + answer["message"]
        print(json.dumps({"type": "result", "result": result}), flush=True)
    else:
        print(json.dumps({"type": "result", "result": "reply to " + text}), flush=True)
"""

# Like voxtype: the transcript and a .done marker, both with the default umask.
VOXTYPE = """#!/usr/bin/env bash
case "$1 $2" in
"record start") echo "${3#--file=}" >"$HOME/target" ;;
"record stop")
  target=$(<"$HOME/target")
  echo "secret request" >"$target"
  echo done >"$target.done"
  stat -c %a "$(dirname "$target")" >"$HOME/transcript-dir-mode" ;;
"status ") echo idle ;;
esac
"""


def mode(path):
    return stat.S_IMODE(os.lstat(path).st_mode)


class DaemonCase(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.home = self.tmp.name
        self.bin, self.run_dir, self.work = (os.path.join(self.home, d) for d in ("bin", "run", "work"))
        for path in (self.bin, self.run_dir, self.work):
            os.mkdir(path)
        self.state = os.path.join(self.home, "state", "omarchy-voice")
        stubs = {"claude": CLAUDE, "voxtype": VOXTYPE}
        for name in ("pw-play", "speak", "omarchy-shell"):
            stubs[name] = "#!/bin/sh\nexit 0\n"
        for name, text in stubs.items():
            path = os.path.join(self.bin, name)
            with open(path, "w") as f:
                f.write(text)
            os.chmod(path, 0o755)
        self.env = {"HOME": self.home, "PATH": self.bin + ":/usr/bin:/bin",
                    "XDG_RUNTIME_DIR": self.run_dir, "XDG_STATE_HOME": os.path.dirname(self.state),
                    "OMARCHY_VOICE_WORKDIR": self.work,
                    "OMARCHY_VOICE_CLAUDE": os.path.join(self.bin, "claude")}

    def start(self):
        self.proc = subprocess.Popen([sys.executable, DAEMON, "daemon"], env=self.env, umask=0o022,
                                     stderr=subprocess.DEVNULL)
        self.addCleanup(self.stop)
        self.wait(lambda: self.status().get("state") == "idle")

    def stop(self):
        if self.proc.poll() is None:
            self.proc.terminate()
            self.proc.wait(timeout=10)

    def cli(self, *args):
        return subprocess.run([sys.executable, DAEMON, *args], env=self.env,
                              capture_output=True, text=True).stdout

    def status(self):
        try:
            return json.loads(self.cli("status"))
        except ValueError:
            return {}

    def wait(self, condition):
        deadline = time.time() + 10
        while time.time() < deadline:
            if condition():
                return
            time.sleep(0.1)
        self.fail("timed out")

    def assert_private(self):
        self.assertEqual(mode(self.state), 0o700)
        for name in os.listdir(self.state):
            path = os.path.join(self.state, name)
            if not os.path.islink(path):
                self.assertEqual(mode(path), 0o600, name)
