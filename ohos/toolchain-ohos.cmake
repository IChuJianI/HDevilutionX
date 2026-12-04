# Cross-compiling DevilutionX for HarmonyOS/OpenHarmony with the local NDK.
#
# Consumed by ohos/build_native.sh via -DCMAKE_TOOLCHAIN_FILE.
# Everything OHOS-specific (stdlib, visibility, sysroot) is left to the SDK's
# own toolchain file so a future NDK bump does not need edits here.

# Root of the NDK on this machine; override with OHOS_NDK_ROOT for another box.
if(DEFINED ENV{OHOS_NDK_ROOT})
    set(OHOS_SDK_ROOT "$ENV{OHOS_NDK_ROOT}" CACHE PATH "Root of the OHOS NDK" FORCE)
else()
    set(OHOS_SDK_ROOT "/data/service/hnp/hmos-clt.org/hmos-clt_1.0.0/sdk/default/openharmony/native"
        CACHE PATH "Root of the OHOS NDK (contains llvm/, sysroot/, build/cmake/)")
endif()

if(NOT EXISTS "${OHOS_SDK_ROOT}/build/cmake/ohos.toolchain.cmake")
    message(FATAL_ERROR "OHOS NDK not found at ${OHOS_SDK_ROOT}")
endif()

set(OHOS_ARCH "arm64-v8a" CACHE STRING "OHOS abi filter")
set(CMAKE_SYSTEM_NAME OHOS)
set(HARMONY_OS ON)

include("${OHOS_SDK_ROOT}/build/cmake/ohos.toolchain.cmake")

# DevilutionX targets aarch64 only on this device.
set(OHOS_STL "c++_shared" CACHE STRING "" FORCE)

# The NDK clang is 15.0.4: it rejects -std=gnu++23 and its libc++ has no
# <format>/<expected>. Keep the standard pinned here so a stray
# CMAKE_CXX_STANDARD bump upstream fails fast at configure, not at link.
set(CMAKE_CXX_STANDARD 20 CACHE STRING "" FORCE)
set(CMAKE_CXX_STANDARD_REQUIRED ON CACHE BOOL "" FORCE)

# The libraries ship inside the HAP, so they must not carry the build machine's
# directories: assert strings, __FILE__ in template instantiations and the link
# RUNPATH all record absolute paths otherwise. Rewriting the prefix at compile
# time and making the RUNPATH relative to $ORIGIN keeps both artifacts identical
# no matter where the checkout lives.
#
# One string, no ';', and no shell metacharacters in the replacement: this lands
# verbatim in the command line ninja hands to sh, where ';' splits the command and
# '<' becomes a redirect (a "can't open ohos-ndk" failure, not a compiler error).
get_filename_component(OHOS_PROJECT_DIR "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)
set(OHOS_PATH_MAP_FLAGS
    "-ffile-prefix-map=${OHOS_PROJECT_DIR}=. -ffile-prefix-map=${OHOS_SDK_ROOT}=ohos-ndk")
set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} ${OHOS_PATH_MAP_FLAGS}")
set(CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS} ${OHOS_PATH_MAP_FLAGS}")
set(CMAKE_BUILD_RPATH_USE_ORIGIN ON)
