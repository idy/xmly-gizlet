# Ximalaya FM (喜马拉雅 FM) for Gizlet

A Warm Midnight Studio audiobook, crosstalk, and podcast player for Gizlet handhelds (`R36S`, `R36MAX2`), built with Flutter and [`flutter_gizlet`](https://github.com/gizlet/flutter_gizlet).

Install from its [Gizlet Store page](https://gizlet.io/github.com/idy/xmly-gizlet).

## Highlights

- **Background audio & system Now Playing**: Declares `background = ["audio"]` and integrates `GizletMediaSession`, so audio keeps playing after you return to the home screen or turn off the display. Control play/pause, seek, previous/next episode, and episode queue directly from Gizlet OS's FN menu, Now Playing dock, headphone buttons, or Bluetooth remotes.
- **QR sign-in for your library & VIP**: Scan with the Ximalaya mobile app to sign in and access your own subscriptions, liked tracks, followed anchors, and purchased/VIP episodes. Free content also plays without signing in.
- **Built for daily listening**: Automatic per-episode resume bookmarks, playback speed (`0.75×`–`2.0×`), sleep timer (end of episode / 15m / 30m / 60m), ascending/descending episode order, and fast page jumps for 1,000+ episode audiobooks.
- **Phone-assisted LAN search**: Typing Chinese on a handheld D-pad is slow. Open **Phone Search** on the Search tab, scan the QR code on the same Wi-Fi, search in your phone's browser with your phone keyboard, and tap to play directly on the handheld.
- **Mali-G31 60 FPS handheld UI**: Zero `BoxShadow` blurs, zero `NoSplash` overhead, 20 FPS `RepaintBoundary`-isolated equalizer animation, and adaptive layout from 640×480 to 1024×768 and resized desktop windows.

## Why no browser web package?

Ximalaya's Web endpoints do not permit cross-origin browser requests (no CORS headers, and browsers forbid sending custom `Cookie`/`Referer` headers), and the gizlet.io sandboxed web player blocks external network origins by CSP. Therefore this app ships as a native Gizlet OS handheld package (`aarch64-unknown-linux-gnu`) and runs locally on macOS/Linux desktop for development.

## Run on a computer

Install Flutter **3.47.0+** (CI builds the handheld package with **3.47.0**) on `PATH` or set `FLUTTER_SDK`.

```sh
./scripts/dev.sh run      # Native macOS or Linux desktop window
./scripts/dev.sh build    # Build the local desktop executable
./scripts/dev.sh test     # Run flutter analyze and flutter test with committed lockfile
./scripts/dev.sh package  # Build and verify the ARM64 Gizlet OS .gzl package (ARM64 Linux)
```

## Controls

All controls route through [`gizlet/device-input`](https://github.com/gizlet/device-input) (`GizletInputScope` and `GizletButtonIntent`), respecting `GIZLET_SWAP_AB` on Gizlet OS and standard keyboard mappings on desktop (Arrows / WASD for D-pad, Space / Enter / K for A, Backspace / J for B, I for X, U for Y, Q / E for L1 / R1, O for Select, P for Start; Escape, Tab, F1–F12 and modifiers remain reserved for the system).

| Button | Browse / Album | Full-Screen Now Playing |
| --- | --- | --- |
| D-pad | Move focus / scroll | Left/Right seek `-15s` / `+30s`; Up/Down navigate controls or queue |
| A | Open album / play episode | Play / Pause |
| B | Go back / return to tabs | Return to browse (audio keeps playing) |
| X | Cycle playback speed (`0.75×`–`2.0×`) | Cycle playback speed (`0.75×`–`2.0×`) |
| Y | Quick Play / Pause | Toggle episode queue drawer |
| L / R | Previous / Next tab (or page in Album) | Previous / Next episode |
| Start | Open full-screen Now Playing | Toggle episode queue drawer |
| Select | Cycle sleep timer | Cycle sleep timer |

## Storage & privacy

All local state (sign-in cookies, playback bookmarks, recent albums, local favorites, preferences, and cached cover images) is saved strictly under `$GIZLET_SAVE_DIR` on Gizlet OS (`~/Library/Application Support/dev.idy.xmly` on macOS, `$XDG_DATA_HOME/dev.idy.xmly` on Linux). No credentials are ever bundled or uploaded to third-party servers.

## Protocol & disclaimer

This client uses Ximalaya's public/web HTTP interfaces inspired by open-source community implementations (such as `DIYgod/RSSHub` and `jerryqx/dsh-ximalaya`). It does **not** bypass paywalls or provide offline audio downloads; playback strictly follows the permissions of the signed-in user's own account. Intended for personal listening and study.

## Key files

- `lib/src/api/xm_crypto.dart` & `xm_client.dart`: Pure-Dart `xm-sign`, URL decryption, QR sign-in, search, categories, album/tracks, cloud library, and playback stream resolution.
- `lib/src/audio/`: Dual audio backend (`xyz.luan/audioplayers` direct GStreamer channel on Gizlet OS; `video_player` on macOS/Linux desktop), player state, sleep timer, and `GizletMediaSession` bridge.
- `lib/src/storage/app_store.dart`: Atomic JSON persistence under `GIZLET_SAVE_DIR` and disk cover cache.
- `lib/src/companion/phone_companion.dart`: Embedded `dart:io` LAN web companion for phone-assisted Chinese search.
- `lib/src/ui/`: Warm Midnight Studio screens, handheld focus cards, and bilingual (`zh-CN` / `en`) strings.
- `tool/ci.sh` & `.github/workflows/store-ci.yml`: ARM64 Flutter 3.47.0 + `flutter_gizlet v0.4.1` build, verification, and Gizlet Store release pipeline.

## License

Released under the [MIT License](LICENSE). Bundled font licenses are recorded in [ASSETS.md](ASSETS.md).
