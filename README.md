# light-droid

A native macOS app for [Tinydroid](https://github.com/zhinea/tinydroid) — Android 11 apps in one process, no VM, in a real Swift/AppKit window (no browser needed).

[![home](assets/home.png)](assets/home.png)

| Device settings | CarLink on Android 11 | Landscape |
|---|---|---|
| ![settings](assets/settings.png) | ![carlink](assets/carlink.png) | ![landscape](assets/landscape.png) |

## Install

```sh
brew tap 4nkitd/light-droid
brew trust 4nkitd/light-droid
brew install --cask light-droid
```

Or grab `light-droid-v0.1.1-macos-arm64.zip` from [Releases](../../releases/tag/v0.1.1), unzip it, move `Tinydroid.app` to Applications and open it (ad-hoc signed; right-click → Open the first time if macOS complains).

Apple silicon, macOS 13 or newer. Drag an APK onto the window to install it.

## What is in it

- Native AppKit window: shared-framebuffer picture, toolbar (Back, Home, Rotate, Install APK, Settings), menus and shortcuts, drag-and-drop APK install, audio, typing.
- Window follows the device: video-style auto resize/animate on rotate, portrait and landscape.
- **Settings** (⚙): device identity presets (Pixel 5/4a, Galaxy S21/S20, OnePlus 9, custom brand/model), resolution + dpi, trackpad gestures switch.
- Trackpad: two-finger scroll, two-finger swipe left = Back, three-finger swipe down = notification shade, three-finger swipe up = Home.
- Device identity override (`--prop ro.product.*`, `ro.build.fingerprint`), permission dialogs for Location/Microphone/Camera, Bluetooth adapter + USB-host/Wi‑Fi-Direct feature flags, `wifip2p` service.
- Engine: the upstream Tinydroid `macos` branch (Rust) built as `tinydroid-engine`, plus the v0.11.5 Android system image.

Not done yet: USB host forwarding, discoverable mode, full sensor/microphone/location forwarding, portrait navigation bar (see `tools/macapp/ROADMAP.md`).

## Build from source

Needs Rust, Xcode command line tools and an `image/` next to this README (from the upstream v0.11.5 Linux package, or built with the upstream `tools/dev/setup.sh`).

    cargo build --release -p tinydroid
    ./tools/macapp/build.sh
    open build/Tinydroid.app

The Java layer (`java/tinydroid`, inside `image/`) is rebuilt with the upstream `tools/dev/java.sh` (needs the Android SDK build tools; on Apple silicon run it in a Linux VM such as Lima, with qemu-user for Google's x86-64 `aapt2`).

## Credits & licence

- [zhinea/tinydroid](https://github.com/zhinea/tinydroid) — the engine, image and everything underneath. This is a personal fork; the app name inside the bundle is still Tinydroid.
- Licence: PolyForm Noncommercial 1.0.0 (see [LICENSE](LICENSE)) — personal and solo-developer use, no companies; same as upstream.
