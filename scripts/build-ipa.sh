#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only

# Builds the unsigned iPhone and iPad app and packs it as an .ipa for
# AltStore, SideStore, Sideloadly, and similar tools.
# Run it after `xcodegen generate`. It needs macOS with Xcode 27.1 or later,
# or Xcode 26 with EMURPG_SDK_26 in Signing.xcconfig (see
# .github/actions/prepare-xcode-project).
#
# Usage: scripts/build-ipa.sh    Prints the path of the .ipa on stdout.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PRODUCTS="$ROOT/build/Release-iphoneos"
OUT="$ROOT/build/ipa"
# shellcheck source=cores/cores.sh
. "$ROOT/cores/cores.sh"

LOG="$ROOT/build/xcodebuild.log"
mkdir -p "$ROOT/build"
rm -rf "$PRODUCTS" "$OUT"
xcodebuild \
    -project "$ROOT/ios/Empo/Empo.xcodeproj" \
    -scheme Empo \
    -destination 'generic/platform=iOS' \
    -configuration Release \
    -derivedDataPath "$ROOT/build/DerivedData" \
    -xcconfig "$ROOT/ios/Empo/Sideload.xcconfig" \
    CODE_SIGNING_ALLOWED=NO \
    CONFIGURATION_BUILD_DIR="$PRODUCTS" \
    EMPO_CORES="$EMPO_CORES" \
    build >"$LOG" 2>&1 || {
    grep -E 'error:|fatal:|Undefined symbol|ld: ' "$LOG" | sort -u | head -60 >&2
    tail -n 30 "$LOG" >&2
    exit 1
}

APP="$PRODUCTS/Empo.app"
# SideStore and AltStore give an extension in Extensions/ no new bundle
# ID, and iOS then refuses to install the whole app.
rm -rf "$APP/Extensions"
"$ROOT/scripts/sign-app.sh" "$APP" >&2
"$ROOT/scripts/audit-ipa.sh" --cores "$EMPO_CORES" "$APP" >&2

mkdir -p "$OUT/Payload"
cp -R "$APP" "$OUT/Payload/"
(cd "$OUT" && zip -qr EmuRPG.ipa Payload && rm -rf Payload)
echo "$OUT/EmuRPG.ipa"
