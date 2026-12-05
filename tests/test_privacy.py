#!/usr/bin/env python3
"""File modes of the daemon's state, and what the agent session is started with."""
import json
import os
import subprocess
import sys
import unittest

from harness import DAEMON, DaemonCase, mode


class PrivacyTest(DaemonCase):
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
                         "Bash,Read,Glob,Grep,Edit,Write,WebSearch,WebFetch")
        self.assertIn("--strict-mcp-config", args)
        # No skills: a skill's tool grants would approve actions without the card.
        self.assertIn("--disable-slash-commands", args)
        # Every action Claude Code does not allow by itself is asked of the daemon.
        self.assertNotIn("bypassPermissions", args)
        self.assertEqual(args[args.index("--permission-mode") + 1], "manual")
        self.assertEqual(args[args.index("--permission-prompt-tool") + 1], "stdio")
        # No allow rules, hooks or plugins from user or project settings.
        self.assertEqual(args[args.index("--setting-sources") + 1], "")
        settings = json.loads(args[args.index("--settings") + 1])
        self.assertTrue(settings["disableAllHooks"])
        # Only deny rules: nothing is pre-approved behind the daemon's back.
        self.assertEqual(set(settings["permissions"]), {"deny"})
        self.assertEqual(set(settings), {"disableAllHooks", "permissions", "autoMode"})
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
