#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only

# Starts the Debug app on a booted Simulator, plays a game of each RPG Maker
# version in it, and takes pictures of the screen. The games for 2000 and
# 2003 are the EasyRPG test games. The script fails when the app stops or
# when a game writes no log.
#
# Usage: scripts/simulator-smoke.sh <udid> <Empo.app> <picture folder>
set -Eeuo pipefail
trap 'echo "error: line $LINENO failed with $?: $BASH_COMMAND" >&2' ERR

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

# A running game leaves this file, and the next start of the app then
# reports a crash instead of opening the next game.
MARKER="$(sed -n 's/.*sessionActiveMarkerName = "\(.*\)"/\1/p' \
    "$ROOT/ios/GameProbe/Sources/GameProbe/Backup/BackupSet/BackupSetRules.swift")"
[ -n "$MARKER" ]

# A Simulator that just started can refuse a picture for some seconds.
picture() {
    local try
    for try in 1 2 3 4 5; do
        xcrun simctl io "$UDID" screenshot "$1" >"$TEMP/picture.log" 2>&1 && return 0
        sleep 1
    done
    echo "error: no picture $1 after $try tries: $(cat "$TEMP/picture.log")" >&2
    FAILED=1
}

# Usage: start <name of the pictures> [game title] [keys] [turns]
#
# Every Simulator reports a game controller, and the app hides the touch
# controls for it. EMPO_UITEST_CONTROLLER=none makes the app ignore it.
start() {
    local begin=$SECONDS pid second
    find "$DATA/Documents" -name "$MARKER" -delete
    # `simctl launch` prints "<bundle id>: <pid>". A Simulator app is a
    # macOS process, so kill -0 sees it.
    pid="$(SIMCTL_CHILD_EMPO_AUTOSTART_GAME="${2:-}" SIMCTL_CHILD_EMPO_AUTOKEYS="${3:-}" \
        SIMCTL_CHILD_EMPO_AUTOROTATE="${4:-}" SIMCTL_CHILD_EMPO_UITEST_CONTROLLER=none \
        xcrun simctl launch --terminate-running-process "$UDID" "$BUNDLE_ID" \
        -whatsNewSeenVersion 999 -disclaimerAcknowledgedVersion 999 -debugLogs YES |
        awk '{print $NF}')"
    # The app can need half a minute to start on a busy machine, and the
    # keys count from the start of the game.
    if [ -n "${2:-}" ]; then
        until compgen -G "$DATA/Documents/Games/$2/Logs/2*.log" >/dev/null ||
            [ "$SECONDS" -ge $((begin + 90)) ] || ! kill -0 "$pid" 2>/dev/null; do
            sleep 1
        done
        begin=$SECONDS
    fi
    for second in 8 14 24; do
        while [ "$SECONDS" -lt $((begin + second)) ]; do sleep 1; done
        picture "$PICTURES/$1-$second.png"
        kill -0 "$pid" 2>/dev/null || {
            echo "error: the app stopped in $1" >&2
            FAILED=1
            break
        }
    done
    [ -n "${2:-}" ] || return 0
    cat "$DATA/Documents/Games/$2/Logs"/2*.log >"$PICTURES/$1.log" 2>/dev/null || {
        echo "error: $2 did not start, because it has no log" >&2
        FAILED=1
    }
}

FAILED=0
start empty-library

mkdir -p "$DATA/Documents/Games"
"$ROOT/scripts/make-test-games.py" "$DATA/Documents/Games" >"$TEMP/titles"
for version in 2000 2003; do
    GAME="$TEMP/TestGame-$version"
    TITLE="$(sed -n 's/^GameTitle=//p' "$GAME/RPG_RT.ini" | tr -d '\r')"
    mkdir -p "$DATA/Documents/Games/$TITLE"
    cp -R "$GAME" "$DATA/Documents/Games/$TITLE/Game"
    # Return (40) picks the language and starts the game. Then the arrow
    # keys (81 down, 79 right) walk.
    start "game-$version" "$TITLE" "6:40,10:40,16:81,17:81,18:81,19:79,20:79,21:79" \
        "$([ "$version" = 2000 ] || echo 15:landscape)"
done
# Each game moves a square to the right with the arrow key. The last picture
# of MV and MZ shows the cheat menu, which HOME (74) opens.
while IFS= read -r TITLE; do
    KEYS="9:79,10:79,11:79,12:79,16:79,17:79,18:79,19:79,20:79,21:79"
    case "$TITLE" in
        "Test MV" | "Test MZ") KEYS="$KEYS,22:74" ;;
    esac
    start "${TITLE// /-}" "$TITLE" "$KEYS"
    # EmuRPG's own fixes load in every game: cores/mvmz/compat.js and
    # Resources/emurpg_rgss_fixups.rb each log a line.
    case "$TITLE" in
        "Test MV" | "Test MZ") MARK="EmuRPG compat: on" ;;
        *) MARK="[EmuRPG fix-ups] on" ;;
    esac
    grep -qF "$MARK" "$PICTURES/${TITLE// /-}.log" 2>/dev/null || {
        echo "error: the log of $TITLE has no \"$MARK\"" >&2
        FAILED=1
    }
done <"$TEMP/titles"
start full-library
exit "$FAILED"
