#!/usr/bin/env bash
# Stops the daemon and removes what install.sh put outside the plugin folder.
set -uo pipefail

systemctl --user disable --now omarchy-voice.service 2>/dev/null
rm -f "$HOME/.config/systemd/user/omarchy-voice.service"
# Only the setup's own defaults; your own drop-ins stay.
rm -f "$HOME/.config/systemd/user/omarchy-voice.service.d/00-setup.conf"
rmdir "$HOME/.config/systemd/user/omarchy-voice.service.d" 2>/dev/null || true
systemctl --user daemon-reload
rm -f "$HOME/.local/bin/omarchy-voice"
[[ -L $HOME/.local/bin/speak ]] && rm -f "$HOME/.local/bin/speak"
runtime="${XDG_RUNTIME_DIR:-/run/user/$UID}"
rm -f "$runtime/omarchy-voice.sock" "$runtime"/omarchy-voice/transcript.txt{,.done} "$runtime"/omarchy-voice-transcript.txt{,.done}
rmdir "$runtime/omarchy-voice" 2>/dev/null || true
echo "Removed daemon, service and helper. Session state is kept in ~/.local/state/omarchy-voice (delete it if you like)."
echo "Remove the F10 bindings from ~/.config/hypr/bindings.lua and run: omarchy plugin remove io.github.maxwelhoener.omarchy-voice"
