#!/bin/zsh
# Makes dist/Kalm.dmg and dist/SHA256SUMS. The name has no version so that
# …/releases/latest/download/Kalm.dmg always works.
# For other people's Macs, set both:
#   KALM_SIGN_ID="Developer ID Application: Name (TEAMID)"
#   KALM_NOTARY_PROFILE=<profile saved with `xcrun notarytool store-credentials`>
set -euo pipefail
root=${0:A:h:h}
dmg="$root/dist/Kalm.dmg"

(cd "$root/engine" && go vet . && go test ./...)
"$root/scripts/build.sh"
"$root/scripts/make_dmg.sh" "$root/Kalm.app" "$dmg"

if [[ -n "${KALM_SIGN_ID:-}" ]]; then
  codesign --force --timestamp --sign "$KALM_SIGN_ID" "$dmg"
fi
if [[ -n "${KALM_SIGN_ID:-}" && -n "${KALM_NOTARY_PROFILE:-}" ]]; then
  xcrun notarytool submit "$dmg" --keychain-profile "$KALM_NOTARY_PROFILE" --wait
  xcrun stapler staple "$dmg"
else
  echo "Not notarized."
fi
(cd "$root/dist" && shasum -a 256 Kalm.dmg | tee SHA256SUMS)
