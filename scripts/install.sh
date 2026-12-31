#!/bin/zsh
# Developer install: build, copy to ~/Applications, set up. End users just open Kalm.app.
set -euo pipefail
root=${0:A:h:h}
app="$HOME/Applications/Kalm.app"
uid=$(id -u)

"$root/scripts/build.sh"
mkdir -p "$HOME/Applications"
launchctl bootout "gui/$uid/dev.omt3d.Kalm" 2>/dev/null || true
pkill -x Kalm 2>/dev/null || true
rm -rf "$app.new"
ditto "$root/Kalm.app" "$app.new"
rm -rf "$app"
mv "$app.new" "$app"
"$app/Contents/Helpers/kalm" setup
open -g "$app" --args --background
"$app/Contents/Helpers/kalm" status
