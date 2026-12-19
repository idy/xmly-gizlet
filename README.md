# Ximalaya FM (喜马拉雅 FM) for Gizlet

An audiobook, crosstalk and podcast player for Ximalaya on Gizlet handhelds (R36S, R36MAX2), built for listening every day: open it and press A to carry on where you stopped. Built with Flutter and [`flutter_gizlet`](https://github.com/gizlet/flutter_gizlet).

Install it from its [Gizlet Store page](https://gizlet.io/github.com/idy/xmly-gizlet). Changes are listed in [CHANGELOG.md](CHANGELOG.md).

## Features

- **Pick up where you left off.** Home opens on the episode you were listening to; A resumes it to the second. Every episode keeps its own position, finished episodes get a check mark, and the Library's History lists every album you have started.
- **Whole albums, not one page.** Playback runs on through all of an album's episodes, loading the next 30 as it goes, so a 1,000-episode audiobook plays from start to end. Resuming from Home or History opens the album at the episode's own page.
- **Background playback.** `background = ["audio"]` and a `GizletMediaSession`: go home from the FN menu and keep listening with the screen off. The FN menu, the Now Playing page, headphones and Bluetooth remotes play, pause, seek, skip and pick episodes (a 200-episode window around the current one).
- **Sign in with the Ximalaya app.** Scan a QR code to see your subscriptions, liked tracks and followed anchors and to play the VIP and purchased episodes your account can play. Free episodes play without signing in, and VIP albums say so before you try.
- **Fast search without Chinese input.** The on-screen keyboard types pinyin and initials, and suggestions appear as you type: `santi` finds 三体, `gdg` finds 郭德纲. Trending searches come from Ximalaya. Phone search is the other fast path: scan a QR code on the same Wi-Fi and search with your phone's keyboard.
- **Made for the handheld.** Every button has one job per screen, Back returns to the exact row you came from, speed (0.75×–2.0×) and the sleep timer (end of episode, 15, 30, 60 minutes) are one press away, and a dropped stream or expired link reconnects at the same second. The UI follows the Mali-G31 rules (no blur, no ink, animation isolated at 20 FPS) and lays out from 640×480 to any desktop window.

## Controls

Controls come from [`gizlet/device-input`](https://github.com/gizlet/device-input), which applies `GIZLET_SWAP_AB` on Gizlet OS and the default keys on a desktop: arrows or W A S D for the D-pad, Space / Enter / K for A, Backspace / J for B, I for X, U for Y, Q / E for L1 / R1, Z / C for L2 / R2, O for Select, P for Start. Escape, Tab, F1–F12 and modifier keys are left to the system.

| Button | Browsing | Album | Now Playing |
| --- | --- | --- | --- |
| D-pad | Move | Move; Right from the album info jumps to the playing episode | Left / Right: back 15 s / ahead 30 s |
| A | Open / play | Play the episode | Play / pause |
| B | Back | Back | Back (audio keeps playing); closes the queue |
| L1 / R1 | Previous / next tab | Previous / next page | Previous / next episode |
| L2 / R2 | | Ten pages back / ahead | |
| X | Speed | Sort order | Speed |
| Y | Play / pause | Play / pause | Episode queue |
| Start | Now Playing | Now Playing | Episode queue |
| Select | Sleep timer | Sleep timer | Sleep timer |

On the on-screen keyboard, B deletes a letter and closes the keyboard once the text is empty.

## Why there is no browser package

Ximalaya's web endpoints send no CORS headers and need `Cookie` and `Referer` headers a browser will not let a page set, and the gizlet.io player blocks other origins. The app ships as a Gizlet OS package (`aarch64-unknown-linux-gnu`) and runs on macOS and Linux desktops for development.

## Run on a computer

Install Flutter 3.47.0 or newer (CI packages with 3.47.0) on `PATH`, or set `FLUTTER_SDK`. The macOS build needs Xcode.

```sh
./scripts/dev.sh run      # macOS or Linux desktop window
./scripts/dev.sh build    # desktop build
./scripts/dev.sh test     # flutter analyze and flutter test
./scripts/dev.sh package  # Gizlet OS .gzl in dist/ (ARM64 Linux only)
```

### Store screenshots

The screenshots are rendered from the app's widgets at 1024×768 with real content:

```sh
dart --packages=.dart_tool/package_config.json tool/capture_data.dart   # fetches into build/capture/
flutter test --no-pub tool/capture_screenshots.dart                     # writes store/screen-*.png
```

## Storage and privacy

Sign-in cookies, positions, history, saved albums, search history, preferences and cached covers are kept under `$GIZLET_SAVE_DIR` on Gizlet OS (`~/Library/Application Support/dev.idy.xmly` on macOS, `$XDG_DATA_HOME/dev.idy.xmly` on Linux), and nowhere else. Phone search runs a server on the local network only while it is in use: it answers only the phone that scanned the QR code (a fresh random token each time) and stops after ten idle minutes.

## Protocol and disclaimer

The app talks to Ximalaya's web endpoints the way open-source projects such as [DIYgod/RSSHub](https://github.com/DIYgod/RSSHub) and [jerryqx/dsh-ximalaya](https://github.com/jerryqx/dsh-ximalaya) document them. It does not bypass payment or download audio: it plays what the signed-in account may play. It is an unofficial client for personal listening; the audio belongs to Ximalaya and its rights holders. Listening positions stay on the handheld, because the web endpoints offer no way to report them to the phone app.

## Key files

- `lib/src/api/xm_crypto.dart`, `xm_client.dart`: `xm-sign`, play URL decryption, QR sign-in, search and suggestions, categories, albums and episodes, the cloud library, and stream resolution.
- `lib/src/audio/player_controller.dart`: the album-wide queue, positions, speed, sleep timer and reconnection. `media_session_bridge.dart` reports to Gizlet OS; `gizlet_audio_backend.dart` plays through flutter-pi's GStreamer `audioplayers` channel, `desktop_audio_backend.dart` through `video_player`.
- `lib/src/storage/app_store.dart`: JSON state under `GIZLET_SAVE_DIR` and the cover cache.
- `lib/src/companion/phone_companion.dart`: phone search.
- `lib/src/ui/`: the screens; `input.dart` holds the button routing (`ButtonHandlers`) and focus helpers.
- `tool/ci.sh`, `.github/workflows/store-ci.yml`: the ARM64 package build and Store release.

## License

[MIT](LICENSE). Bundled fonts keep their own licenses; see [ASSETS.md](ASSETS.md).
