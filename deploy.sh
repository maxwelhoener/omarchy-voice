#!/usr/bin/env bash
# Developer helper: push the working copy live onto this machine.
# Copies the plugin, the daemon, the helper and the user service into place,
# restarts the daemon and the shell. Local settings (model, workdir, language) live in
# ~/.config/systemd/user/omarchy-voice.service.d/*.conf and are left alone.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
id=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["id"])' "$here/manifest.json")
plugin_dir="$HOME/.config/omarchy/plugins/$id"
bin_dir="$HOME/.local/bin"
unit_dir="$HOME/.config/systemd/user"

omarchy plugin validate "$here" >/dev/null

mkdir -p "$plugin_dir" "$bin_dir" "$unit_dir"
install -m 644 "$here/manifest.json" "$here/Panel.qml" "$here/ShortcutOverlay.qml" "$plugin_dir/"
mkdir -p "$plugin_dir/i18n" && install -m 644 "$here"/i18n/*.json "$plugin_dir/i18n/"
# The rest of the repository too, as `omarchy plugin add` would bring it: the
# popup's "Set up" button runs install.sh from the plugin folder.
install -m 755 "$here/install.sh" "$here/uninstall.sh" "$plugin_dir/"
mkdir -p "$plugin_dir/bin" "$plugin_dir/hypr" "$plugin_dir/systemd"
install -m 755 "$here/bin/omarchy-voice" "$here/bin/speak" "$plugin_dir/bin/"
install -m 644 "$here/hypr/omarchy-voice.lua" "$plugin_dir/hypr/"
install -m 644 "$here/systemd/omarchy-voice.service" "$plugin_dir/systemd/"
install -m 755 "$here/bin/omarchy-voice" "$bin_dir/omarchy-voice"
install -m 755 "$here/bin/speak" "$bin_dir/speak"
install -m 644 "$here/systemd/omarchy-voice.service" "$unit_dir/omarchy-voice.service"

systemctl --user daemon-reload
systemctl --user restart omarchy-voice.service
omarchy restart shell >/dev/null 2>&1 || true

echo "Deployed $id: plugin, daemon, service. Session resumes; shell restarted."
