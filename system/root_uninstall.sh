#!/bin/zsh -f
# Runs as root after the administrator prompt (`kalm uninstall`).
# Args: user name.
set -uo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

user="$1"
dir=/Library/PrivilegedHelperTools/kalm
data="/Library/Application Support/Kalm"
sudoers=/etc/sudoers.d/kalm

others=$(awk -v u="$user" '$1 != u' "$sudoers" 2>/dev/null | grep NOPASSWD || true)
if [[ -n "$others" ]]; then
  # Another account on this Mac still uses Kalm: keep the shared network settings.
  tmp=$(mktemp)
  print -r -- "$others" > "$tmp"
  visudo -cf "$tmp" >/dev/null && install -o root -g wheel -m 440 "$tmp" "$sudoers"
  rm -f "$tmp"
else
  if [[ -x "$dir/pac-all" ]] && ! "$dir/pac-all" restore; then
    print -u2 "Could not restore the network settings"
    exit 1
  fi
  rm -f "$sudoers"
  rm -rf "$dir" "$data"
fi
