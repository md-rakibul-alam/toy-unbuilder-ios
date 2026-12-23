#!/bin/sh
# Takes pictures of the running game: sh tests/look.sh <folder> home play:1 win:3 ...   Size: SIZE=390x844
cd "$(dirname "$0")/.." || exit 1
: "${GODOT:=../tools/godot/Godot_v4.8-stable_win64_console.exe}"
out=$1; shift
timeout 70 "$GODOT" --path . --resolution "${SIZE:-390x844}" --audio-driver Dummy -s tests/look.gd -- "$out" "$@" < /dev/null 2>&1 | grep -vE "^$|^Godot|^Vulkan|^D3D12" | head -${LINES_MAX:-40}
