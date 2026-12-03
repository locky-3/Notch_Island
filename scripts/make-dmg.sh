#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ $# != 2 || "${1##*/}" != NotchIsland.app || ! -d "$1" || "$2" != *.dmg ]]; then
    echo "Usage: $0 PATH/NotchIsland.app OUTPUT.dmg" >&2
    exit 2
fi

app="$1"
output="$2"
if [[ -e "$output" ]]; then
    echo "Disk image already exists: $output" >&2
    exit 1
fi

command -v create-dmg >/dev/null
codesign --verify --deep --strict "$app"
mkdir -p "$(dirname "$output")"
output="$(cd "$(dirname "$output")" && pwd)/$(basename "$output")"
staging="$(mktemp -d "$(dirname "$output")/.dmg.XXXXXX")"
trap 'rm -rf -- "$staging"' EXIT

mkdir "$staging/source"
ditto "$app" "$staging/source/NotchIsland.app"
create-dmg \
    --volname NotchIsland \
    --background "$root/docs/dmg-background.png" \
    --window-size 560 310 \
    --icon-size 90 \
    --icon NotchIsland.app 145 160 \
    --hide-extension NotchIsland.app \
    --app-drop-link 415 160 \
    "$staging/NotchIsland.dmg" "$staging/source"

hdiutil verify "$staging/NotchIsland.dmg"
mv "$staging/NotchIsland.dmg" "$output"
printf 'Created %s\n' "$output"
