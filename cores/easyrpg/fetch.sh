#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 Mateo M. Additional terms apply: see ADDITIONAL-TERMS.md.
# Modified for EmuRPG in 2026: based on cores/psdk/fetch.sh.

# Downloads the EasyRPG core that cores/easyrpg/.version pins into
# ios/Dependencies/easyrpg-core. .github/workflows/easyrpg-core.yml
# builds it.
#
# The folder holds <sdk>/libeasyrpg.a, licenses.json and RTP, the free
# replacement of the RPG Maker 2000 and 2003 runtime package.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PIN="$REPO_ROOT/cores/easyrpg/.version"
DEST="$REPO_ROOT/ios/Dependencies/easyrpg-core"

if [ -z "${EASYRPG_CORE_LOCKED:-}" ]; then
    EASYRPG_CORE_LOCKED=1 exec lockf -k "$DEST.lock" "$0" "$@"
fi

# shellcheck disable=SC1090
. "$PIN"
if [ -z "${EASYRPG_CORE_VERSION:-}" ] || [ -z "${EASYRPG_CORE_SHA256:-}" ] || [ -z "${EASYRPG_CORE_URL:-}" ]; then
    echo "error: $PIN must set EASYRPG_CORE_VERSION, EASYRPG_CORE_SHA256 and EASYRPG_CORE_URL" >&2
    exit 1
fi

FETCHED="$EASYRPG_CORE_VERSION $EASYRPG_CORE_SHA256"
if [ "$(cat "$DEST/.fetched-pin" 2>/dev/null)" = "$FETCHED" ]; then
    exit 0
fi

WORK="$(mktemp -d "$DEST.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/core"
"$REPO_ROOT/tools/fetch-release.sh" "$EASYRPG_CORE_URL" "$EASYRPG_CORE_SHA256" "$WORK/core"
printf '%s\n' "$FETCHED" >"$WORK/core/.fetched-pin"
rm -rf "$DEST"
mv "$WORK/core" "$DEST"
