#!/usr/bin/env python3
"""Consequential actions wait for a confirmation by key; harmless ones run."""
import importlib.machinery
import importlib.util
import json
import os
import unittest

from harness import DAEMON, DaemonCase, mode

loader = importlib.machinery.SourceFileLoader("omarchy_voice", DAEMON)
spec = importlib.util.spec_from_loader("omarchy_voice", loader)
voice = importlib.util.module_from_spec(spec)
loader.exec_module(voice)


class RulesTest(unittest.TestCase):
    def allowed(self, command, rules=()):
        return voice.is_allowed("Bash", {"command": command}, list(rules))

    def test_harmless_commands_run(self):
        for command in ("hyprctl activeworkspace -j",
                        "hyprctl clients -j 2>/dev/null | jq -r '.[].class' | head",
                        "hyprctl eval \"hl.dispatch(hl.dsp.layout('togglesplit'))\"",
                        "omarchy-theme-set catppuccin", "omarchy theme set tokyo-night",
                        "wpctl set-volume @DEFAULT_AUDIO_SINK@ 50%", "echo 'a;b' | wc -c"):
            self.assertTrue(self.allowed(command), command)

    def test_consequential_commands_ask(self):
        for command in ("rm -rf ~/Work/tmp", "git push", "ls ~ && rm x", "ls; rm -rf /",
                        "echo hi > ~/.bashrc", "echo $(rm x)", "ls\nrm x", "ls & rm x",
                        "FOO=1 ls", "/tmp/evil/hyprctl", "sort -o out in",
                        "hyprctl eval \"hl.exec_cmd('rm -rf ~')\"", "hyprctl dispatch exec kitty",
                        "omarchy update", "omarchy theme install https://example.com/x",
                        "omarchy-launch-or-focus x 'rm -rf ~'", "omarchy-pkg-remove foo"):
            self.assertFalse(self.allowed(command), command)

    def test_always_covers_the_program_only(self):
        self.assertEqual(voice.describe_request("Bash", {"command": "ls && rm -r x"})[2], ["run:rm"])
        self.assertTrue(self.allowed("rm -r y | head", ["run:rm"]))
        self.assertFalse(self.allowed("rm -r y && git push", ["run:rm"]))
        # Nothing to remember for a line that cannot be judged.
        self.assertIsNone(voice.describe_request("Bash", {"command": "echo $(rm x)"})[2])

    def test_files_and_hosts(self):
        rules = voice.describe_request("Write", {"file_path": "/home/u/notes/a.md"})[2]
        self.assertEqual(rules, ["files:/home/u/notes"])
        self.assertTrue(voice.is_allowed("Edit", {"file_path": "/home/u/notes/sub/b.md"}, rules))
        self.assertFalse(voice.is_allowed("Edit", {"file_path": "/home/u/notes-old/b.md"}, rules))
        self.assertFalse(voice.is_allowed("Write", {"file_path": "/home/u/a.md"}, []))
        fetch = voice.describe_request("WebFetch", {"url": "https://example.com/a"})[2]
        self.assertTrue(voice.is_allowed("WebFetch", {"url": "https://example.com/b"}, fetch))
        self.assertFalse(voice.is_allowed("WebFetch", {"url": "https://example.org/"}, fetch))
        self.assertTrue(voice.is_allowed("Read", {"file_path": "/etc/hostname"}, []))


class ConfirmTest(DaemonCase):
    def start(self, timeout="10"):
        self.env["OMARCHY_VOICE_CONFIRM_TIMEOUT"] = timeout
        super().start()
        self.cli("mute", "on")

    def ask(self, text):
        self.cli("ask", text)

    def reply(self):
        self.wait(lambda: self.status().get("state") == "idle" and self.status().get("reply"))
        return self.status()["reply"]

    def wait_confirm(self):
        self.wait(lambda: self.status().get("state") == "confirm")
        return self.status()["confirm"]

    def test_harmless_command_runs_without_asking(self):
        self.start()
        self.ask("DO:hyprctl clients -j")
        self.assertEqual(self.reply(), "allowed")

    def test_enter_allows(self):
        self.start()
        self.ask("DO:rm -r tmp")
        confirm = self.wait_confirm()
        self.assertEqual((confirm["action"], confirm["detail"], confirm["always"]), ("run", "rm -r tmp", "rm"))
        self.assertEqual(self.cli("allow").strip(), "allow")
        self.assertEqual(self.reply(), "allowed")
        self.assertIsNone(self.status()["confirm"])

    def test_escape_declines(self):
        self.start()
        self.ask("DO:rm -r tmp")
        self.wait_confirm()
        self.cli("deny")
        self.assertTrue(self.reply().startswith("denied: The user declined"))

    def test_no_answer_declines(self):
        self.start(timeout="1")
        self.ask("DO:rm -r tmp")
        self.wait_confirm()
        self.assertTrue(self.reply().startswith("denied: The user did not confirm"))

    def test_speaking_again_declines(self):
        self.start()
        self.ask("DO:rm -r tmp")
        self.wait_confirm()
        self.cli("hush")
        self.assertTrue(self.reply().startswith("denied:"))

    def test_always_is_remembered(self):
        self.start()
        self.ask("DO:rm -r tmp")
        self.wait_confirm()
        self.cli("allow", "always")
        self.assertEqual(self.reply(), "allowed")
        path = os.path.join(self.state, "permissions.json")
        self.assertEqual(mode(path), 0o600)
        with open(path) as f:
            self.assertEqual(json.load(f), {"always": ["run:rm"]})
        self.ask("DO:rm -r other")
        self.wait(lambda: self.status().get("prompt") == "DO:rm -r other")
        self.assertEqual(self.reply(), "allowed")
        self.assertEqual(self.cli("permissions").strip(), "run:rm")
        self.cli("permissions", "clear")
        self.ask("DO:rm -r third")
        self.wait_confirm()
        self.cli("deny")


if __name__ == "__main__":
    unittest.main()
