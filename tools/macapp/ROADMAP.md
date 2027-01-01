# Tinydroid for macOS — hardware & UX milestones

Acceptance: CarLink → Diagnostics → **Checks**: all five pass; window gestures behave like iPhone Mirroring and are switchable in Settings.

## Status

| Item | State |
|---|---|
| Native Swift/AppKit app, auto rotate/resize, toolbar, Settings sheet (identity presets, resolution/dpi) | done |
| CarLink 1.1.0 installed, launches, permission screen, capability probe | done (blocked at hardware checks) |

## M1 — Permission layer (Java image rebuild)

- `Ask.java`: add groups LOCATION (ACCESS_FINE/COARSE_LOCATION), MICROPHONE (RECORD_AUDIO), CAMERA; dialog Allow/Deny like contacts.
- Prerequisite: Android SDK tools (`tools/dev/setup.sh`, license accepted by Boss) + cf-sandbox Linux env, `tools/dev/java.sh`, copy `image/` back.

## M2 — Location (host → device)

- Swift: CoreLocation (Info.plist NSLocationWhenInUseUsageDescription), permission request, updates on the ws channel (`loc lat lon acc …`).
- Engine: Java `ILocationManager` service — providers gps/network enabled, last known, listeners; props `ro.location…` if checked.

## M3 — Bluetooth (host → device)

- Swift: CoreBluetooth (NSBluetoothAlwaysUsageDescription), state + BLE scan results forwarded (`bt state on`, `bt dev …`).
- Engine: Java `BluetoothManager`/`IBluetooth` service — `isEnabled/state`, `enable()` → STATE_ON, bonded/scan collections, broadcast `STATE_CHANGED`; feature `android.hardware.bluetooth` + `bluetooth_le`.

## M4 — Microphone

- Engine: `AudioRecord` native (PCM from host) instead of stub; ask MICROPHONE group.
- Swift: AVAudioEngine input (NSMicrophoneUsageDescription) → 16 kHz mono frames (`mic …`).

## M5 — USB host & Wi‑Fi Direct

- Features: `android.hardware.usb.host`, `android.hardware.wifi.direct` in `Pm.FEATURES`.
- USB: `UsbManager` service + host USB forwarding (optional for wireless; Swift IOKit).
- Wi‑Fi Direct: `WifiP2pManager` service (groups/peers) — CarLink says hotspot fallback exists; implement feature + service so check passes.
- Wi‑Fi: `Radio`/`Wifi` — hotspot mode path if available.

## M6 — Mirroring-style gestures + Settings toggle

- Settings: **Gestures** section, on/off toggle ("Trackpad gestures: scroll, pinch, swipe-back, right-click back").
- Swift app: two-finger scroll (exists), pinch-to-zoom (window zoom), two-finger swipe back, right-click = Back, trackpad click = tap, long-press drag; store in UserDefaults `gestures.enabled`.
