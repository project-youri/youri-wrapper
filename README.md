# youri-wrapper

Vulkan wrapper for Winedroid on Android: exposes surface and swapchain and presents zero-copy to the native window.

## How it works

- `UPSTREAM` pins the source: GameNative's Mesa fork (BCn emulation, Mali and vkd3d-proton work). `patches/series`
  lists our patches on top of it.
- `build.sh` builds `libvulkan_wrapper.so` with the NDK.
- Every day the `Daily update` workflow moves the pin to the newest upstream commit. If nothing is new, nothing
  changes and nothing is built.
- Builds are published to the `nightly` release as `youri-wrapper.zip` with a `youri-wrapper.build.json` next to it.

Local build: set `ANDROID_NDK_HOME` and run `bash build.sh`.
