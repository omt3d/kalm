#!/bin/zsh
# Usage: make_dmg.sh <Kalm.app> <out.dmg>   Drag-to-Applications disk image.
set -euo pipefail
here=${0:A:h}
app=${1:A}
dmg=${2:A}

work=$(mktemp -d /tmp/kalm-dmg.XXXXXX) # Finder writes this path into .DS_Store: not the per-user $TMPDIR
mnt="/Volumes/Kalm"
[[ ! -e "$mnt" ]] || { echo "Eject $mnt first."; exit 1 }
trap 'hdiutil detach -quiet "$mnt" 2>/dev/null; rm -rf "$work"' EXIT
mkdir -p "${dmg:h}" "$work/stage/.background"
ditto "$app" "$work/stage/Kalm.app"
swiftc "$here/make_applications_alias.swift" -o "$work/alias"
"$work/alias" "$work/stage/Applications"
swiftc "$here/make_dmg_background.swift" -o "$work/background"
"$work/background" "$work/stage/.background/background.tiff"

# Finder stores the window layout (size, background, icon positions) in the image.
hdiutil create -quiet -volname Kalm -srcfolder "$work/stage" -fs HFS+ -format UDRW "$work/rw.dmg"
hdiutil attach -quiet -noautoopen -mountpoint "$mnt" "$work/rw.dmg"
osascript <<'END'
with timeout of 60 seconds
  tell application "Finder"
    tell disk "Kalm"
      open
      set w to container window
      set current view of w to icon view
      set toolbar visible of w to false
      set statusbar visible of w to false
      set bounds of w to {300, 200, 860, 580}
      set o to icon view options of w
      set arrangement of o to not arranged
      set icon size of o to 112
      set text size of o to 13
      set background picture of o to file ".background:background.tiff"
      set position of item "Kalm.app" to {150, 155}
      set position of item "Applications" to {410, 155}
      update without registering applications
      -- Finder keeps the window size only when it is set on a reopened window.
      close
      open
      delay 1
      set w to container window
      set toolbar visible of w to false
      set statusbar visible of w to false
      set bounds of w to {300, 200, 850, 570}
      delay 1
      set bounds of w to {300, 200, 860, 580}
      delay 2
      close
    end tell
  end tell
end timeout
END
for _ in {1..20}; do [[ -s "$mnt/.DS_Store" ]] && break; sleep 0.5; done
[[ -s "$mnt/.DS_Store" ]] || { echo "Finder did not save the window layout."; exit 1 }
hdiutil detach -quiet "$mnt"

# Always open in icon view, also inside a Finder window that is showing a list.
# Finder has no script command for this, so swap its vSrn record (same size) for
# vstl=icnv while Finder is not looking at the volume.
hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$work/mnt" "$work/rw.dmg"
trap 'hdiutil detach -quiet "$work/mnt" 2>/dev/null; rm -rf "$work"' EXIT
perl -0777 -pi -e 's/vSrnlong\x00\x00\x00\x01/vstltypeicnv/g' "$work/mnt/.DS_Store"
grep -qa vstltypeicnv "$work/mnt/.DS_Store" || { echo "Could not fix the icon view."; exit 1 }
# Both files also name this Mac's disk by its UUID. Other Macs never match it (they go by path),
# so blank it. Written in place: the alias keeps its icon in extended attributes.
uuid=$(diskutil info -plist /System/Volumes/Data | plutil -extract VolumeUUID raw -)
for f in "$work/mnt/Applications" "$work/mnt/.DS_Store"; do
  perl -e 'my ($f, $id) = @ARGV; open(my $h, "+<:raw", $f) or die; local $/; my $d = <$h>;
    (my $z = $id) =~ s/[^-]/0/g; $d =~ s/$id/$z/g; seek($h, 0, 0); print $h $d; close $h' "$f" "$uuid"
  ! grep -qa "$uuid" "$f" || { echo "This Mac's disk UUID is still in ${f:t}."; exit 1 }
done
rm -rf "$work/mnt/.fseventsd"
sync
hdiutil detach -quiet "$work/mnt"
rm -f "$dmg"
hdiutil convert -quiet "$work/rw.dmg" -format ULFO -o "$dmg"
