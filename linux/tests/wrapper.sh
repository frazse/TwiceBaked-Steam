#!/usr/bin/env bash
set -euo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin"
cp "$root/scripts/launch.sh" "$tmp/launch.sh"
cat > "$tmp/bin/twicebaked-panel" <<'PANEL'
#!/usr/bin/env bash
set -eu
echo "$TWICEBAKED_PORT" > "$TESTDIR/port"
echo "$TWICEBAKED_TOKEN" > "$TESTDIR/token"
trap 'exit 0' TERM
while :; do sleep .1; done
PANEL
chmod +x "$tmp/bin/twicebaked-panel"
export TESTDIR="$tmp"
export TWICEBAKED_DESKTOP=1
export XDG_RUNTIME_DIR="$tmp"
export XDG_STATE_HOME="$tmp/state"
bash "$tmp/launch.sh" bash -c '
    for i in {1..50}; do [[ -s "$TESTDIR/token" ]] && break; sleep .1; done
    [[ "$TWICEBAKED_PORT" == "$(cat "$TESTDIR/port")" ]]
    [[ "$TWICEBAKED_TOKEN" == "$(cat "$TESTDIR/token")" ]]
'
set +e
bash "$tmp/launch.sh" bash -c 'exit 23'
code=$?
set -e
[[ "$code" == 23 ]]
unset TWICEBAKED_DESKTOP
bash "$tmp/launch.sh" bash -c '[[ -z "${TWICEBAKED_PORT:-}" ]]'
echo "wrapper smoke tests passed"
