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
- **Hands-free dialog mode** (`Super + Shift + F10`): the daemon keeps listening,
  detects speech by level, sends when you pause and listens again after the answer.
  No key held, no wake word needed.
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
  answer with buttons for Speak, Dialog, Mute, Terminal and New session.
- **Mute**: answers appear in the popup only, nothing is spoken. For meetings and late
  nights.
- **Localized**: widget in English, German, French, Spanish, Portuguese and Chinese,
  following Omarchy's language setting; the agent answers in the language you choose.
- **Local by default**: audio never leaves the machine. Transcription (Parakeet via
  Voxtype) and voice (Piper) run on the CPU of a 2018 ThinkPad in about a second.
- **Scriptable**: `omarchy-voice ask "…"`, `status` (JSON), `hush`, `mute`, `dialog`,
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
- The agent runs with **all permissions** (`bypassPermissions`), because a headless
  session cannot answer prompts. It can run anything your user can; sudo still needs
  a terminal. Read the system prompt in `bin/omarchy-voice` before trusting it.
- The system prompt is English; the agent answers in the language set by
  `OMARCHY_VOICE_LANGUAGE` (default `en`; `de`, `fr`, `es`, `pt`, `zh` have localized
  daemon messages, any other code is passed to the model by name). Speech recognition
  follows Voxtype's model (Parakeet understands 25 European languages).
- Dialog mode uses a simple **level-based** voice detector, no neural VAD. Works in
  a quiet room; background talk can delay the end of an utterance. Tune the
  `OMARCHY_VOICE_VAD_*` variables if needed.
- The shortcut overlay depends on the agent appending `[shortcut: … | …]` lines;
  it looks bindings up with `hyprctl binds -j`, so it is only as right as the model.
- No tests, no packaging yet. Issues and pull requests welcome.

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
~/.config/omarchy/plugins/io.github.maxwelhoener.omarchy-voice/install.sh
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
| `OMARCHY_VOICE_SILENCE_MS` | `900` | dialog mode: pause length that ends an utterance |
| `OMARCHY_VOICE_VAD_MARGIN_DB` | `12` | dialog mode: how far above the noise floor counts as speech |
| `OMARCHY_VOICE_VAD_MIN_DB` | `-48` | dialog mode: absolute minimum level for speech |
| `OMARCHY_VOICE_SOUND_LISTEN` / `_REPLY` / `_FAIL` | freedesktop sounds | chimes |
| `SPEAK_VOICE`, `SPEAK_SPEED` | `de_DE-thorsten-medium`, `1.0` | Piper voice and tempo |

The widget's language follows Omarchy (Setup › Language); add a catalog in `i18n/`
for a new one, English is the fallback.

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
