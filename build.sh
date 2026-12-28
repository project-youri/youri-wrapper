#!/usr/bin/env bash
# Build the Vulkan wrapper for Android (Bionic) from the upstream pinned in UPSTREAM, plus our patch
# series. The Bionic shims (libdrm/xcb headers, stubs, .pc files) come from a pinned Mesa archive.
# Needs: Linux, Android NDK (ANDROID_NDK_HOME), meson >= 1.7, ninja, python3, curl, unzip, zip.
# Output: out/youri-wrapper.zip and out/youri-wrapper.build.json (fixed names).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$HERE"
# VARIANT=default builds the pin in UPSTREAM with patches/; any other name uses UPSTREAM.<name> with
# patches/<name>/ and produces youri-wrapper-<name>.zip.
VARIANT="${VARIANT:-default}"
if [ "$VARIANT" = default ]; then
  PIN="$ROOT/UPSTREAM"; PATCHES="$HERE/patches"
else
  PIN="$ROOT/UPSTREAM.$VARIANT"; PATCHES="$HERE/patches/$VARIANT"
fi
[ -f "$PIN" ] || { echo "wrapper: unknown variant $VARIANT" >&2; exit 1; }
WORK="${WORK:-$ROOT/build/wrapper-$VARIANT}"
OUT="${OUT:-$ROOT/out}"

: "${ANDROID_NDK_HOME:?set ANDROID_NDK_HOME}"

# The pinned upstream comes from UPSTREAM; WRAPPER_REPO / WRAPPER_REF override it for a test build.
REPO="${WRAPPER_REPO:-$(grep -E '^repo=' "$PIN" | cut -d= -f2-)}"
REF="${WRAPPER_REF:-$(grep -E '^ref=' "$PIN" | cut -d= -f2-)}"
OWNER="${REPO%%/*}"

rm -rf "$WORK"; mkdir -p "$WORK" "$OUT"
git clone --filter=blob:none --quiet "https://github.com/${REPO}.git" "$WORK/src"
git -C "$WORK/src" checkout --quiet "$REF"
FULL_REF="$(git -C "$WORK/src" rev-parse HEAD)"

# Our patch series on top of the pinned upstream (see patches/series).
bash "$ROOT/scripts/apply_patches.sh" "$WORK/src" "$PATCHES"

# Fetch shims from a fixed commit because the former wrapper-bionic repository is unavailable.
SHIMS_ZIP="$WORK/shims.zip"
SHIMS_URL="https://raw.githubusercontent.com/leegao/mesa-26.2/76f1adace887e383ec5c066cbb97f6c3647aae08/shims.zip"
SHIMS_SHA256="e9c4558e220e5eaea8eede5079a7fbd0da354afaf32e80f815e36f90827eea95"
curl --fail --location --silent --show-error "$SHIMS_URL" --output "$SHIMS_ZIP"
printf '%s  %s\n' "$SHIMS_SHA256" "$SHIMS_ZIP" | sha256sum --check --status \
  || { echo "wrapper: shims.zip checksum mismatch" >&2; exit 1; }
unzip -tq "$SHIMS_ZIP"
unzip -q "$SHIMS_ZIP" -d "$WORK"

CLANG_DIR="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/lib/clang"
CLANG_VER="$(ls "$CLANG_DIR" 2>/dev/null | sort -V | tail -n1)"
CLANG_VER="${CLANG_VER:-18}"

CROSS="$WORK/android-aarch64.ini"
cat > "$CROSS" <<EOF
[constants]
ndk_home = '$ANDROID_NDK_HOME'
ndk_bin = ndk_home / 'toolchains/llvm/prebuilt/linux-x86_64/bin'
ndk_sysroot = ndk_home / 'toolchains/llvm/prebuilt/linux-x86_64/sysroot'

