#!/usr/bin/env python3
"""Consequential actions wait for a confirmation by key; only fixed operations with
checked arguments run without one."""
import shutil
import importlib.machinery
import importlib.util
import json
import os
import tempfile
import unittest

from harness import DAEMON, DaemonCase, mode

loader = importlib.machinery.SourceFileLoader("omarchy_voice", DAEMON)
spec = importlib.util.spec_from_loader("omarchy_voice", loader)
voice = importlib.util.module_from_spec(spec)
loader.exec_module(voice)

PROGRAMS = ("hyprctl", "jq", "head", "sleep", "omarchy", "omarchy-theme-set", "omarchy-toggle-nightlight",
            "timeout", "wpctl", "brightnessctl", "playerctl", "echo", "wc", "ls", "sort", "tail", "date",
            "printf", "grep", "notify-send", "rm", "git", "cut")


def stub_programs(directory):
    """Executables to resolve without depending on what the machine has installed."""
    for name in PROGRAMS:
        path = os.path.join(directory, name)
        with open(path, "w") as f:
            f.write("#!/bin/sh\n")
        os.chmod(path, 0o755)


class RulesTest(unittest.TestCase):
    def setUp(self):
        # A theme to set, without depending on the machine the tests run on.
        self.themes = tempfile.TemporaryDirectory()
        os.mkdir(os.path.join(self.themes.name, "tokyo-night"))
        self.saved = voice.THEME_DIRS, voice.SAFE_PATH
        voice.THEME_DIRS = (self.themes.name,)
        self.bin = tempfile.TemporaryDirectory()
        stub_programs(self.bin.name)
        voice.SAFE_PATH = self.bin.name

    def tearDown(self):
        voice.THEME_DIRS, voice.SAFE_PATH = self.saved
        self.themes.cleanup()
        self.bin.cleanup()

    def auto(self, command, rules=()):
        return voice.auto_input("Bash", {"command": command}, list(rules))

    def test_fixed_operations_run(self):
        for command in ("hyprctl activeworkspace -j",
                        "hyprctl clients -j 2>/dev/null | jq -r '.[].class' | head",
                        "hyprctl dispatch 'hl.dsp.focus({ window = \"address:0x5565\" })'",
                        "hyprctl dispatch 'hl.dsp.layout(\"togglesplit\")'; sleep 0.5",
                        "hyprctl eval \"hl.dispatch(hl.dsp.layout('togglesplit'))\"",
                        "omarchy-theme-set tokyo-night", "omarchy theme set \"Tokyo Night\"",
                        "timeout 90 omarchy theme set tokyo-night </dev/null",
                        "omarchy audio output volume +5", "omarchy-toggle-nightlight",
                        "wpctl set-volume @DEFAULT_AUDIO_SINK@ 50%", "brightnessctl set 40%",
                        "playerctl -p spotify play-pause", "echo 'a;b' | wc -c", "ls ~/Work",
                        "sort -nr -k2 x", "tail -n 5 x", "date +%H:%M", "grep -i -m 3 foo x",
                        "notify-send -u low Title Body"):
            self.assertIsNotNone(self.auto(command), command)

    def test_other_commands_ask(self):
        for command in ("rm -rf ~/Work/tmp", "git push", "ls ~ && rm x", "ls; rm -rf /",
                        "echo hi > ~/.bashrc", "echo $(rm x)", "echo $HOME", "ls\nrm x", "ls & rm x",
                        "FOO=1 ls", "/tmp/evil/hyprctl", "sort -o out in", "sort -uo out in",
                        "tail -f /var/log/x", "date -s 2020-01-01",
                        # Abbreviated long options and builtins that change shell state.
                        "sort --ou=out in", "sort --output=out in", "sort --compress-prog=sh in",
                        "tail --fo x", "date --se=2020-01-01", "printf -v PATH /tmp/evil",
                        "printf -v PATH /tmp/evil; ls", "echo -x", "cd /tmp", "export PATH=/tmp",
                        "source x", ". x", "eval ls", "exec ls", "alias ls=rm",
                        "grep --include=x foo", "jq -f filter.jq", "jq --arg a b .",
                        "ls --hyperlink", "notify-send -A ok title",
                        "sort x -o out", "grep foo x -f patterns -o",
                        "hyprctl eval \"hl.exec_cmd('rm -rf ~')\"", "hyprctl dispatch exec kitty",
                        "hyprctl dispatch 'hl.dsp.exec_cmd(\"kitty\")'",
                        "hyprctl dispatch 'hl.dsp.window.close({ window = \"address:0x1\" })'",
                        "hyprctl dispatch 'hl.dsp.focus({ window = os.getenv(\"X\") })'",
                        "hyprctl keyword general:gaps_in 0", "hyprctl reload",
                        "omarchy update", "omarchy theme install https://example.com/x",
                        "omarchy theme set ../../etc", "omarchy theme set no-such-theme",
                        "omarchy-theme-set tokyo-night extra", "omarchy audio output volume 5; rm x",
                        "wpctl set-default 42", "brightnessctl -s set 40%", "playerctl open https://x",
                        "omarchy-launch-browser https://example.com",
                        "omarchy-launch-or-focus x 'rm -rf ~'", "omarchy-pkg-remove foo",
                        "timeout 5 rm x", "for i in 1 2; do rm $i; done"):
            self.assertIsNone(self.auto(command), command)

    def test_command_runs_as_checked(self):
        # The shell gets exactly the words that were checked, quoted anew, each
        # program by absolute path in a fixed environment.
        env = " ".join(voice.shlex.quote(w) for w in voice.safe_env_prefix())
        self.assertTrue(env.startswith("/usr/bin/env -i PATH=" + self.bin.name))
        b = self.bin.name + "/"
        self.assertEqual(self.auto("omarchy theme set \"Tokyo Night\"")["command"],
                         env + " " + b + "omarchy theme set 'Tokyo Night'")
        self.assertEqual(self.auto("ls ~/Work 2>/dev/null | head")["command"],
                         env + " " + b + "ls " + voice.HOME + "/Work 2>/dev/null | " + env + " " + b + "head")
        self.assertEqual(self.auto("echo a*b")["command"], env + " " + b + "echo 'a*b'")
        self.assertEqual(self.auto("timeout 9 omarchy-toggle-nightlight")["command"],
                         env + " " + b + "timeout 9 " + b + "omarchy-toggle-nightlight")

    def test_always_covers_this_command_only(self):
        rules = voice.describe_request("Bash", {"command": "ls && rm -r x"})[3]
        self.assertEqual(rules, ["cmd:ls && rm -r x"])
        self.assertIsNotNone(self.auto("ls  &&  rm -r 'x'", rules))
        self.assertIsNone(self.auto("ls && rm -r y", rules))
        self.assertIsNone(self.auto("rm -r x", rules))
        # Nothing to remember for a line that cannot be judged.
        self.assertIsNone(voice.describe_request("Bash", {"command": "echo $(rm x)"})[3])

    def test_announcement_explains_in_the_users_language(self):
        lang = voice.LANGUAGE_CODE
        voice.LANGUAGE_CODE = "de"
        try:
            def summary(description, command="hyprctl clients -j | jq ."):
                return voice.spoken_summary("Bash", {"command": command, "description": description})
            # A German voice would garble English.
            self.assertEqual(summary("Switch to workspace 2 and look up its keybinding"), "")
            self.assertEqual(summary("Zu Arbeitsfläche 2 wechseln"), "Zu Arbeitsfläche 2 wechseln.")
            # It explains the command, it does not read it out.
            for description in ("hyprctl Fenster abfragen", "Theme setzen mit --force", "Datei ~/.config lesen"):
                self.assertEqual(summary(description), "")
            self.assertEqual(summary("Bluetooth neu starten", "systemctl restart bluetooth"),
                             "Bluetooth neu starten.")
        finally:
            voice.LANGUAGE_CODE = lang

    def test_card_is_announced_in_a_few_words(self):
        summary = voice.spoken_summary
        self.assertEqual(summary("Bash", {"command": "systemctl restart bluetooth",
                                          "description": "Bluetooth neu starten"}), "Bluetooth neu starten.")
        self.assertEqual(summary("Bash", {"command": "rm -r tmp"}), "")
        self.assertLessEqual(len(summary("Bash", {"command": "x", "description": "word " * 100})),
                             voice.SPOKEN_SUMMARY_MAX + 2)
        self.assertEqual(summary("Write", {"file_path": "/home/u/notes.md"}),
                         voice.say("write", "notes.md"))
        self.assertEqual(summary("WebFetch", {"url": "https://example.org/a?b=1"}),
                         voice.say("fetch", "example.org"))
        self.assertEqual(summary("Unknown", {}), "")

    def test_auto_mode_shows_each_command(self):
        card = voice.command_card
        self.assertEqual(card("Bash", {"command": "systemctl restart\n bluetooth", "description": "Bluetooth neu starten"}),
                         {"keys": "Bluetooth neu starten", "text": "systemctl restart bluetooth"})
        self.assertEqual(card("Bash", {"command": "ls"})["keys"],
                         voice.CARD_HEADLINE.get(voice.LANGUAGE_CODE, voice.CARD_HEADLINE["en"]))
        self.assertEqual(card("Edit", {"file_path": "/tmp/a.lua"})["text"], "/tmp/a.lua")
        self.assertIsNone(card("Bash", {}))

    def test_card_shows_the_whole_change(self):
        change = voice.describe_request("Edit", {"file_path": "/tmp/a", "old_string": "x",
                                                 "new_string": "y", "replace_all": True})[2]
        self.assertIn("replace every occurrence", change)
        change = voice.describe_request("MultiEdit", {"file_path": "/tmp/a", "edits": [
            {"old_string": "a", "new_string": "b"}, {"old_string": "c", "new_string": "d", "replace_all": True}]})[2]
        self.assertIn("replace one occurrence", change)
        self.assertIn("replace every occurrence", change)
        change = voice.describe_request("NotebookEdit", {"notebook_path": "/tmp/n.ipynb", "cell_id": "c7",
                                                         "cell_type": "code", "edit_mode": "insert",
                                                         "new_source": "print(1)"})[2]
        self.assertIn("insert cell c7, type code", change)
        self.assertIn("print(1)", change)
        self.assertIn("delete cell c7", voice.describe_request(
            "NotebookEdit", {"notebook_path": "/tmp/n.ipynb", "cell_id": "c7", "edit_mode": "delete"})[2])
        # Fields the card does not know are shown raw rather than hidden.
        self.assertIn("future_option", voice.describe_request(
            "Write", {"file_path": "/tmp/a", "content": "x", "future_option": 1})[2])

    def test_old_program_rules_are_dropped(self):
        with tempfile.TemporaryDirectory() as state:
            saved = voice.PERMISSIONS_FILE
            voice.PERMISSIONS_FILE = os.path.join(state, "permissions.json")
            try:
                with open(voice.PERMISSIONS_FILE, "w") as f:
                    json.dump({"always": ["run:rm", "fetch:example.com"]}, f)
                self.assertEqual(voice.load_rules(), ["fetch:example.com"])
            finally:
                voice.PERMISSIONS_FILE = saved

    def test_files_and_hosts(self):
        with tempfile.TemporaryDirectory() as tmp:
            notes = os.path.join(tmp, "notes")
            os.mkdir(notes)
            rules = voice.describe_request("Write", {"file_path": notes + "/a.md"})[3]
            self.assertEqual(rules, ["files:" + os.path.realpath(notes)])
            self.assertTrue(voice.is_allowed("Edit", {"file_path": notes + "/sub/b.md"}, rules))
            self.assertFalse(voice.is_allowed("Edit", {"file_path": tmp + "/notes-old/b.md"}, rules))
            self.assertFalse(voice.is_allowed("Write", {"file_path": tmp + "/a.md"}, []))
        fetch = voice.describe_request("WebFetch", {"url": "https://example.com/a"})[3]
        self.assertTrue(voice.is_allowed("WebFetch", {"url": "https://example.com/b"}, fetch))
        self.assertFalse(voice.is_allowed("WebFetch", {"url": "https://example.org/"}, fetch))
        self.assertTrue(voice.is_allowed("Read", {"file_path": "/etc/hostname"}, []))

    def test_symlinks_cannot_leave_an_approved_folder(self):
        with tempfile.TemporaryDirectory() as tmp:
            notes, outside = os.path.join(tmp, "notes"), os.path.join(tmp, "outside")
            os.mkdir(notes)
            os.mkdir(outside)
            os.symlink(outside, os.path.join(notes, "link"))
            os.symlink(os.path.join(outside, "f"), os.path.join(notes, "file-link"))
            rules = ["files:" + os.path.realpath(notes)]
            self.assertFalse(voice.is_allowed("Write", {"file_path": notes + "/link/f"}, rules))
            self.assertFalse(voice.is_allowed("Write", {"file_path": notes + "/file-link"}, rules))
            # Inside, the write goes to the resolved path that was checked.
            updated = voice.auto_input("Write", {"file_path": notes + "/./a.md", "content": "x"}, rules)
            self.assertEqual(updated["file_path"], os.path.realpath(notes) + "/a.md")
            # The card shows where a link really leads.
            detail = voice.describe_request("Write", {"file_path": notes + "/link/f"})[1]
            self.assertTrue(detail.endswith("→ " + os.path.realpath(outside) + "/f"), detail)


