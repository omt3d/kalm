#!/bin/zsh
# Rebuilds docs/fonts/wanted-sans.woff2 with only the characters used in docs/index.html.
# Run after changing the page text. Needs uv (https://docs.astral.sh/uv/).
set -euo pipefail

root=${0:A:h:h}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

curl -fsSL -o "$tmp/font.ttf" \
  https://cdn.jsdelivr.net/gh/wanteddev/wanted-sans@v1.0.3/packages/wanted-sans/fonts/variable/WantedSansVariable.ttf
uvx -q --from 'fonttools[woff]' pyftsubset "$tmp/font.ttf" --text-file="$root/docs/index.html" \
  --unicodes=U+20-7E --layout-features='*' --flavor=woff2 --output-file="$root/docs/fonts/wanted-sans.woff2"
ls -l "$root/docs/fonts/wanted-sans.woff2"
