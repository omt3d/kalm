#!/bin/zsh
# Builds a universal Kalm.app. KALM_SIGN_ID="Developer ID Application: …" signs for distribution.
set -euo pipefail

root=${0:A:h:h}
out="$root/build"
app="$root/Kalm.app"
sign="${KALM_SIGN_ID:--}"
version=$(plutil -extract CFBundleShortVersionString raw "$root/app/Info.plist")
macos=$(plutil -extract LSMinimumSystemVersion raw "$root/app/Info.plist")
export MACOSX_DEPLOYMENT_TARGET=$macos

rm -rf "$app" "$out/bin"
mkdir -p "$out/bin" "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"

pids=()
for arch in arm64 x86_64; do
  goarch=${arch/x86_64/amd64}
  swiftc -swift-version 5 -O -target $arch-apple-macos$macos "$root"/app/*.swift -o "$out/bin/gui-$arch" & pids+=($!)
  (cd "$root/engine" && CGO_ENABLED=1 GOARCH=$goarch CC="clang -arch $arch" \
    CGO_CFLAGS="-O2 -mmacosx-version-min=$macos" CGO_LDFLAGS="-mmacosx-version-min=$macos" \
    go build -trimpath -ldflags "-s -w -X main.version=$version" -o "$out/bin/kalm-$arch" .) & pids+=($!)
done
clang -Wall -Wextra -Werror -O2 -arch arm64 -arch x86_64 -framework CoreFoundation -framework SystemConfiguration \
  "$root/system/kalm_net.c" -o "$app/Contents/Helpers/kalm-net" & pids+=($!)
(swiftc -parse-as-library "$root/scripts/make_icon.swift" "$root/app/Glyph.swift" -o "$out/make_icon"
  rm -rf "$out/AppIcon.iconset"
  "$out/make_icon" "$out/AppIcon.iconset"
  iconutil -c icns "$out/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns") & pids+=($!)
for pid in $pids; do wait $pid; done

lipo -create "$out"/bin/gui-* -output "$app/Contents/MacOS/Kalm"
lipo -create "$out"/bin/kalm-* -output "$app/Contents/Helpers/kalm"
cp "$root/app/Info.plist" "$app/Contents/Info.plist"
cp "$root/system/root_setup.sh" "$root/system/root_uninstall.sh" \
  "$root/LICENSE" "$root/NOTICE" "$app/Contents/Resources/"

flags=(--force --options runtime --sign "$sign")
[[ "$sign" != - ]] && flags+=(--timestamp)
for part in Helpers/kalm-net Helpers/kalm; do
  codesign $flags --identifier "dev.omt3d.Kalm.${part:t}" "$app/Contents/$part"
done
codesign $flags "$app"
codesign --verify --deep --strict "$app"
echo "Built $app ($version, $(lipo -archs "$app/Contents/MacOS/Kalm"))"
