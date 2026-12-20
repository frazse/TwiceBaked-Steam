#!/usr/bin/env bash
set -u
if (( $# == 0 )); then echo "Usage: $0 <Steam command> [args...]" >&2; exit 2; fi
here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
panel="$here/bin/twicebaked-panel"
if [[ ! -x "$panel" ]]; then echo "TwiceBaked panel missing; starting game normally." >&2; exec "$@"; fi
if ! command -v armada-run-bottom >/dev/null || [[ ! -r "${XDG_RUNTIME_DIR:-/run/user/$UID}/armada-bottom-env" ]]; then
    if [[ "${TWICEBAKED_DESKTOP:-0}" != 1 ]]; then
        echo "Armada bottom screen inactive; starting game normally." >&2; exec "$@"
    fi
    bottom=()
else
    bottom=(armada-run-bottom --defaults --)
fi
export TWICEBAKED_PORT="$(( 20000 + RANDOM % 35000 ))"
if ! read -r TWICEBAKED_TOKEN </proc/sys/kernel/random/uuid; then exec "$@"; fi
export TWICEBAKED_TOKEN
flags=()
if (( ${#bottom[@]} )); then flags=(--fullscreen); fi
# Use host Qt and avoid inherited Steam/Proton library injection for the native panel.
"${bottom[@]}" env -u LD_PRELOAD -u LD_LIBRARY_PATH -u QT_QPA_PLATFORM "$panel" --port "$TWICEBAKED_PORT" "${flags[@]}" &
panel_pid=$!
game_pid=
cleanup() { kill "$panel_pid" 2>/dev/null || :; wait "$panel_pid" 2>/dev/null || :; }
stop() { if [[ -n "$game_pid" ]]; then kill -TERM "$game_pid" 2>/dev/null || :; fi; }
trap cleanup EXIT
trap stop TERM INT
"$@" &
game_pid=$!
wait "$game_pid"; result=$?
# A trapped signal can interrupt wait before the child has exited.
if kill -0 "$game_pid" 2>/dev/null; then wait "$game_pid"; result=$?; fi
exit "$result"
