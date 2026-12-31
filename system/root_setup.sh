#!/bin/zsh -f
# Runs once as root after the administrator prompt (`kalm setup`).
# Args: bundled kalm-net, user state folder, user name.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 022

net="$1" state="$2" user="$3"
dir=/Library/PrivilegedHelperTools/kalm
data="/Library/Application Support/Kalm"
sudoers=/etc/sudoers.d/kalm

[[ "$user" =~ '^[A-Za-z0-9._-]+$' ]] || { print -u2 "Unsupported user name"; exit 1 }

tmp=$(mktemp -d /private/tmp/kalm.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

mkdir -p /Library/PrivilegedHelperTools "$dir" "$data/proxy-baselines"
chown root:wheel "$dir"
chmod 755 "$dir"
chown -R root:wheel "$data"
chmod 700 "$data" "$data/proxy-baselines"
install -o root -g wheel -m 755 "$net" "$dir/pac-all.new"
mv -f "$dir/pac-all.new" "$dir/pac-all"
rm -f "$dir/sc_proxy" "$data/primary-service-id"

# Kalm 0.x kept the first service's previous settings in the user folder.
if [[ -s "$state/proxy-service-id" && -f "$state/proxy-baseline.plist" && ! -L "$state/proxy-baseline.plist" ]]; then
  id=$(<"$state/proxy-service-id")
  if [[ "$id" =~ '^[A-Fa-f0-9-]+$' && ! -e "$data/proxy-baselines/$id.plist" ]]; then
    install -o root -g wheel -m 600 "$state/proxy-baseline.plist" "$data/proxy-baselines/$id.plist"
  fi
fi

# This user may run the helper without a password, but only without arguments.
{ [[ -f "$sudoers" ]] && awk -v u="$user" '$1 != u' "$sudoers" | grep ' NOPASSWD: /Library/PrivilegedHelperTools/kalm/pac-all ""$' || true
  print -r -- "$user ALL=(root) NOPASSWD: $dir/pac-all \"\"" } > "$tmp/sudoers"
visudo -cf "$tmp/sudoers" >/dev/null
install -o root -g wheel -m 440 "$tmp/sudoers" "$sudoers"

rm -rf "$state/proxy-baselines"
rm -f "$state/proxy-baseline.plist" "$state/proxy-service-id" "$state/proxy-installed" "$state/counters.json"

"$dir/pac-all" || true
