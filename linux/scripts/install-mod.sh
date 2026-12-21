#!/usr/bin/env bash
set -euo pipefail
if (( $# != 2 )); then
    echo "Usage: $0 <TwiceBakedSteam-Companion.zip> <existing workshop/content/1942280/3369699033 directory>" >&2; exit 2
fi
zip="$1"; target="${2%/}"
[[ -f "$zip" && -d "$target" && "$target" == */workshop/content/1942280/3369699033 ]] || { echo "Invalid archive or placeholder Workshop folder" >&2; exit 2; }
# Never delete or overwrite a different mod. Only replace our own named ZIP.
install -m 644 "$zip" "$target/TwiceBakedSteam-Companion.zip"
# The subscribed Modders Mode placeholder ships EMPTY.zip, which can trigger
# Godot ModLoader's fatal invalid-archive recovery. Keep a reversible backup
# outside the scanned Workshop directory. Never move a valid mod archive.
placeholder="$target/EMPTY.zip"
if [[ -f "$placeholder" && ! -L "$placeholder" ]]; then
    if ! unzip -Z1 "$placeholder" 2>/dev/null | grep -Ex 'mods-unpacked/[^/]+/manifest[.]json' >/dev/null; then
        backup_base="${XDG_STATE_HOME:-$HOME/.local/state}/twicebaked-steam/placeholder-backups"
        mkdir -p "$backup_base"
        backup="$(mktemp -d "$backup_base/empty.XXXXXXXX")"
        mv -- "$placeholder" "$backup/EMPTY.zip"
        echo "Moved invalid Workshop placeholder EMPTY.zip to $backup/EMPTY.zip"
    else
        echo "EMPTY.zip contains a mod manifest; left untouched."
    fi
fi
echo "Installed TwiceBaked Steam mod to $target"
