#!/usr/bin/env bash
# Sets up Omarchy Voice: offers to install what is missing (Voxtype, Piper, a
# Piper voice, Claude Code, the sandbox tools for auto mode), one confirmed step
# at a time, then installs the daemon, the speak helper, the user service and the
# F10 bindings. Run from the plugin folder; the popup's "Set up" button runs it in
# a terminal. Without a terminal it installs nothing and lists what is missing.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
bin_dir="$HOME/.local/bin"
unit_dir="$HOME/.config/systemd/user"
dropin_dir="$unit_dir/omarchy-voice.service.d"
voices_dir="$HOME/.local/share/piper/voices"
bindings="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/bindings.lua"
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy-voice"
# Checksum of the drop-in this setup wrote. uninstall.sh removes the drop-in only
# while it still matches, so a file Voice did not write (or one you edited) stays.
dropin_mark="$state_dir/setup-dropin.sha256"

interactive=0
[[ -t 0 && -t 1 ]] && interactive=1

have() { command -v "$1" >/dev/null 2>&1; }

# Yes/no question; without a terminal always no, so nothing is installed unasked.
ask() {
  ((interactive)) || return 1
  if have gum; then
    gum confirm "$1"
  else
    local answer
    read -r -p "$1 [y/N] " answer
    [[ $answer == [yYjJ]* ]]
  fi
}

step() { printf '\n\033[1m%s\033[0m\n' "$*"; }

# ---------- Dependencies ----------
if ! have voxtype; then
  step "Voxtype turns your speech into text (it listens while you hold F10)."
  if have omarchy && ask "Install Voxtype dictation now (omarchy install dictation voxtype, needs sudo)?"; then
    omarchy install dictation voxtype || true
    if have voxtype && ask "Choose the speech model now? Parakeet is fast and understands 25 European languages."; then
      voxtype setup model || true
    fi
  fi
fi

if ! have piper-tts && ! have piper; then
  step "Piper reads the answers aloud."
  if ask "Install piper-tts from the AUR now (needs sudo)?"; then
    if have omarchy-pkg-aur-add; then
      omarchy-pkg-aur-add piper-tts || true
    elif have yay; then
      yay -S --needed piper-tts || true
    fi
  fi
fi

if ! have claude; then
  step "Claude Code is the agent behind the voice."
  if have omarchy && ask "Install Claude Code now (omarchy install ai cli claude)?"; then
    omarchy install ai cli claude || true
  fi
fi

if ! have bwrap || ! have socat; then
  step "Optional: auto mode runs shell commands in a sandbox, which needs bubblewrap and socat."
  if ask "Install bubblewrap and socat now (needs sudo)?"; then
    if have omarchy-pkg-add; then
      omarchy-pkg-add bubblewrap socat || true
    else
      sudo pacman -S --needed bubblewrap socat || true
    fi
  fi
fi

missing=()
for tool in voxtype pw-record pw-play python3 claude; do
  have "$tool" || missing+=("$tool")
done
have piper-tts || have piper || missing+=(piper-tts)
if ((${#missing[@]})); then
  echo >&2
  echo "Still missing: ${missing[*]}" >&2
  echo "  voxtype:   omarchy install dictation voxtype  (or https://voxtype.io)" >&2
  echo "  piper-tts: yay -S piper-tts" >&2
  echo "  claude:    omarchy install ai cli claude  (or https://claude.com/claude-code)" >&2
  echo "Run this setup again once they are installed." >&2
  exit 1
fi

# ---------- Language and voice ----------
# The answers follow the Omarchy language when Voice has a voice for it.
language=en
if have omarchy-language; then
  language=$(omarchy-language 2>/dev/null || echo en)
fi
case "$language" in
  de) voice=de_DE-thorsten-medium ;;
  fr) voice=fr_FR-siwis-medium ;;
  es) voice=es_ES-davefx-medium ;;
  pt) voice=pt_BR-faber-medium ;;
  zh) voice=zh_CN-huayan-medium ;;
  *) language=en voice=en_US-lessac-medium ;;
esac

# Own settings (local.conf and the like) come later and win; this file only
# provides the defaults chosen here.
mkdir -p "$dropin_dir"
if [[ ! -e $dropin_dir/00-setup.conf && ! -L $dropin_dir/00-setup.conf ]]; then
  cat >"$dropin_dir/00-setup.conf" <<EOF
# Written by Omarchy Voice's setup. Put your own settings in another file here,
# for example local.conf, which is read after this one.
[Service]
Environment=OMARCHY_VOICE_LANGUAGE=$language
Environment=SPEAK_VOICE=$voice
EOF
  (umask 077 && mkdir -p "$state_dir" && sha256sum <"$dropin_dir/00-setup.conf" | cut -d' ' -f1 >"$dropin_mark")
fi

if [[ ! -f $voices_dir/$voice.onnx ]]; then
  step "Voice for the answers: $voice (about 60 MB)."
  if ask "Download it now?"; then
    mkdir -p "$voices_dir"
    python3 -m piper.download_voices --download-dir "$voices_dir" "$voice" ||
      echo "Download failed. Later: python -m piper.download_voices --download-dir $voices_dir $voice" >&2
  else
    echo "Later: python -m piper.download_voices --download-dir $voices_dir $voice"
  fi
fi

# ---------- Daemon and service ----------
mkdir -p "$bin_dir" "$unit_dir"
ln -sfn "$here/bin/omarchy-voice" "$bin_dir/omarchy-voice"
[[ -e $bin_dir/speak ]] || ln -sfn "$here/bin/speak" "$bin_dir/speak"
cp "$here/systemd/omarchy-voice.service" "$unit_dir/omarchy-voice.service"
systemctl --user daemon-reload
systemctl --user enable omarchy-voice.service
# restart, not start: an upgrade must replace a daemon that is already running.
systemctl --user restart omarchy-voice.service

# ---------- F10 bindings ----------
if [[ -f $bindings ]] && grep -q "omarchy-voice talk-start" "$bindings"; then
  :
elif [[ -f $bindings ]] && ask "Add the F10 bindings to $bindings?"; then
  printf '\n' >>"$bindings"
  cat "$here/hypr/omarchy-voice.lua" >>"$bindings"
  echo "Added."
else
  echo
  echo "Add these bindings to $bindings:"
  echo
  cat "$here/hypr/omarchy-voice.lua"
fi

if [[ ! -d $HOME/.claude ]]; then
  echo
  echo "Log in to Claude Code once: run claude in a terminal and follow the steps."
fi

echo
echo "Omarchy Voice is running. Hold F10, speak, release."
