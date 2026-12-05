# Omarchy Voice

**Talk to your Omarchy desktop, and learn it while you do.** Hold a key, say
"split the windows vertically", "switch to the Catppuccin theme" or "how much battery
is left", and a persistent agent session does it, answers in one spoken sentence, and
shows you the keyboard shortcut that would have done the same thing. After a few days
you don't need the voice any more, because the shortcuts have stuck.

Built for [Omarchy](https://omarchy.org) 4.5+ (Hyprland, omarchy-shell). Speech
recognition and speech synthesis run on your machine: [Voxtype](https://voxtype.io)
with Parakeet for listening, [Piper](https://github.com/OHF-Voice/piper1-gpl) for
talking. Only the agent (Claude Code today) talks to the cloud.

![bar icon, popup, shortcut overlay](docs/screenshot.png)

**Demo video** (110 s, with sound): [docs/demo.mp4](docs/demo.mp4). System info, closing a
window, opening a terminal, splitting, swapping, switching the theme and starting the
screensaver, all by voice, each with its shortcut card.

## Why

Omarchy is keyboard-driven, and the keybindings are the whole point. But nobody learns
eighty shortcuts from a cheat sheet. Omarchy Voice turns every spoken request into a
small lesson: the agent performs the action, and a large card at the bottom of the
screen shows the binding, for example **Super + J · Toggle window split**. Ask for
three things in a row and the cards stack up and fade one by one. You see the effect
on screen, you hear a short confirmation, you read the shortcut. Next time you press
the key.

## Features

- **Push-to-talk**: hold `F10`, speak, release. A chime, then the answer is read aloud.
- **You confirm what matters**: a fixed set of everyday actions (windows, workspaces,
  themes, volume, brightness, reading files) runs at once. Anything else that changes
  files, runs a command or reaches the web waits on a card that shows the complete
  command or file change and says in a few words what it does ("Restart Bluetooth.
  Please confirm."): `Enter` allows, `Esc` declines, no answer declines after 30 s.
  For shell commands that sentence is Claude's own description; the card shows what
  actually runs. Tick **Always** (`Space`) to stop being asked for exactly that command, that
  folder or that site.
- **Auto, if you like it riskier**: the **Auto** tile in the popup (or
  `omarchy-voice auto on`) switches the session to Claude Code's
  [auto mode](https://code.claude.com/docs/en/permission-modes). The session
  resumes in it on your next question, with the conversation kept. Claude Code's
  classifier then decides what runs without asking, and shell commands run in
  Claude Code's [sandbox](https://code.claude.com/docs/en/sandboxing) (needs
  `bubblewrap` and `socat`): they can change files in your home folder, but cannot
  reach the desktop, the network or services. A command that needs to leave the
  sandbox comes to the card. Every command, file change and web
  request still shows up for a few seconds as a small card, like the shortcuts. Switching it on from the tile first
  shows a warning card of what that allows (`Enter` switches on, `Esc` cancels,
  `Space` ticks "Don't show this again"; `omarchy-voice permissions clear` brings it
  back). Off by default, remembered across restarts. Keep in mind that the classifier trusts what you asked for, and speech
  recognition can mishear.
- **Shortcut overlay**: every action comes with its keybinding on a big card. Several
  cards stack upwards, each fades on its own timer. Bindings are looked up live with
  `hyprctl binds -j`, so your own rebinds show up, not a stale list.
- **One persistent, invisible session**: the agent process stays open, a turn costs
  only the model latency (about 1 s with Sonnet 5.5, 2–4 s with Opus 5.5). The session
  has a fixed id, survives restarts and reboots, and can be handed to a terminal any
  time (`claude --resume`) to read back or type, then returns to voice.
- **Short, honest answers**: the agent is told to act first and confirm in one
  sentence, no markdown, no lectures. "Window split toggled." Explanations only when
  you ask for them.
- **Bar widget with popup**: a speech-bubble icon that changes with the state
  (listening, understanding, thinking, speaking); the popup shows the last question and
  answer with buttons for Speak, Mute, Terminal and New session.
- **Mute**: answers appear in the popup only, nothing is spoken. For meetings and late
  nights.
- **Localized**: widget in English, German, French, Spanish, Portuguese and Chinese,
  following Omarchy's language setting; the agent answers in the language you choose.
- **Local by default**: audio never leaves the machine. Transcription (Parakeet via
  Voxtype) and voice (Piper) run on the CPU of a 2018 ThinkPad in about a second.
- **Scriptable**: `omarchy-voice ask "…"`, `status` (JSON), `hush`, `mute`,
  `open`, `new`. The daemon writes its state to a JSON file, so any other UI can hook in.
- **Swappable backend**: Claude Code today, in stream-JSON mode. The session class is
  small on purpose; Pi, Codex or a local model are a pull request away.

## Status

Early, but in daily use on one machine. What is true today:

- Tested only on a ThinkPad T480 with Omarchy 4.5.0, Voxtype 1.3.2 (Parakeet Ultra,
  GGUF on CPU), Piper 1.8 and Claude Code 2.1.332.
- **Backend: Claude Code only.** The daemon talks to `claude -p` over stream-JSON and
  resumes one session id. Other agents (Pi, Codex, local models) are meant to plug in
  via `OMARCHY_VOICE_BACKEND`, but none exist yet.
- **Speech is not trusted.** The recognizer can mishear, so what you said only decides
  what the agent *asks* to do. The session loads no user or project settings
  (`--setting-sources ""`, hooks disabled), so no allow rule or hook elsewhere can
  approve anything, and it asks the daemon before every action
  (`--permission-mode manual --permission-prompt-tool stdio`).
  - Without a card run only reads and a fixed list of operations with checked
    arguments: Omarchy's theme (an installed theme), font, volume, brightness and toggle
    commands, `hyprctl` queries and window dispatchers with literal arguments,
    `wpctl`, `brightnessctl`, `playerctl`, and print-only tools like `jq`, `grep`, `ls`.
    Every option is checked against an allowlist per program (full long names only,
    so no abbreviations such as `sort --ou=file`); shell builtins never qualify.
    Lines with variables, `$(...)`, loops or file redirects always ask.
  - The daemon hands such a command back rebuilt from the words it checked: each
    program by absolute path, in a fixed environment (`env -i` with a fixed `PATH` and
    only the session variables a desktop command needs), so aliases, functions,
    builtins or variables cannot change what runs.
  - Everything else needs `Enter` on the card or a click. The card shows the whole
    change, including whether an edit replaces every occurrence and which notebook
    cell it touches. The answer carries the request's id, counts once, only before the
    card expires, only after the card has been visible for 0.6 s, and only from a
    fresh key press (a held key's auto-repeat is ignored). Voice can never confirm.
  - File changes are checked and run on the resolved path, so a symlink cannot lead a
    remembered folder rule outside that folder; the card shows where a link leads.
  - With **Auto** switched on (opt-in, off by default), Claude Code's auto mode
    classifier decides first instead of this list; the card stays for what it does
    not approve on its own. Switching it on always goes through its warning card
    and a fresh key press (unless you ticked "Don't show this again"), so a command
    the session runs cannot turn it on by itself.
  - The session cannot change its own controls, in any mode: the remembered rules
    and the auto switch (`~/.local/state/omarchy-voice`), the plugin's own code,
    `~/.local/bin/omarchy-voice` and its systemd unit. These paths are deny rules in
    the session's settings, which Claude Code enforces itself for its file tools and
    the shell writes it recognises, in auto mode before its classifier; the
    classifier gets the same as a hard rule. In auto mode they are also read-only
    inside the sandbox, so no shell command can write them, however it is written.
    The sandbox has no sockets or network, so nothing leads around it through
    Hyprland or D-Bus either; leaving it is an `ask` rule and comes to the card,
    never to the classifier. Such a card says "outside the sandbox", needs a fresh
    answer every time and offers no "Always": neither remembered rules nor the
    fixed list of operations apply to it. The daemon also refuses such changes without a card,
    through links and remembered folders too.
  - Switching auto mode on is saved first and takes effect when the session
    resumes for the next question; it never changes a session halfway. Without
    `bubblewrap` and `socat` it stays off and says so. Switching it off ends an
    auto session at once (it resumes in manual mode on the next question), and the
    daemon rewrites the remembered rules and the warning choice from its own
    memory, so whatever changed there in auto mode does not count. The sandbox is
    only used in auto mode: in manual mode every command comes to the card anyway.
  - Remembered "Always" rules (one exact command, one folder, one host) live in
    `permissions.json`; list them with `omarchy-voice permissions`, drop them with
    `omarchy-voice permissions clear`.
- It only hears you while you **hold F10**, so speech from the room, a video or a call
  never reaches the agent. There is no hands-free mode. The session gets only the tools
  a voice request needs (shell, file read/edit, web search), no skills, no sub-agents and
  no MCP servers. sudo still needs a terminal.
- The system prompt is English; the agent answers in the language set by
  `OMARCHY_VOICE_LANGUAGE` (default `en`; `de`, `fr`, `es`, `pt`, `zh` have localized
  daemon messages, any other code is passed to the model by name). Speech recognition
  follows Voxtype's model (Parakeet understands 25 European languages).
- The shortcut overlay depends on the agent appending `[shortcut: … | …]` lines;
  it looks bindings up with `hyprctl binds -j`, so it is only as right as the model.
- Tests cover file privacy and the confirmation rules (`cd tests && python3 -m unittest`), no packaging yet. Issues and pull requests welcome.

## Requirements

- Omarchy 4.5 or newer (Hyprland 0.56+, omarchy-shell, PipeWire)
- [Voxtype](https://voxtype.io) with a Parakeet model (Parakeet Ultra GGUF on CPU
  takes ~1 s per sentence on an 8th-gen i5)
- `piper-tts` (AUR) and a Piper voice
- `claude` (Claude Code) logged in, Python 3
- For auto mode only: `bubblewrap` and `socat`

The setup below offers to install all of these.

## Install

```bash
omarchy plugin add https://github.com/maxwelhoener/omarchy-voice.git --enable
```

Open the Omarchy Voice popup in the bar and press **Set up**. The setup opens in a
terminal and asks before every step, installing only what is missing:

- Voxtype through `omarchy install dictation voxtype`, then optionally its model
  picker (choose Parakeet)
- `piper-tts` from the AUR, Claude Code through `omarchy install ai cli claude`,
  and optionally `bubblewrap` and `socat` for auto mode (these steps need your sudo
  password)
- a Piper voice for the Omarchy language (English, German, French, Spanish,
  Portuguese or Chinese; English otherwise), written with the language to
  `~/.config/systemd/user/omarchy-voice.service.d/00-setup.conf`
- the daemon and the `speak` helper in `~/.local/bin` and the user service
- the F10 bindings in `~/.config/hypr/bindings.lua`:

```lua
o.bind_hold("F10", "Omarchy Voice (push-to-talk)", "omarchy-voice talk-start", "Omarchy Voice stop", "omarchy-voice talk-stop")
o.bind("SUPER + F10", "Omarchy Voice: stop speaking", "omarchy-voice hush")
```

The same setup runs from a terminal with
`~/.config/omarchy/plugins/io.github.maxwelhoener.omarchy-voice/install.sh`; run
it again after an update. Without a terminal it installs nothing and lists what is
missing. Log in to Claude Code once by running `claude`.

To pick another voice yourself, download it and set `SPEAK_VOICE` (see Configure).

Piper voices for the supported languages:

```bash
# English, German, French, Spanish, Portuguese, Chinese
python -m piper.download_voices --download-dir ~/.local/share/piper/voices en_US-lessac-medium
python -m piper.download_voices --download-dir ~/.local/share/piper/voices de_DE-thorsten-medium
python -m piper.download_voices --download-dir ~/.local/share/piper/voices fr_FR-siwis-medium
python -m piper.download_voices --download-dir ~/.local/share/piper/voices es_ES-davefx-medium
python -m piper.download_voices --download-dir ~/.local/share/piper/voices pt_BR-faber-medium
python -m piper.download_voices --download-dir ~/.local/share/piper/voices zh_CN-huayan-medium
```

Try a voice with `SPEAK_VOICE=en_US-lessac-medium speak "Hello from Omarchy"`. The full
list is in the [Piper voice catalog](https://github.com/OHF-Voice/piper1-gpl/blob/main/docs/VOICES.md).

## Configure

All knobs are environment variables of the user service. Put your own values in a
drop-in so updates of the unit don't touch them:

```ini
# ~/.config/systemd/user/omarchy-voice.service.d/local.conf
[Service]
Environment=OMARCHY_VOICE_MODEL=claude-opus-5-5
Environment=OMARCHY_VOICE_LANGUAGE=de
Environment=OMARCHY_VOICE_WORKDIR=%h/Work
```

then `systemctl --user daemon-reload && systemctl --user restart omarchy-voice`.

| Variable | Default | Meaning |
|---|---|---|
| `OMARCHY_VOICE_MODEL` | `claude-sonnet-5-5` | model for the session (Opus 5.5 answers better, 2–4 s instead of ~1 s) |
| `OMARCHY_VOICE_WORKDIR` | `~` | working directory of the session (its memory and skills) |
| `OMARCHY_VOICE_LANGUAGE` | `en` | language of the spoken answers (`de`, `fr`, `es`, `pt`, `zh`, …) |
| `OMARCHY_VOICE_BACKEND` | `claude` | agent backend (only `claude` so far) |
| `OMARCHY_VOICE_CONFIRM_TIMEOUT` | `30` | seconds a confirmation card waits before it declines |
| `OMARCHY_VOICE_SOUND_LISTEN` / `_REPLY` / `_FAIL` | freedesktop sounds | chimes |
| `SPEAK_VOICE`, `SPEAK_SPEED` | `de_DE-thorsten-medium`, `1.0` | Piper voice and tempo |

The widget's language follows Omarchy (Setup › Language); add a catalog in `i18n/`
for a new one, English is the fallback.

## Use

| Action | How |
|---|---|
| Ask something | hold `F10`, speak, release |
| Stop the voice | `Super + F10` |
| Mute (answers only in the popup) | Mute button, or `omarchy-voice mute` |
| Open the session in a terminal | Terminal button, or `omarchy-voice open` |
| Fresh session | New button, or `omarchy-voice new` |
| From scripts | `omarchy-voice ask "text"`, `omarchy-voice status` (JSON) |

The daemon writes its state to `~/.local/state/omarchy-voice/state.json`; the widget
only reads it, so any other UI can hook in the same way.

## How it works

```
F10 (held) ────────► voxtype record start --file ──► transcript
                                                       │
                     ┌──────────── one long-lived ──────▼──────────┐
                     │  claude -p --input-format stream-json       │
                     │           --output-format stream-json       │
                     │           --resume <session-id>             │
                     └──────────────────────────────┬──────────────┘
                                                    │ reply + [shortcut: … | …] lines
                     chime ──► piper ──► pw-play ◄──┘        └──► ShortcutOverlay.qml
```

- `bin/omarchy-voice` is the daemon and the CLI (Unix socket in `$XDG_RUNTIME_DIR`).
- `Panel.qml` is the bar widget and popup, `ShortcutOverlay.qml` the overlay
  (IPC target `omarchy-voice-shortcut`, payload `{"keys","text","duration"}`).

## Privacy

Audio never leaves the machine: Voxtype transcribes locally, Piper speaks locally. What
does leave is the transcript of what you said and whatever the agent reads while
acting on it, sent to the agent's provider (Anthropic for Claude Code) under your own
account and its terms. This plugin itself keeps
the last request and reply (`state.json`), the session id, the agent's error output
(`claude.log`) and your "Always" rules (`permissions.json`) in `~/.local/state/omarchy-voice`. That directory is `0700` and its files
are `0600`. The daemon corrects the modes of an older install when it starts, so run
`systemctl --user restart omarchy-voice` after updating the plugin. The transcript of a
recording lives in a `0700` directory under `$XDG_RUNTIME_DIR` and is deleted once it
has been read. The agent keeps its own session history separately.

## Troubleshooting

| Symptom | Check |
|---|---|
| `omarchy-voice: daemon not running` | `systemctl --user status omarchy-voice`, then `journalctl --user -u omarchy-voice -b` |
| Nothing happens after releasing F10 | `voxtype status` must be `idle`; `journalctl --user -u voxtype -b` shows whether a model is loaded |
| Transcription takes several seconds | with a GGUF Parakeet model, set `gguf_backend = "cpu"` under `[parakeet]` in `~/.config/voxtype/config.toml`; Vulkan on an Intel iGPU is slower than the CPU |
| No voice, only chimes | `speak "test"` on the command line; missing voice file → download one (see Install) |
| Answers in the wrong language | `OMARCHY_VOICE_LANGUAGE` in the service drop-in; a session that already ran in another language may keep it, use `omarchy-voice new` |
| Widget missing from the bar | `omarchy plugin list`, then `omarchy plugin enable io.github.maxwelhoener.omarchy-voice --section right` |
| Confirmation card does not appear, the agent waits | `omarchy restart shell`; the card is part of the plugin's overlay. `omarchy-voice deny` declines from a terminal |
| Agent did something unexpected | open the session with the Terminal button and read the transcript; `omarchy-voice new` starts fresh |

## Contributing

Backends are the most useful contribution: implement a class with `start`, `ensure`,
`ask`, `interrupt`, `stop` next to `ClaudeSession` in `bin/omarchy-voice` and hook it
up to `OMARCHY_VOICE_BACKEND`. Translations go into `i18n/<code>.json`. Please keep
pull requests small and describe the hardware you tested on.

## Credits

[Omarchy](https://omarchy.org) by DHH and contributors; [Voxtype](https://voxtype.io)
and NVIDIA's Parakeet models for speech recognition; [Piper](https://github.com/OHF-Voice/piper1-gpl)
and its voice authors for speech synthesis; [Claude Code](https://claude.com/claude-code)
as the first backend. Built on a ThinkPad T480 in one long Sunday, with a lot of help
from the agent it now gives a voice to.

## Developing

`./deploy.sh` copies the working copy into place on this machine (plugin, daemon,
helper, unit), restarts the daemon (the session resumes) and the shell. Local
settings in the service drop-in are left alone.

## Uninstall

```bash
~/.config/omarchy/plugins/io.github.maxwelhoener.omarchy-voice/uninstall.sh
omarchy plugin remove io.github.maxwelhoener.omarchy-voice
```

## License

MIT
