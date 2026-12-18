#!/bin/sh
set -eu

portfolio="${1:-$HOME/Desktop/repos/new-portfolio}"
root="$(cd "$(dirname "$0")/.." && pwd)"
resources="$root/LyricProjector/Resources"

bun "$root/scripts/export-songs.ts" "$portfolio" "$resources/songs.json"

python3 -I - "$portfolio" "$resources" <<'PY'
import json, shutil, sys
portfolio, resources = sys.argv[1], sys.argv[2]
library = json.load(open(f"{resources}/songs.json"))
for song in library:
    shutil.copyfile(f"{portfolio}/public/thoughts/beauty-of-ttml/{song['audio']}", f"{resources}/Audio/{song['id']}.mp3")
    song["audio"] = f"{song['id']}.mp3"
    song["artwork"] = f"{song['id']}.jpg"
json.dump(library, open(f"{resources}/songs.json", "w"), ensure_ascii=False, indent=1)
PY
