#!/usr/bin/env bash
# Installs the Omarchy Voice daemon, the speak helper and the user service.
# Run from the plugin folder (after `omarchy plugin add … --enable`).
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
bin_dir="$HOME/.local/bin"
unit_dir="$HOME/.config/systemd/user"

missing=()
for tool in voxtype piper-tts pw-record pw-play python3 claude; do
  command -v "$tool" >/dev/null 2>&1 || missing+=("$tool")
done
if ((${#missing[@]})); then
  echo "Missing: ${missing[*]}" >&2
  echo "  voxtype:   omarchy install dictation  (or https://voxtype.io)" >&2
  echo "  piper-tts: yay -S piper-tts" >&2
  echo "  claude:    https://claude.com/claude-code" >&2
  exit 1
fi

mkdir -p "$bin_dir" "$unit_dir"
ln -sfn "$here/bin/omarchy-voice" "$bin_dir/omarchy-voice"
[[ -e $bin_dir/speak ]] || ln -sfn "$here/bin/speak" "$bin_dir/speak"
cp "$here/systemd/omarchy-voice.service" "$unit_dir/omarchy-voice.service"
systemctl --user daemon-reload
systemctl --user enable omarchy-voice.service
# restart, not start: an upgrade must replace a daemon that is already running.
systemctl --user restart omarchy-voice.service

voice="${SPEAK_VOICE:-de_DE-thorsten-medium}"
if [[ ! -f $HOME/.local/share/piper/voices/$voice.onnx ]]; then
  echo "No Piper voice yet. Download one with:"
  echo "  python -m piper.download_voices --download-dir ~/.local/share/piper/voices $voice"
fi

cat <<EOF

Omarchy Voice is running. Add these bindings to ~/.config/hypr/bindings.lua:

$(cat "$here/hypr/omarchy-voice.lua")

Then: hold F10, speak, release.
EOF
