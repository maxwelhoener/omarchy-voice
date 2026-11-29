#!/usr/bin/env bash
# Stops the daemon and removes what install.sh put outside the plugin folder.
set -uo pipefail

systemctl --user disable --now omarchy-voice.service 2>/dev/null
rm -f "$HOME/.config/systemd/user/omarchy-voice.service"
systemctl --user daemon-reload
rm -f "$HOME/.local/bin/omarchy-voice"
[[ -L $HOME/.local/bin/speak ]] && rm -f "$HOME/.local/bin/speak"
rm -f "${XDG_RUNTIME_DIR:-/tmp}/omarchy-voice.sock"
echo "Removed daemon, service and helper. Session state is kept in ~/.local/state/omarchy-voice (delete it if you like)."
echo "Remove the F10 bindings from ~/.config/hypr/bindings.lua and run: omarchy plugin remove io.github.maxwelhoener.omarchy-voice"
