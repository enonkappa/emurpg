#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only

# Builds EasyRPG Player and its libraries as one static library.
#
# Usage: cores/easyrpg/build-core.sh ios|sim|mac
#
# .github/workflows/easyrpg-core.yml runs it, and publishes the result.
# The app build only downloads that (cores/easyrpg/fetch.sh). The mac
# build is for smoke_test.cpp.
#
# Output: build/easyrpg/out/<iphoneos|iphonesimulator|macosx>/libeasyrpg.a
# and build/easyrpg/src, which holds the sources.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
WORK="$ROOT/build/easyrpg"
KIND="${1:?usage: $0 ios|sim|mac}"
# shellcheck source=cores/easyrpg/.sources
. "$HERE/.sources"

CMAKE_FLAGS=(-DCMAKE_OSX_ARCHITECTURES=arm64)
case "$KIND" in
    ios) SDK=iphoneos ;;
    sim) SDK=iphonesimulator ;;
    mac) SDK=macosx ;;
    *)
        echo "error: unknown platform $KIND" >&2
        exit 2
        ;;
esac
if [ "$KIND" = mac ]; then
    CMAKE_FLAGS+=(-DCMAKE_OSX_DEPLOYMENT_TARGET=14.0)
else
    CMAKE_FLAGS+=(-DCMAKE_SYSTEM_NAME=iOS "-DCMAKE_OSX_SYSROOT=$SDK" -DCMAKE_OSX_DEPLOYMENT_TARGET=17.0)
fi

# Usage: checkout <url> <commit> <folder>
checkout() {
    [ -d "$3/.git" ] && return
    git init -q "$3"
    git -C "$3" fetch -q --depth 1 "$1" "$2"
    git -C "$3" checkout -q FETCH_HEAD
}

SRC="$WORK/src"
if [ ! -f "$SRC/.ready" ]; then
    mkdir -p "$SRC"
    checkout https://github.com/EasyRPG/Player.git "$PLAYER_COMMIT" "$SRC/player"
    git -C "$SRC/player" submodule update -q --init --depth 1 builds/libretro/libretro-common
    git -C "$SRC/player" apply "$HERE/player.patch"
    checkout https://github.com/EasyRPG/liblcf.git "$LIBLCF_COMMIT" "$SRC/player/lib/liblcf"
    checkout https://github.com/EasyRPG/RTP.git "$RTP_COMMIT" "$SRC/rtp"
    touch "$SRC/.ready"
fi

BASELINE="$(sed -n 's/.*"builtin-baseline": "\(.*\)".*/\1/p' "$HERE/vcpkg.json")"
if [ ! -x "$WORK/vcpkg/vcpkg" ]; then
    # vcpkg reads the port versions from its git history.
    git clone -q --filter=blob:none https://github.com/microsoft/vcpkg.git "$WORK/vcpkg"
    git -C "$WORK/vcpkg" checkout -q "$BASELINE"
    "$WORK/vcpkg/bootstrap-vcpkg.sh" -disableMetrics
fi
unset VCPKG_ROOT

BUILD="$WORK/build-$KIND"
cmake -S "$SRC/player" -B "$BUILD" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    "-DCMAKE_TOOLCHAIN_FILE=$WORK/vcpkg/scripts/buildsystems/vcpkg.cmake" \
    "-DVCPKG_MANIFEST_DIR=$HERE" \
    "-DVCPKG_OVERLAY_PORTS=$HERE/ports" \
    "-DVCPKG_OVERLAY_TRIPLETS=$HERE/triplets" \
    "-DVCPKG_TARGET_TRIPLET=emurpg-$KIND" \
    -DVCPKG_INSTALL_OPTIONS=--keep-going \
    "${CMAKE_FLAGS[@]}" \
    -DPLAYER_TARGET_PLATFORM=libretro \
    -DBUILD_SHARED_LIBS=OFF \
    -DPLAYER_BUILD_LIBLCF=ON \
    -DPLAYER_ENABLE_TESTS=OFF \
    -DPLAYER_WITH_NATIVE_MIDI=OFF \
    -DPLAYER_WITH_LHASA=OFF | tee "$WORK/configure-$KIND.log"
# A library that CMake does not find is a silent loss of music or fonts.
if grep -E '(playback|Resampler): No$' "$WORK/configure-$KIND.log" ||
    ! grep -q 'MIDI playback: FluidSynth' "$WORK/configure-$KIND.log" ||
    ! grep -q 'Freetype with Harfbuzz' "$WORK/configure-$KIND.log"; then
    echo "error: the build did not find every library" >&2
    exit 1
fi
cmake --build "$BUILD"

OUT="$WORK/out/$SDK"
mkdir -p "$OUT"
ARCHIVES=()
while IFS= read -r archive; do
    ARCHIVES+=("$archive")
done < <(
    find "$BUILD" -name '*.a' -not -path "*/vcpkg_installed/*"
    find "$BUILD/vcpkg_installed/emurpg-$KIND/lib" -name '*.a'
)
xcrun libtool -static -no_warning_for_no_symbols -o "$OUT/libeasyrpg.a" "${ARCHIVES[@]}"
ls -l "$OUT/libeasyrpg.a"
