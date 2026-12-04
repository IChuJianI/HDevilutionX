# Cross-compiling for HarmonyOS/OpenHarmony (OHOS NDK, aarch64-linux-ohos).
#
# Driven by ohos/build_native.sh, which passes the SDK's ohos.toolchain.cmake.
# Like platforms/android.cmake, everything is built from source and packaged
# with the app; unlike Android there is no JNI bridge in the engine -- the ArkTS
# shell talks to libSDL3.so and the engine .so is loaded by SDL itself.

# General build options.
set(BUILD_TESTING OFF)

# The NDK clang is 15.x: no C++23, and its libc++ has neither <format> nor
# <expected>. This baseline is C++20 + libfmt + tl::expected, so pin it here to
# keep a stray upstream bump from breaking the mobile build silently.
set(CMAKE_CXX_STANDARD 20)

# SDL must stay a shared library: the ArkTS XComponent is bound to libSDL3.so,
# which dlopen()s the engine back as libmain.so. Every other dependency is
# archived into libmain.so.
set(DEVILUTIONX_STATIC_SDL3 OFF CACHE BOOL "Link SDL3 dynamically" FORCE)

# The NDK libc++ is only usable as libc++_shared.so; `-static-libstdc++` is a
# GCC flag that has no libc++ equivalent here.
set(DEVILUTIONX_STATIC_CXX_STDLIB OFF)

# No system packages on this platform: every dependency is mirrored locally and
# built statically into the engine (see dist/cmake-deps.cmake).
set(DEVILUTIONX_SYSTEM_SDL3 OFF)
set(DEVILUTIONX_SYSTEM_SDL_IMAGE OFF)
set(DEVILUTIONX_SYSTEM_SDL_MIXER OFF)
set(DEVILUTIONX_SYSTEM_LIBFMT OFF)
set(DEVILUTIONX_SYSTEM_LIBPNG OFF)
set(DEVILUTIONX_SYSTEM_BZIP2 OFF)
set(DEVILUTIONX_SYSTEM_SHEENBIDI OFF)
set(DEVILUTIONX_SYSTEM_UNORDERED_DENSE OFF)
set(DEVILUTIONX_SYSTEM_MAGIC_ENUM OFF)
set(DEVILUTIONX_SYSTEM_LUA OFF)
set(DEVILUTIONX_SYSTEM_MPQFS OFF)
set(DEVILUTIONX_SYSTEM_SOL2 OFF)
# zlib ships with the NDK sysroot (libz.so is a public OHOS library).
set(DEVILUTIONX_SYSTEM_ZLIB ON)

# find_package(PNG) must see the libpng built from source, see finders/FindPNG.
list(APPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_LIST_DIR}/../finders")

# Multiplayer needs libzt/asio and a desktop network stack; not for this port.
set(NONET ON)
set(DISABLE_ZERO_TIER ON)

# Discord and the Windows screen reader are not available on OHOS.
set(DISCORD_INTEGRATION OFF)
set(SCREEN_READER_INTEGRATION OFF)

# Static deps must be position independent to end up in one shared lib.
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

# Package the assets with the HAP instead of building devilutionx.mpq (smpq is
# not available here, and Android takes the same unpacked route).
set(BUILD_ASSETS_MPQ OFF)

# Disable sanitizers. They're not supported out-of-the-box.
set(ASAN OFF)
set(UBSAN OFF)

# Disable in-game options to exit the game: leaving the game must go through the
# ArkTS shell (SDL ends the ability), not through exit() inside the process.
set(NOEXIT ON)
