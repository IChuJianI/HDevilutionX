#!/bin/sh
# Build the DevilutionX engine for HarmonyOS (aarch64) with the local OHOS NDK.
#
# Produces the two native libraries the HAP needs:
#   libSDL3.so   -- the OpenHarmony SDL3 fork, bound to the ArkTS XComponent
#   libmain.so   -- the engine; libSDL3.so dlopen()s this and calls SDL_main
# and copies them, plus libc++_shared.so, into entry/libs/arm64-v8a/.
#
# Usage:
#   sh ohos/build_native.sh [--debug] [--clean] [--configure] [extra cmake args...]
#
# Dependencies are NOT fetched by this script: run
#   python3 ohos/fetch_deps.py DevilutionX-ohos dist
# first, which writes dist/cmake-deps.cmake pointing at local mirrors.

set -eu

# Same NDK root as ohos/toolchain-ohos.cmake: OHOS_SDK_NATIVE wins if set, then the
# OHOS_NDK_ROOT that the README documents, then this machine's hmos-clt install.
OHOS_SDK_NATIVE="${OHOS_SDK_NATIVE:-${OHOS_NDK_ROOT:-/data/service/hnp/hmos-clt.org/hmos-clt_1.0.0/sdk/default/openharmony/native}}"

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
PROJECT_DIR="$(dirname -- "$SCRIPT_DIR")"
SRC_DIR="$PROJECT_DIR/DevilutionX-ohos"
DEPS_CMAKE="$PROJECT_DIR/dist/cmake-deps.cmake"
SDL3_DIR="$PROJECT_DIR/third_party/SDL3"
SDL3_MIXER_DIR="$PROJECT_DIR/third_party/SDL3_mixer"
# libsmackerdec is statically linked under the LGPL, so its sources live in this
# repository; compiling that copy (rather than the dist/ mirror) makes the notice
# in THIRD_PARTY_NOTICES.md self-evidently true.
SMACKERDEC_DIR="$PROJECT_DIR/third_party/libsmackerdec"
BUILD_DIR="$PROJECT_DIR/build-ohos"
LIBS_DIR="$PROJECT_DIR/entry/libs/arm64-v8a"

CMAKE="$OHOS_SDK_NATIVE/build-tools/cmake/bin/cmake"
NINJA="$OHOS_SDK_NATIVE/build-tools/cmake/bin/ninja"
LLVM_BIN="$OHOS_SDK_NATIVE/llvm/bin"
STL_SO="$OHOS_SDK_NATIVE/llvm/lib/aarch64-linux-ohos/libc++_shared.so"

BUILD_TYPE=RelWithDebInfo
CLEAN=0
CONFIGURE_ONLY=0
EXTRA_ARGS=""
for arg in "$@"; do
    case "$arg" in
        --debug) BUILD_TYPE=Debug ;;
        --clean) CLEAN=1 ;;
        --configure) CONFIGURE_ONLY=1 ;;
        *) EXTRA_ARGS="$EXTRA_ARGS $arg" ;;
    esac
done

for f in "$CMAKE" "$NINJA" "$SRC_DIR/CMakeLists.txt" "$SDL3_DIR/CMakeLists.txt"; do
    [ -e "$f" ] || { echo "missing: $f" >&2; exit 1; }
done
if [ ! -f "$DEPS_CMAKE" ]; then
    echo "missing: $DEPS_CMAKE -- run: python3 ohos/fetch_deps.py DevilutionX-ohos dist" >&2
    exit 1
fi

if [ "$CLEAN" = 1 ]; then
    rm -rf "$BUILD_DIR"
fi

# shellcheck disable=SC2086
"$CMAKE" -S "$SRC_DIR" -B "$BUILD_DIR" -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$SCRIPT_DIR/toolchain-ohos.cmake" \
    -DCMAKE_BUILD_TYPE="$BUILD_TYPE" \
    -DCMAKE_MAKE_PROGRAM="$NINJA" \
    -DOHOS_ARCH=arm64-v8a \
    -DOHOS_STL=c++_shared \
    -C "$DEPS_CMAKE" \
    -DFETCHCONTENT_SOURCE_DIR_SDL3="$SDL3_DIR" \
    -DFETCHCONTENT_SOURCE_DIR_SDL_MIXER="$SDL3_MIXER_DIR" \
    ${SMACKERDEC_DIR:+-DFETCHCONTENT_SOURCE_DIR_LIBSMACKERDEC="$SMACKERDEC_DIR"} \
    -DUSE_SDL3=ON \
    -DNONET=ON \
    -DDISABLE_ZERO_TIER=ON \
    -DDISABLE_LTO=ON \
    -DBUILD_TESTING=OFF \
    -DNOEXIT=ON \
    $EXTRA_ARGS

if [ "$CONFIGURE_ONLY" = 1 ]; then
    echo
    echo "configured in $BUILD_DIR"
    exit 0
fi

"$CMAKE" --build "$BUILD_DIR" --target devilutionx

mkdir -p "$LIBS_DIR"
for lib in "$BUILD_DIR/libmain.so" "$BUILD_DIR/libSDL3.so" \
           "$BUILD_DIR/_deps/sdl3-build/libSDL3.so" "$BUILD_DIR/SDL3/libSDL3.so"; do
    if [ -f "$lib" ]; then
        cp "$lib" "$LIBS_DIR/"
        echo "installed $(basename "$lib") <- $lib"
    fi
done
[ -f "$LIBS_DIR/libmain.so" ] || { echo "libmain.so not found under $BUILD_DIR" >&2; exit 1; }
cp "$STL_SO" "$LIBS_DIR/libc++_shared.so"
"$LLVM_BIN/llvm-strip" --strip-unneeded "$LIBS_DIR/libmain.so" "$LIBS_DIR/libSDL3.so" 2>/dev/null || true
# clang does not apply -ffile-prefix-map to the "(lambda at <file>:<line>)" text
# inside __PRETTY_FUNCTION__, which sol2 keeps in .rodata; erase the build
# directory that survives there so the shipped libraries carry no machine path.
python3 "$SCRIPT_DIR/tools/scrub_build_paths.py"

# The unpacked engine assets (data/, ui_art/, txtdata/, ...) are loaded from
# rawfile; the MPQ search path is seeded from there by the ArkTS shell.
ASSETS_SRC="$BUILD_DIR/assets"
if [ -d "$ASSETS_SRC" ]; then
    ASSETS_DST="$PROJECT_DIR/entry/src/main/resources/rawfile/assets"
    mkdir -p "$ASSETS_DST"
    cp -R "$ASSETS_SRC/." "$ASSETS_DST/"
    echo "installed assets -> $ASSETS_DST"
fi

ls -l "$LIBS_DIR"
