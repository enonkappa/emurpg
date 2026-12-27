#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only

# Starts the Debug app on a booted Simulator, plays the EasyRPG test games
# for RPG Maker 2000 and 2003 in it, and takes pictures of the screen. The
# script fails when the app stops.
#
# Usage: scripts/simulator-smoke.sh <udid> <Empo.app> <picture folder>
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
UDID="$1"
APP="$2"
PICTURES="$3"
# shellcheck source=cores/easyrpg/.sources
. "$ROOT/cores/easyrpg/.sources"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")"
mkdir -p "$PICTURES"

xcrun simctl uninstall "$UDID" "$BUNDLE_ID"
xcrun simctl install "$UDID" "$APP"
DATA="$(xcrun simctl get_app_container "$UDID" "$BUNDLE_ID" data)"

TEMP="$(mktemp -d)"
trap 'rm -rf "$TEMP"' EXIT
git init -q "$TEMP"
git -C "$TEMP" fetch -q --depth 1 https://github.com/EasyRPG/TestGame.git "$TESTGAME_COMMIT"
git -C "$TEMP" checkout -q FETCH_HEAD

# Usage: start <name of the pictures> [game title]
start() {
    local pid second
    # Return at 6 s starts a new game, and the arrow keys then walk.
    # `simctl launch` prints "<bundle id>: <pid>". A Simulator app is a
    # macOS process, so kill -0 sees it.
    pid="$(SIMCTL_CHILD_EMPO_AUTOSTART_GAME="${2:-}" SIMCTL_CHILD_EMPO_AUTOKEYS="6:40,10:81,11:81,12:79,13:40" \
        xcrun simctl launch --terminate-running-process "$UDID" "$BUNDLE_ID" \
        -whatsNewSeenVersion 999 -disclaimerAcknowledgedVersion 999 -debugLogs YES |
        awk '{print $NF}')"
    for second in 8 12 20; do
        while [ "$SECONDS" -lt $((BEGIN + second)) ]; do sleep 1; done
        xcrun simctl io "$UDID" screenshot "$PICTURES/$1-$second.png" >/dev/null 2>&1
        kill -0 "$pid" 2>/dev/null || {
            echo "error: the app stopped in $1" >&2
            exit 1
        }
    done
}

BEGIN=$SECONDS
start empty-library
for version in 2000 2003; do
    GAME="$TEMP/TestGame-$version"
    TITLE="$(sed -n 's/^GameTitle=//p' "$GAME/RPG_RT.ini" | tr -d '\r')"
    mkdir -p "$DATA/Documents/Games/$TITLE"
    cp -R "$GAME" "$DATA/Documents/Games/$TITLE/Game"
    BEGIN=$SECONDS
    start "game-$version" "$TITLE"
    LOG="$(find "$DATA/Documents/Games/$TITLE/Logs" -name '*.log' ! -name 'session-history.log' | tail -n 1)"
    [ -n "$LOG" ] || {
        echo "error: $TITLE did not start, because it has no log" >&2
        exit 1
    }
    cp "$LOG" "$PICTURES/game-$version.log"
done
BEGIN=$SECONDS
start full-library
