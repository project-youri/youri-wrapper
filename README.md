# youri-wrapper

Vulkan wrapper for Winedroid on Android: exposes surface and swapchain and presents zero-copy to the native window.

## How it works

- `UPSTREAM` pins the source of the default wrapper; `patches/series` lists our patches on top of it.
- `UPSTREAM.gamenative` pins a second wrapper built from GameNative's Mesa fork (BCn emulation, Mali and vkd3d-proton
  work); its patches are under `patches/gamenative/`.
- `build.sh` builds `libvulkan_wrapper.so` with the NDK. `VARIANT=gamenative bash build.sh` builds the second one.
- Every day the `Daily update` workflow moves both pins to the newest upstream commits. If nothing is new, nothing
  changes and nothing is built.
- Builds are published to the `nightly` release as `youri-wrapper.zip` and `youri-wrapper-gamenative.zip`, each with a
  `.build.json` next to it.

Local build: set `ANDROID_NDK_HOME` and run `bash build.sh`.