[binaries]
c = [ndk_bin / 'aarch64-linux-android30-clang']
cpp = [ndk_bin / 'aarch64-linux-android30-clang++', '-fno-exceptions', '-fno-unwind-tables',
       '-fno-asynchronous-unwind-tables', '--start-no-unused-arguments', '-static-libstdc++',
       '--end-no-unused-arguments', '-D__TERMUX__']
ar = ndk_bin / 'llvm-ar'
strip = ndk_bin / 'llvm-strip'
pkg-config = '/usr/bin/pkg-config'

[host_machine]
system = 'android'
cpu_family = 'aarch64'
cpu = 'aarch64'
endian = 'little'

[properties]
sys_root = ndk_sysroot
needs_exe_wrapper = true
pkg_config_libdir = '$WORK/shims'

[built-in options]
c_args = ['-fno-emulated-tls', '-D__TERMUX__', '-DSYS_memfd_create=279', '-I' + '$WORK' + '/shims/include',
          '-DHAVE_STRUCT_TIMESPEC', '-DHAVE_DLFCN_H', '-UHAVE_SECURE_GETENV', '-UHAVE_QSORT_S',
          '-include', 'fcntl.h', '-include', 'time.h']
cpp_args = ['-fno-emulated-tls', '-I' + '$WORK' + '/shims/include',
            '-DHAVE_STRUCT_TIMESPEC', '-DHAVE_DLFCN_H', '-UHAVE_SECURE_GETENV', '-UHAVE_QSORT_S',
            '-include', 'fcntl.h', '-include', 'time.h', '-include', 'dlfcn.h']
c_link_args = ['-Wl,--allow-shlib-undefined',
               '-L' + '$WORK' + '/shims',
               '-L' + ndk_home + '/toolchains/llvm/prebuilt/linux-x86_64/lib/clang/$CLANG_VER/lib/linux/aarch64']
cpp_link_args = ['-Wl,--allow-shlib-undefined',
                 '-L' + '$WORK' + '/shims',
                 '-L' + ndk_home + '/toolchains/llvm/prebuilt/linux-x86_64/lib/clang/$CLANG_VER/lib/linux/aarch64']
EOF

# Options from the wrapper-bionic build script. android-strict must stay off: with it Mesa hides VK_KHR_surface,
# VK_KHR_android_surface and VK_KHR_swapchain from apps that load the wrapper directly, so DXVK cannot start.
meson setup "$WORK/build" "$WORK/src" --cross-file "$CROSS" \
  -Dbuildtype=release -Dcpp_rtti=false -Dgbm=disabled -Dopengl=false \
  -Dllvm=disabled -Dshared-llvm=disabled -Dplatforms=android -Dandroid-strict=false \
  -Dgallium-drivers= -Dxmlconfig=disabled -Dvulkan-drivers=wrapper

ninja -C "$WORK/build" src/vulkan/wrapper/libvulkan_wrapper.so
# Android has no X11/xcb: if the library still asks for them it can never load on a phone.

LIB="$WORK/build/src/vulkan/wrapper/libvulkan_wrapper.so"
[ -f "$LIB" ] || { echo "wrapper: $REPO@$REF produced no libvulkan_wrapper.so" >&2; exit 1; }

if command -v llvm-readelf >/dev/null 2>&1 || [ -x "$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-readelf" ]; then
  READELF="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-readelf"
  if "$READELF" -d "$LIB" | grep -E "NEEDED.*(libxcb|libX11)" ; then
    echo "wrapper: library needs X11 libraries, it cannot load on Android" >&2; exit 1
  fi
fi

