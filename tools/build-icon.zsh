#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/PaperDeckIcons.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
icons="$tmp/PaperDeck.iconset"
mkdir "$icons"
sips -s format png -z 2048 2048 brand/PaperDeck.svg --out "$tmp/source.png" >/dev/null
swift -module-cache-path "$tmp/modules" tools/icon-canvas.swift "$tmp/source.png" "$tmp/tile.png"
for n in 16 32 128 256 512; do
    for scale in 1 2; do
        suffix=''
        if [[ $scale == 2 ]]; then suffix='@2x'; fi
        sips -s format png -z $((n*scale)) $((n*scale)) "$tmp/tile.png" --out "$icons/icon_${n}x${n}${suffix}.png" >/dev/null
    done
done
iconutil -c icns "$icons" -o "$tmp/PaperDeck.icns"
cp "$tmp/PaperDeck.icns" brand/PaperDeck.icns
cp brand/PaperDeck.svg site/mark.svg
