#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 Mateo M. Additional terms apply: see ADDITIONAL-TERMS.md.
# Modified for EmuRPG in 2026: based on cores/psdk/build-framework-ios.sh.

# Links EasyRpgCore.framework from libeasyrpg.a, easyrpg_session.cpp and
# easyrpg_app_bridge.mm. The export list keeps every library of the engine
# inside the framework.
#
# The script does nothing when nothing changed. Xcode runs it before each
# build.
#
# Usage:
#   cores/easyrpg/build-framework-ios.sh [--sdk iphoneos|iphonesimulator]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DEPS="$ROOT/ios/Dependencies"
CORE="$DEPS/easyrpg-core"
HERE="$ROOT/cores/easyrpg"
NAME=EasyRpgCore
# shellcheck source=cores/framework-common.sh
. "$ROOT/cores/framework-common.sh"

run_locked "$CORE.framework.lock" "$0" "$@"
parse_sdk "$@"
"$HERE/fetch.sh"

TREE="$DEPS/build-$SDK-$ARCH"
FW="$TREE/$NAME.framework"
STAMP="$TREE/.easyrpg-framework"
WANT_STAMP="$( (echo "$MIN_OS" && cat "$CORE/.fetched-pin" "$0" "$HERE"/easyrpg_* "$HERE/libretro.h" \
    "$ROOT/cores/framework-common.sh" "$ROOT/cores/GameCore.h" "$ROOT/cores/gamecore.exports" \
    "$ROOT/cores/PrivacyInfo.xcprivacy") | shasum -a 256 | awk '{print $1}')"
if [ -f "$FW/$NAME" ] && [ "$(cat "$STAMP" 2>/dev/null)" = "$WANT_STAMP" ]; then
    exit 0
fi

echo "[easyrpg-framework] Linking $NAME..."
start_framework "$FW"
xcrun --sdk "$SDK" clang++ -dynamiclib -target "$TARGET" -std=c++17 -O2 -fobjc-arc \
    -I"$ROOT/cores" -I"$HERE" \
    "$HERE/easyrpg_app_bridge.mm" "$HERE/easyrpg_session.cpp" "$CORE/$SDK/libeasyrpg.a" \
    -install_name "@rpath/$NAME.framework/$NAME" \
    -Wl,-exported_symbols_list,"$ROOT/cores/gamecore.exports" -Wl,-dead_strip \
    -framework Foundation -framework UIKit -framework QuartzCore -framework CoreGraphics \
    -framework AVFoundation -framework AudioToolbox -framework CoreAudio -framework CoreMIDI \
    -framework CoreFoundation -liconv \
    -o "$BIN_DIR/$NAME"
cp -R "$CORE/RTP" "$RES/RTP"
finish_framework "$FW" "$NAME" "io.github.enonkappa.emurpg.easyrpgcore" \
    "$(cut -d" " -f1 "$CORE/.fetched-pin")" "$CORE/licenses.json"

# The app calls every name of gamecore.exports, and the linker checks
# them. Nothing else may leave the framework.
STRAY="$(nm -gU "$BIN_DIR/$NAME" | awk '$3 !~ /^_gamecore_/ {print $3}')"
if [ -n "$STRAY" ]; then
    echo "error: $NAME exports names that are not gamecore_*: $STRAY" >&2
    exit 1
fi
printf '%s\n' "$WANT_STAMP" >"$STAMP"
echo "[easyrpg-framework] Done"
