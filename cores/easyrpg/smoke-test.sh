#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only

# Plays the EasyRPG test games with the engine and easyrpg_session, on a
# Mac. Run "build-core.sh mac" first.
#
# The pictures go to build/easyrpg/pictures.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="$(cd "$HERE/../.." && pwd)/build/easyrpg"
# shellcheck source=cores/easyrpg/.sources
. "$HERE/.sources"

GAMES="$WORK/testgame"
if [ ! -d "$GAMES/.git" ]; then
    git init -q "$GAMES"
    git -C "$GAMES" fetch -q --depth 1 https://github.com/EasyRPG/TestGame.git "$TESTGAME_COMMIT"
    git -C "$GAMES" checkout -q FETCH_HEAD
fi

xcrun clang++ -std=c++17 -O2 -g -arch arm64 -mmacosx-version-min=14.0 \
    -I"$WORK/src/player/builds/libretro/libretro-common/include" \
    "$HERE/smoke_test.cpp" "$HERE/easyrpg_session.cpp" "$WORK/out/macosx/libeasyrpg.a" \
    -framework Foundation -framework CoreFoundation -framework CoreServices \
    -framework CoreAudio -framework CoreMIDI -framework AudioToolbox -framework AudioUnit \
    -framework AppKit -liconv -o "$WORK/smoke_test"

TEMP="$(mktemp -d)"
trap 'rm -rf "$TEMP"' EXIT
mkdir -p "$TEMP/config" "$WORK/pictures"
cp -R "$GAMES/TestGame-2000" "$TEMP/broken"
head -c 200 /dev/urandom >"$TEMP/broken/RPG_RT.ldb"

RPG_RTP_PATH="$WORK/src/rtp" "$WORK/smoke_test" "$TEMP/config" "$WORK/pictures" "$TEMP/broken" \
    "$GAMES/TestGame-2000" "$GAMES/TestGame-2003"

for picture in "$WORK"/pictures/*.ppm; do
    sips -s format png "$picture" --out "${picture%.ppm}.png" >/dev/null
    rm "$picture"
done