mkdir -p "$WORK/pkg"
# libvulkan_wrapper.so links libadrenotools.so (and its hook libraries), so they ship next to it.
# The subproject folder is named differently by the two upstreams.
find "$WORK/build/subprojects" -name '*.so' -path '*adrenotools*' -exec cp {} "$WORK/pkg/" \;
[ -f "$WORK/pkg/libadrenotools.so" ] || { echo "wrapper: libadrenotools.so was not built" >&2; exit 1; }
# The adrenotools meson build leaves its hook libraries out, but the loader asks for libhook_impl.so and
# libmain_hook.so (and the optional redirect/alloc hooks) next to the wrapper: build them from the same checkout.
HOOKSRC="$(find "$WORK/src/subprojects" -path '*src/hook/hook_impl.cpp' -print -quit | xargs -r dirname)"
[ -n "$HOOKSRC" ] || { echo "wrapper: adrenotools hook sources not found" >&2; exit 1; }
ATROOT="$(cd "$HOOKSRC/../.." && pwd)"
NDKBIN="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin"
HCC="$NDKBIN/aarch64-linux-android30-clang"; HCXX="$NDKBIN/aarch64-linux-android30-clang++"
LNS="$ATROOT/lib/linkernsbypass"
"$HCXX" -shared -fPIC -O2 -std=c++17 -fvisibility=hidden -static-libstdc++ -Wl,-soname,libhook_impl.so \
  -I"$ATROOT/include" -I"$LNS" "$HOOKSRC/hook_impl.cpp" "$LNS/android_linker_ns.cpp" "$LNS/elf_soname_patcher.cpp" \
  -llog -ldl -o "$WORK/pkg/libhook_impl.so"
for h in main_hook file_redirect_hook gsl_alloc_hook; do
  "$HCC" -shared -fPIC -O2 -fvisibility=hidden -Wl,-z,global -Wl,-soname,lib$h.so -I"$HOOKSRC" -I"$ATROOT/include" \
    "$HOOKSRC/$h.c" -L"$WORK/pkg" -lhook_impl -o "$WORK/pkg/lib$h.so"
done
if readelf -d "$WORK/pkg/libhook_impl.so" | grep -q 'libc++_shared'; then echo "wrapper: libhook_impl.so still needs libc++_shared.so" >&2; exit 1; fi
for h in hook_impl main_hook file_redirect_hook gsl_alloc_hook; do [ -f "$WORK/pkg/lib$h.so" ] || { echo "wrapper: lib$h.so missing" >&2; exit 1; }; done
# It also needs libdrm.so, which Android does not have: the bionic build from the shims (it only needs libc).
cp "$WORK/shims/libdrm.so" "$WORK/pkg/libdrm.so"
# libcutils.so and libhardware.so are not reachable from an app's linker namespace: small replacements for the
# app process only, in their own folder so Wine's child processes keep the system ones.
CC="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android30-clang"
mkdir -p "$WORK/pkg/appns"
for l in cutils hardware; do
  "$CC" -shared -fPIC -O2 -Wl,-soname,lib$l.so -o "$WORK/pkg/appns/lib$l.so" "$HERE/appns/lib$l.c"
done

"$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-strip" \
  -o "$WORK/pkg/libvulkan_wrapper.so" "$LIB"

cat > "$WORK/pkg/meta.json" <<EOF
{
  "schemaVersion": 1,
  "name": "Youri Vulkan wrapper layer",
  "description": "Vulkan wrapper layer between DXVK/Wine and the real driver, built from $REPO@$FULL_REF",
  "author": "Youri build, based on $OWNER",
  "packageVersion": "${FULL_REF:0:7}",
  "vendor": "$OWNER",
  "driverVersion": "${FULL_REF:0:7}",
  "minApi": 30,
  "libraryName": "libvulkan_wrapper.so"
}
EOF

cp "$WORK/src/NOTICE" "$WORK/pkg/NOTICE.txt" 2>/dev/null || true
cp "$WORK/src/LICENSE" "$WORK/pkg/LICENSE.txt" 2>/dev/null || true

( cd "$WORK/pkg" && zip -qr "$WORK/wrapper-raw.zip" . )

python3 "$ROOT/scripts/finish_build.py" finish --driver wrapper --variant "$VARIANT" --zip "$WORK/wrapper-raw.zip" \
  --upstream "${REPO}@${FULL_REF}" --upstream-version "${FULL_REF:0:7}" \
  --patch-dir "$PATCHES" --out "$OUT"
