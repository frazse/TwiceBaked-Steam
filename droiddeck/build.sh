#!/usr/bin/env bash
# Builds dist/twicebaked-steam.ddcompanion for DroidDeck. The game readers are shared with the Linux panel.
set -euo pipefail
here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
mod="$here/../linux/mod/mods-unpacked/TwiceBakedSteam-Companion"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
cp -r "$here/companion.json" "$here/page" "$here/game" "$stage/"
cp "$mod/companion.gd" "$mod/inventory.gd" "$stage/game/twicebaked/"
cp "$here/../LICENSE" "$stage/"
mkdir -p "$here/dist"
out="$here/dist/twicebaked-steam.ddcompanion"
rm -f "$out"
python3 - "$stage" "$out" <<'PY'
import sys, zipfile
from pathlib import Path
root = Path(sys.argv[1])
with zipfile.ZipFile(sys.argv[2], "w", zipfile.ZIP_DEFLATED) as z:
    for f in sorted(p for p in root.rglob("*") if p.is_file()):
        info = zipfile.ZipInfo(f.relative_to(root).as_posix(), (2026, 1, 1, 0, 0, 0))
        info.external_attr, info.compress_type = 0o644 << 16, zipfile.ZIP_DEFLATED
        z.writestr(info, f.read_bytes())
PY
echo "$out"
