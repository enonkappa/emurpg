#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 Mateo M. Additional terms apply: see ADDITIONAL-TERMS.md.

# Downloads the EasyWolf web player that cores/wolf/.version pins, from
# the releases of Mysterken/EasyWolf (MIT or Apache-2.0), into
# ios/Dependencies/easywolf-web. index.html.patch makes its page run the
# game of the folder that holds it, in the web view of the MV/MZ core.
#
# The MvmzCore targets copy the folder into MvmzCore.framework as
# `easywolf`, and WolfCore copies it into a WOLF game folder at each
# start. licenses-easywolf.json is the notice of the licenses screen.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PIN="$REPO_ROOT/cores/wolf/.version"
PATCH="$REPO_ROOT/cores/wolf/index.html.patch"
DEST="$REPO_ROOT/ios/Dependencies/easywolf-web"

# The two MvmzCore targets can run this at the same time. lockf runs one
# at a time, and the second then finds the player in place.
if [ -z "${EASYWOLF_LOCKED:-}" ]; then
    mkdir -p "$(dirname "$DEST")"
    EASYWOLF_LOCKED=1 exec lockf -k "$DEST.lock" "$0" "$@"
fi

# shellcheck disable=SC1090
. "$PIN"
for NAME in EASYWOLF_VERSION EASYWOLF_SHA256 EASYWOLF_ASSET NOTO_CJK_COMMIT NOTO_FONT_SHA256 NOTO_LICENSE_SHA256; do
    if [ -z "${!NAME:-}" ]; then
        echo "error: $PIN must set $NAME" >&2
        exit 1
    fi
done

# A new patch needs a new copy too.
FETCHED="$EASYWOLF_VERSION $EASYWOLF_SHA256 $NOTO_CJK_COMMIT $NOTO_FONT_SHA256 $(shasum -a 256 "$PATCH" | cut -d ' ' -f 1)"
if [ "$(cat "$DEST/.fetched-pin" 2>/dev/null)" = "$FETCHED" ]; then
    exit 0
fi

WORK="$(mktemp -d "$DEST.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/web"
# tar on macOS reads a zip as well.
"$REPO_ROOT/tools/fetch-release.sh" \
    "https://github.com/Mysterken/EasyWolf/releases/download/$EASYWOLF_VERSION/$EASYWOLF_ASSET" \
    "$EASYWOLF_SHA256" "$WORK/web"
patch -s -d "$WORK/web" -p1 <"$PATCH"
rm -f "$WORK/web/index.html.orig"

# The patched page reads its font from fonts/ next to it.
fetch_pinned() {
    curl -fL --retry 3 -o "$3" "$1"
    local ACTUAL
    ACTUAL="$(shasum -a 256 "$3" | cut -d ' ' -f 1)"
    if [ "$ACTUAL" != "$2" ]; then
        echo "error: $1 has the sha256 $ACTUAL, but the pin has $2" >&2
        exit 1
    fi
}
NOTO="https://cdn.jsdelivr.net/gh/notofonts/noto-cjk@$NOTO_CJK_COMMIT/Sans"
mkdir "$WORK/web/fonts"
fetch_pinned "$NOTO/SubsetOTF/JP/NotoSansJP-Regular.otf" "$NOTO_FONT_SHA256" "$WORK/web/fonts/NotoSansJP-Regular.otf"
fetch_pinned "$NOTO/LICENSE" "$NOTO_LICENSE_SHA256" "$WORK/noto-license.txt"

python3 - "$WORK/web" "$WORK/noto-license.txt" <<'EOF'
import json, pathlib, sys
web = pathlib.Path(sys.argv[1])
read = lambda name: (web / name).read_text(encoding="utf-8")
entries = [
    {"name": "EasyWolf", "license": "MIT OR Apache-2.0", "text": read("LICENSE-MIT") + "\n\n" + read("LICENSE-APACHE")},
    {"name": "EasyWolf third-party notices", "license": "Various", "text": read("THIRD-PARTY-NOTICES.txt")},
    {"name": "Noto Sans JP", "license": "OFL-1.1", "text": pathlib.Path(sys.argv[2]).read_text(encoding="utf-8")},
]
(web / "licenses-easywolf.json").write_text(json.dumps(entries, ensure_ascii=False), encoding="utf-8")
EOF

printf '%s\n' "$FETCHED" >"$WORK/web/.fetched-pin"
rm -rf "$DEST"
mv "$WORK/web" "$DEST"
