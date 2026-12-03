#!/usr/bin/env python3
"""Runs the real daemon against stub tools under umask 022 and checks file modes,
and what the agent session is started with."""
import json
import os
import stat
import subprocess
import sys
import tempfile
import time
import unittest

DAEMON = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bin", "omarchy-voice")

CLAUDE = """#!/usr/bin/env python3
import json, sys
open("agent-file", "w").close()
json.dump(sys.argv[1:], open("agent-args", "w"))
print("stub stderr", file=sys.stderr, flush=True)
print(json.dumps({"type": "system", "subtype": "init"}), flush=True)
for line in sys.stdin:
    text = json.loads(line).get("message", {}).get("content")
    if text:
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


class PrivacyTest(unittest.TestCase):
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

    def test_fresh_install(self):
        self.start()
        self.cli("mute", "on")
        self.cli("talk-start")
        self.cli("talk-stop")
        self.wait(lambda: self.status().get("reply") == "reply to secret request")
        self.assert_private()
        self.assertLessEqual({"state.json", "session-id", "claude.log", "muted"}, set(os.listdir(self.state)))
        with open(os.path.join(self.home, "transcript-dir-mode")) as f:
            self.assertEqual(f.read().strip(), "700")
        self.assertEqual(os.listdir(os.path.join(self.run_dir, "omarchy-voice")), [])
        # The agent keeps the user's own umask for the files it creates.
        self.assertEqual(mode(os.path.join(self.work, "agent-file")), 0o644)

    def test_agent_scope(self):
        self.start()
        with open(os.path.join(self.work, "agent-args")) as f:
            args = json.load(f)
        # Only the tools a voice request needs, and none of the user's MCP servers.
        self.assertEqual(args[args.index("--tools") + 1],
                         "Bash,Read,Glob,Grep,Edit,Write,WebSearch,WebFetch,Skill")
        self.assertIn("--strict-mcp-config", args)
        # No hands-free listening: only a held key starts a recording.
        self.assertTrue(self.cli("dialog", "on").startswith("unknown command"))
        self.assertNotIn("dialog", self.status())

    def test_existing_install_is_migrated(self):
        os.makedirs(self.state)
        os.chmod(self.state, 0o755)
        for name in ("state.json", "session-id", "claude.log", "muted", "old-backup"):
            path = os.path.join(self.state, name)
            with open(path, "w") as f:
                f.write("old-session" if name == "session-id" else "")
            os.chmod(path, 0o644)
        outside = os.path.join(self.home, "outside")
        open(outside, "w").close()
        os.chmod(outside, 0o644)
        os.symlink(outside, os.path.join(self.state, "link"))
        legacy = os.path.join(self.run_dir, "omarchy-voice-transcript.txt")
        for path in (legacy, legacy + ".done"):
            open(path, "w").close()
        self.start()
        self.assert_private()
        self.assertEqual(mode(outside), 0o644)
        self.assertFalse(os.path.exists(legacy) or os.path.exists(legacy + ".done"))
        self.assertEqual(self.status()["session_id"], "old-session")

    def test_symlinked_state_is_refused(self):
        target = os.path.join(self.home, "elsewhere")
        os.mkdir(target)
        os.chmod(target, 0o755)
        os.mkdir(os.path.dirname(self.state))
        os.symlink(target, self.state)
        result = subprocess.run([sys.executable, DAEMON, "daemon"], env=self.env,
                                capture_output=True, timeout=10)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual((mode(target), os.listdir(target)), (0o755, []))


if __name__ == "__main__":
    unittest.main()
