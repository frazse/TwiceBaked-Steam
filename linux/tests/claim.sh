#!/usr/bin/env bash
set -euo pipefail
export QT_QPA_PLATFORM=xcb TWICEBAKED_TOKEN=claim-test
"$1" --port 19428 --fullscreen --claim-bottom &
pid=$!
trap 'kill "$pid" 2>/dev/null || :; wait "$pid" 2>/dev/null || :' EXIT
for i in {1..50}; do
    xid="$(xwininfo -root -tree | awk '/"TwiceBaked Steam"/ {print $1; exit}')"
    if [[ -n "$xid" ]]; then
        props="$(xprop -id "$xid" STEAM_GAME GAMESCOPECTRL_BASELAYER_APPID)"
        if grep -q 'STEAM_GAME(CARDINAL) = 852199' <<<"$props" &&
           grep -q 'GAMESCOPECTRL_BASELAYER_APPID(CARDINAL) = 852199' <<<"$props"; then
            echo "Both bottom layer properties verified"; exit 0
        fi
    fi
    sleep .2
done
echo "Bottom layer claim not observed" >&2
exit 1
