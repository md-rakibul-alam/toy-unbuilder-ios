#!/bin/sh
# Runs all checks side by side. Usage: GODOT=/path/to/godot sh tests/run.sh
cd "$(dirname "$0")/.." || exit 1
: "${GODOT:=../tools/godot/Godot_v4.8-stable_win64_console.exe}"
command -v timeout > /dev/null || timeout() { shift; "$@"; } # not present on a Mac
L=$(mktemp -d); pids=""
run() { n=$1; shift; timeout "${LIMIT:-100}" "$GODOT" --headless --path . -s tests/run_tests.gd -- "$@" > "$L/$n" 2>&1 < /dev/null & pids="$pids $!"; }
run s shapes
for k in 0 1 2 3 4 5; do run "$k" rules "$k" 6; done
bad=0; for p in $pids; do wait "$p" || bad=1; done
grep -hvE "^(Godot Engine|)$|^Godot" "$L"/* | head -60
[ $bad = 0 ] && echo "EVERYTHING PASSES" || { echo "SOMETHING FAILED"; exit 1; }
