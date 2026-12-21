# youri-wrapper

Vulkan wrapper for Winedroid on Android: exposes surface and swapchain and presents zero-copy to the native window.

## How it works

- `UPSTREAM` pins the source the wrapper is built from. `patches/series` lists our patches on top of it.
- `build.sh` builds `libvulkan_wrapper.so` with the NDK and packages `out/youri-wrapper.zip`.
- Every Monday the `Weekly update` workflow moves the pin to the newest upstream commit. If nothing is new, nothing
  changes and nothing is built. When there is something new, it commits the new pin and starts a build.
- Builds are published to the `nightly` release as `youri-wrapper.zip` with a `youri-wrapper.build.json` next to it.

Local build: set `ANDROID_NDK_HOME` and run `bash build.sh`.