class ConfirmTest(DaemonCase):
    def start(self, timeout="10"):
        self.env["OMARCHY_VOICE_CONFIRM_TIMEOUT"] = timeout
        programs = os.path.join(self.home, "programs")
        os.mkdir(programs)
        stub_programs(programs)
        self.env["OMARCHY_VOICE_SAFE_PATH"] = programs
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

    def test_fixed_operation_runs_without_asking(self):
        self.start()
        self.ask("DO:hyprctl clients -j")
        reply = self.reply()
        self.assertTrue(reply.startswith("allowed: /usr/bin/env -i PATH="), reply)
        self.assertTrue(reply.endswith("/programs/hyprctl clients -j"), reply)

    def test_leaving_the_sandbox_always_needs_a_fresh_answer(self):
        self.start()
        # A remembered rule for exactly this command.
        self.ask("DO:rm -r tmp")
        self.cli("allow", self.wait_confirm()["id"], "always")
        self.assertEqual(self.reply(), "allowed: rm -r tmp")
        # Neither that rule nor the fixed list counts outside the sandbox: the card
        # says so and offers no "always".
        for command in ("rm -r tmp", "hyprctl clients -j"):
            self.ask("OUT:" + command)
            confirm = self.wait_confirm()
            self.assertEqual((confirm["action"], confirm["detail"], confirm["always"]),
                             ("run-unsandboxed", command, ""))
            self.assertEqual(self.cli("allow", confirm["id"], "always").strip(), "allow")
            self.assertEqual(self.reply(), "allowed: " + command)
        with open(os.path.join(self.state, "permissions.json")) as f:
            self.assertEqual(json.load(f), {"always": ["cmd:rm -r tmp"]})

    def test_enter_allows(self):
        self.start()
        self.ask("DO:rm -r tmp")
        confirm = self.wait_confirm()
        self.assertEqual((confirm["action"], confirm["detail"], confirm["always"]),
                         ("run", "rm -r tmp", "rm -r tmp"))
        self.assertEqual(self.cli("allow", confirm["id"]).strip(), "allow")
        self.assertEqual(self.reply(), "allowed: rm -r tmp")
        self.assertIsNone(self.status()["confirm"])

    def test_answer_must_name_the_request(self):
        self.start()
        self.ask("DO:rm -r tmp")
        confirm = self.wait_confirm()
        self.assertTrue(self.cli("allow").startswith("usage"))
        self.assertEqual(self.cli("allow", "some-other-request").strip(), "stale")
        self.assertEqual(self.status()["state"], "confirm")
        self.assertEqual(self.cli("allow", confirm["id"]).strip(), "allow")
        # Single use: a second answer finds nothing to confirm.
        self.assertEqual(self.cli("allow", confirm["id"]).strip(), "nothing to confirm")
        self.assertEqual(self.reply(), "allowed: rm -r tmp")

    def test_card_shows_everything(self):
        self.start()
        long = "echo " + "x" * 2000 + " && rm y"
        self.ask("DO:" + long)
        confirm = self.wait_confirm()
        self.assertEqual(confirm["detail"], long)
        self.cli("deny", confirm["id"])
        self.reply()

    def test_write_goes_to_the_checked_path(self):
        self.start()
        outside = os.path.join(self.work, "outside")
        os.mkdir(outside)
        os.symlink(outside, os.path.join(self.work, "link"))
        self.ask("WRITE:" + self.work + "/link/f")
        confirm = self.wait_confirm()
        real = os.path.realpath(outside) + "/f"
        self.assertTrue(confirm["detail"].endswith("→ " + real), confirm["detail"])
        self.assertEqual(confirm["body"], "hello")
        self.cli("allow", confirm["id"])
        self.assertEqual(self.reply(), "allowed: " + real)

    def test_session_cannot_change_its_own_permissions(self):
        self.start()
        self.ask("WRITE:" + self.state + "/permissions.json")
        reply = self.reply()
        self.assertTrue(reply.startswith("denied: The voice session cannot change its own settings"), reply)
        # Not even through a link or a remembered folder rule.
        os.symlink(self.state, os.path.join(self.work, "state-link"))
        self.cli("permissions", "clear")
        self.ask("WRITE:" + self.work + "/state-link/auto")
        self.assertTrue(self.reply().startswith("denied: The voice session cannot change its own settings"))
        self.assertFalse(self.status()["auto"])

    def test_escape_declines(self):
        self.start()
        self.ask("DO:rm -r tmp")
        confirm = self.wait_confirm()
        self.cli("deny", confirm["id"])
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
        confirm = self.wait_confirm()
        self.cli("allow", confirm["id"], "always")
        self.assertEqual(self.reply(), "allowed: rm -r tmp")
        path = os.path.join(self.state, "permissions.json")
        self.assertEqual(mode(path), 0o600)
        with open(path) as f:
            self.assertEqual(json.load(f), {"always": ["cmd:rm -r tmp"]})
        self.ask("DO:rm -r tmp")
        self.wait(lambda: self.status().get("state") == "idle")
        self.assertEqual(self.reply(), "allowed: rm -r tmp")
        # A different command still asks.
        self.ask("DO:rm -r other")
        confirm = self.wait_confirm()
        self.cli("deny", confirm["id"])
        self.reply()
        self.assertEqual(self.cli("permissions").strip(), "cmd:rm -r tmp")
        self.cli("permissions", "clear")
        self.ask("DO:rm -r tmp")
        confirm = self.wait_confirm()
        self.cli("deny", confirm["id"])


