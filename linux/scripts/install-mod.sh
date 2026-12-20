#!/usr/bin/env bash
set -euo pipefail
if (( $# != 2 )); then
    echo "Usage: $0 <TwiceBakedSteam-Companion.zip> <existing workshop/content/1942280/3369699033 directory>" >&2; exit 2
fi
zip="$1"; target="${2%/}"
[[ -f "$zip" && -d "$target" && "$target" == */workshop/content/1942280/3369699033 ]] || { echo "Invalid archive or placeholder Workshop folder" >&2; exit 2; }
# Never delete or overwrite a different mod. Only replace our own named ZIP.
install -m 644 "$zip" "$target/TwiceBakedSteam-Companion.zip"
echo "Installed TwiceBaked Steam mod to $target"
