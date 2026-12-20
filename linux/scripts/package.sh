#!/usr/bin/env bash
set -euo pipefail
here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
build="${1:-$here/build}"
out="${2:-$here/dist}"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/bin"
install -m 755 "$build/twicebaked-panel" "$stage/bin/"
install -m 755 "$here/scripts/launch.sh" "$stage/launch.sh"
install -m 755 "$here/scripts/install-mod.sh" "$stage/install-mod.sh"
install -m 644 "$here/README.md" "$stage/README.md"
install -m 644 "$here/../LICENSE" "$stage/LICENSE"
(cd "$here/mod" && zip -q -r "$stage/TwiceBakedSteam-Companion.zip" mods-unpacked)
cp "$stage/TwiceBakedSteam-Companion.zip" "$out/"
tar -C "$stage" -czf "$out/TwiceBaked-Steam-linux-$(uname -m).tar.gz" .