class AutoModeTest(DaemonCase):
    def args(self):
        with open(os.path.join(self.work, "agent-args")) as f:
            args = json.load(f)
        return args[args.index("--permission-mode") + 1]

    def settings(self):
        with open(os.path.join(self.work, "agent-args")) as f:
            args = json.load(f)
        return json.loads(args[args.index("--settings") + 1])

    def agent_pid(self):
        with open(os.path.join(self.work, "agent-pid")) as f:
            return int(f.read())

    def ask_and_wait(self):
        """Asks a question and waits for the session that answers it."""
        os.remove(os.path.join(self.work, "agent-args"))
        self.cli("ask", "hello")
        self.wait(lambda: os.path.exists(os.path.join(self.work, "agent-args")))

    def test_off_by_default_and_resumed_in_the_new_mode(self):
        self.start()
        self.assertEqual(self.args(), "manual")
        self.assertFalse(self.status()["auto"])
        # Switching on always asks on the warning card, even from the command line,
        # so a confirmed command of the session cannot turn it on alone.
        self.assertEqual(self.cli("auto", "on").strip(), "asking")
        self.assertFalse(self.status()["auto"])
        self.cli("allow", self.status()["confirm"]["id"])
        self.wait(lambda: self.status()["auto"])
        self.assertTrue(os.path.exists(os.path.join(self.state, "auto")))
        # The next question resumes the same session with the auto settings.
        session = self.status()["session_id"]
        self.ask_and_wait()
        self.assertEqual(self.args(), "auto")
        with open(os.path.join(self.work, "agent-args")) as f:
            self.assertIn(session, json.load(f))
        self.assertEqual(self.cli("auto", "off").strip(), "auto off")
        self.assertFalse(self.status()["auto"])
        self.ask_and_wait()
        self.assertEqual(self.args(), "manual")
        self.assertNotIn("sandbox", self.settings())

    def test_tile_warns_before_switching_on(self):
        self.start()
        self.assertEqual(self.cli("auto").strip(), "asking")
        confirm = self.status()["confirm"]
        self.assertEqual(confirm["action"], "auto")
        self.assertFalse(self.status()["auto"])
        # Escape: stays off.
        self.cli("deny", confirm["id"])
        self.wait(lambda: self.status()["confirm"] is None)
        self.assertFalse(self.status()["auto"])
        # Enter: switches on; switching off never warns.
        self.cli("auto")
        self.cli("allow", self.status()["confirm"]["id"])
        self.wait(lambda: self.status()["auto"])
        self.assertEqual(self.cli("auto").strip(), "auto off")
        # "Don't show again": the next switch-on needs no card, until permissions clear.
        self.cli("auto")
        self.cli("allow", self.status()["confirm"]["id"], "always")
        self.wait(lambda: self.status()["auto"])
        self.cli("auto", "off")
        self.assertEqual(self.cli("auto").strip(), "auto on")
        self.cli("auto", "off")
        self.cli("permissions", "clear")
        self.assertEqual(self.cli("auto").strip(), "asking")

    def switch_on(self):
        self.cli("auto", "on")
        self.cli("allow", self.status()["confirm"]["id"])
        self.wait(lambda: self.status()["auto"])

    def test_session_settings_protect_the_controls(self):
        self.start()
        with open(os.path.join(self.work, "agent-args")) as f:
            args = json.load(f)
        settings = json.loads(args[args.index("--settings") + 1])
        deny = settings["permissions"]["deny"]
        # Claude Code enforces these in every mode, auto mode included.
        self.assertIn("Edit(/" + self.state + "/**)", deny)
        self.assertIn("Edit(/" + self.home + "/.config/omarchy/plugins/io.github.maxwelhoener.omarchy-voice/**)", deny)
        # Run from a checkout, its folder counts too; a copy in ~/.local/bin does
        # not take its parent folder along.
        self.assertIn("Edit(/" + os.path.realpath(os.path.join(os.path.dirname(DAEMON), "..")) + "/**)", deny)
        self.assertNotIn("Edit(/" + self.home + "/.local/**)", deny)
        self.assertIn("Edit(/" + self.home + "/.local/bin/omarchy-voice)", deny)
        self.assertIn("Edit(/" + self.home + "/.config/systemd/user/omarchy-voice.service)", deny)
        hard = settings["autoMode"]["hard_deny"]
        self.assertEqual(hard[0], "$defaults")
        self.assertIn(self.state, hard[1])

    def test_a_copied_daemon_protects_no_more_than_its_own_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            bin_dir = os.path.join(tmp, ".local", "bin")
            os.makedirs(bin_dir)
            copy = os.path.join(bin_dir, "omarchy-voice")
            shutil.copy(DAEMON, copy)
            copied = importlib.machinery.SourceFileLoader("omarchy_voice_copy", copy).load_module()
            self.assertNotIn(os.path.join(tmp, ".local"), copied.PROTECTED_PATHS)
            self.assertIn(copied.PLUGIN_DIR, copied.PROTECTED_PATHS)

    def test_auto_mode_runs_the_shell_in_the_sandbox(self):
        self.start()
        self.switch_on()
        self.ask_and_wait()
        settings = self.settings()
        sandbox = settings["sandbox"]
        # Shell commands run sandboxed, fail if the sandbox can't start, and the
        # daemon's own files are read-only in it, whatever the command.
        self.assertTrue(sandbox["enabled"])
        self.assertTrue(sandbox["failIfUnavailable"])
        self.assertIn(self.state, sandbox["filesystem"]["denyWrite"])
        self.assertIn(self.home + "/.local/bin/omarchy-voice", sandbox["filesystem"]["denyWrite"])
        # No sockets or network: Hyprland or D-Bus would lead around the sandbox.
        self.assertNotIn("network", sandbox)
        # Leaving the sandbox comes to the card instead of the classifier.
        self.assertEqual(settings["permissions"]["ask"], ["Bash"])

    def test_no_auto_mode_without_the_sandbox(self):
        os.remove(os.path.join(self.bin, "bwrap"))
        self.env["PATH"] = self.bin
        self.start()
        self.cli("auto", "on")
        self.cli("allow", self.status()["confirm"]["id"])
        self.wait(lambda: "bwrap" in self.status()["error"])
        self.assertFalse(self.status()["auto"])
        self.assertFalse(os.path.exists(os.path.join(self.state, "auto")))

    def test_switching_off_ends_the_auto_session_at_once(self):
        self.start()
        self.switch_on()
        self.ask_and_wait()
        agent = self.agent_pid()
        self.assertEqual(self.cli("auto", "off").strip(), "auto off")
        self.wait(lambda: not os.path.exists("/proc/%d" % agent) or open("/proc/%d/stat" % agent).read().split()[2] == "Z")

    def test_rules_changed_in_auto_mode_do_not_count(self):
        self.start()
        self.switch_on()
        # Something in the session rewrites the remembered rules behind the daemon's back.
        with open(os.path.join(self.state, "permissions.json"), "w") as f:
            json.dump({"always": ["cmd:rm -rf ~"]}, f)
        open(os.path.join(self.state, "auto-no-warning"), "w").close()
        self.cli("auto", "off")
        with open(os.path.join(self.state, "permissions.json")) as f:
            self.assertEqual(json.load(f), {"always": []})
        self.assertFalse(os.path.exists(os.path.join(self.state, "auto-no-warning")))
        self.assertEqual(self.cli("auto").strip(), "asking")

    def test_remembered_across_restarts(self):
        os.makedirs(self.state, mode=0o700)
        open(os.path.join(self.state, "auto"), "w").close()
        self.start()
        self.assertEqual(self.args(), "auto")
        self.assertTrue(self.status()["auto"])


if __name__ == "__main__":
    unittest.main()
