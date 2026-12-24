#!/bin/zsh
# Binary update entry point shared with pre-1.1 clients.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 077
cd "${0:A:h}"
apps="$HOME/Applications"
case "${1:-}" in
    --no-launch) ;;
    --system) apps=/Applications ;;
    *) exit 2 ;;
esac
mkdir -p "$apps"
dest="$apps/PaperDeck.app"
[[ ! -L "$dest" && ! -L PaperDeck.app ]]
codesign --verify --strict --deep PaperDeck.app
info=PaperDeck.app/Contents/Info.plist
[[ $(plutil -extract CFBundleIdentifier raw "$info") == app.paperdeck.mac ]]
build=$(plutil -extract CFBundleVersion raw "$info")
if [[ -e "$dest" ]]; then
    [[ $(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist") == app.paperdeck.mac ]]
    old=$(plutil -extract CFBundleVersion raw "$dest/Contents/Info.plist")
    [[ $old == <-> && $build == <-> ]] && (( build >= old )) || exit 1
fi
tmp=$(mktemp -d "$apps/.paperdeck-update.XXXXXX")
trap 'if [[ -d "$tmp/previous.app" && ! -e "$dest" ]]; then mv "$tmp/previous.app" "$dest" || exit 1; fi; rm -rf "$tmp"' EXIT
ditto PaperDeck.app "$tmp/PaperDeck.app"
codesign --verify --strict --deep "$tmp/PaperDeck.app"
if [[ -d "$dest" ]]; then mv "$dest" "$tmp/previous.app"; fi
mv "$tmp/PaperDeck.app" "$dest"
