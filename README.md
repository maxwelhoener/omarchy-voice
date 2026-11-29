# Omarchy Voice

Talk to a coding agent instead of typing: a persistent, invisible agent session
driven by voice, with spoken answers, a hands-free dialog mode and a big on-screen
card that teaches you the keyboard shortcut for whatever the agent just did.

Built for [Omarchy](https://omarchy.org) 4.5+ (Hyprland, omarchy-shell). Everything
except the agent itself runs locally: speech-to-text via [Voxtype](https://voxtype.io)
(Parakeet), text-to-speech via [Piper](https://github.com/OHF-Voice/piper1-gpl).

![bar icon, popup, shortcut overlay](docs/screenshot.png)

## Status

Early, but in daily use on one machine. What is true today:

- Tested only on a ThinkPad T480 with Omarchy 4.5.0, Voxtype 1.3.2 (Parakeet Ultra,
  GGUF on CPU), Piper 1.8 and Claude Code 2.1.332.
- **Backend: Claude Code only.** The daemon talks to `claude -p` over stream-JSON and
  resumes one session id. The session class is deliberately small, other agents
  (Pi, Codex, local models) are meant to plug in via `OMARCHY_VOICE_BACKEND`, but none
  exist yet.
- The agent runs with **all permissions** (`bypassPermissions`), because a headless
  session cannot answer prompts. It can run anything your user can; sudo still needs
  a terminal. Read the system prompt in `bin/omarchy-voice` before trusting it.
- The system prompt and the spoken answers are **German**; change the prompt text
  for another language. Speech recognition follows Voxtype's model (Parakeet
  understands 25 European languages).
- Dialog mode uses a simple **level-based** voice detector, no neural VAD. Works in
  a quiet room; background talk can delay the end of an utterance. Tune the
  `OMARCHY_VOICE_VAD_*` variables if needed.
- The shortcut overlay depends on the agent appending `[shortcut: … | …]` lines;
  it looks bindings up with `hyprctl binds -j`, so it is only as right as the model.
- No tests, no packaging, no i18n in the widget. Issues and pull requests welcome.

## What you get

- **Push-to-talk**: hold `F10`, speak, release. A chime, then the answer is read aloud.
- **Dialog mode** (`Super + Shift + F10`): the daemon listens continuously, detects
  speech by level, sends on a pause and listens again after the answer. No key held.
- **One persistent session**: the agent process stays open, so a turn costs only the
  model latency (about 1 s with Sonnet 5.5, 2–4 s with Opus 5.5). The session has a
  fixed id and is resumed after every restart; open it in a terminal any time.
- **Shortcut overlay**: after each action the agent reports the matching keybinding,
  the daemon shows it as a large card at the bottom of the screen. Learn Omarchy while
  you use it.
- **Bar widget with popup**: state icon in the bar; popup with the last question and
  answer, buttons for Speak, Dialog, Mute, Terminal (hand the session to a visible
  `claude --resume`) and New (fresh session).
- **Short answers**: the agent is told to answer in one sentence, no markdown, and to
  just do things. You see the effect on screen, the voice only confirms.

Backend today: [Claude Code](https://claude.com/claude-code) in stream-JSON mode with
`--permission-mode bypassPermissions`. The session class is small and meant to be
swapped (`OMARCHY_VOICE_BACKEND`), other agents are welcome as pull requests.

## Requirements

- Omarchy 4.5 or newer (Hyprland 0.56+, omarchy-shell, PipeWire)
- [Voxtype](https://voxtype.io) with a Parakeet model (`omarchy install dictation`
  or the Voxtype installer; Parakeet Ultra GGUF on CPU takes ~1 s per sentence on an
  8th-gen i5)
- `piper-tts` (AUR) and a Piper voice, e.g. `de_DE-thorsten-medium` or `en_US-lessac-medium`
- `claude` (Claude Code) logged in, Python 3

## Install

```bash
omarchy plugin add https://github.com/maxwelhoener/omarchy-voice.git --enable
~/.config/omarchy/plugins/maxwel.omarchy-voice/install.sh
```

`install.sh` links the daemon and the `speak` helper into `~/.local/bin`, installs
and starts the user service, and prints the Hyprland bindings to add to
`~/.config/hypr/bindings.lua`:

```lua
o.bind_hold("F10", "Omarchy Voice (push-to-talk)", "omarchy-voice talk-start", "Omarchy Voice stop", "omarchy-voice talk-stop")
o.bind("SUPER + F10", "Omarchy Voice: stop speaking", "omarchy-voice hush")
o.bind("SUPER + SHIFT + F10", "Omarchy Voice: dialog mode", "omarchy-voice dialog")
```

Download a voice once:

```bash
python -m piper.download_voices --download-dir ~/.local/share/piper/voices de_DE-thorsten-medium
```

## Configure

All knobs are environment variables in `~/.config/systemd/user/omarchy-voice.service`
(`systemctl --user edit omarchy-voice` or edit the file, then
`systemctl --user restart omarchy-voice`):

| Variable | Default | Meaning |
|---|---|---|
| `OMARCHY_VOICE_MODEL` | `claude-opus-5-5` | model for the session |
| `OMARCHY_VOICE_WORKDIR` | `~/Work` | working directory of the session (its memory and skills) |
| `OMARCHY_VOICE_BACKEND` | `claude` | agent backend (only `claude` so far) |
| `OMARCHY_VOICE_SILENCE_MS` | `900` | dialog mode: pause length that ends an utterance |
| `OMARCHY_VOICE_VAD_MARGIN_DB` | `12` | dialog mode: how far above the noise floor counts as speech |
| `OMARCHY_VOICE_VAD_MIN_DB` | `-48` | dialog mode: absolute minimum level for speech |
| `OMARCHY_VOICE_SOUND_LISTEN` / `_REPLY` / `_FAIL` | freedesktop sounds | chimes |
| `SPEAK_VOICE`, `SPEAK_SPEED` | `de_DE-thorsten-medium`, `1.0` | Piper voice and tempo |

The spoken language follows the system prompt in `bin/omarchy-voice` (German by
default); change the prompt text to switch.

## Use

| Action | How |
|---|---|
| Ask something | hold `F10`, speak, release |
| Hands-free | `Super + Shift + F10` (or the Dialog button), speak whenever you like |
| Stop the voice | `Super + F10` |
| Mute (answers only in the popup) | Mute button, or `omarchy-voice mute` |
| Open the session in a terminal | Terminal button, or `omarchy-voice open` |
| Fresh session | New button, or `omarchy-voice new` |
| From scripts | `omarchy-voice ask "text"`, `omarchy-voice status` (JSON) |

The daemon writes its state to `~/.local/state/omarchy-voice/state.json`; the widget
only reads it, so any other UI can hook in the same way.

## How it works

```
F10 / dialog VAD ──► voxtype record start --file ──► transcript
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
- Dialog mode uses a plain level-based voice activity detector over `pw-record`
  (noise floor tracked while silent); it pauses while the agent thinks or speaks so
  the answer is never recorded.

## Uninstall

```bash
~/.config/omarchy/plugins/maxwel.omarchy-voice/uninstall.sh
omarchy plugin remove maxwel.omarchy-voice
```

## License

MIT
