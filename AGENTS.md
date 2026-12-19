# Ximalaya FM (idy/xmly-gizlet)

Ximalaya FM (`dev.idy.xmly`) is a controller-first audiobook, crosstalk, and podcast player for Gizlet handhelds with background audio, QR sign-in, and phone-assisted LAN search. Setup, controls, and key files are in [README.md](README.md).

## Commands

Run these from the repository root. `./scripts/dev.sh test` must pass before each commit. Also run `./scripts/dev.sh package` on an ARM64 Linux host (or CI) after changing packaging inputs, assets, or `gizlet.toml`.

| Command | Does |
| --- | --- |
| `./scripts/dev.sh run` | Launches the native macOS or Linux desktop build with keyboard gamepad controls. |
| `./scripts/dev.sh build` | Builds the local macOS or Linux desktop application using the committed lockfile. |
| `./scripts/dev.sh test` | Runs `flutter pub get --enforce-lockfile`, `flutter analyze`, and `flutter test`. |
| `./scripts/dev.sh package` | Builds and verifies the ARM64 Gizlet OS `.gzl` package in `dist/` using `flutter_gizlet v0.4.1`. |

## Gizlet rules

- `gizlet.toml` describes the app (`id = "dev.idy.xmly"`, `background = ["audio"]`, target `aarch64-unknown-linux-gnu` `lite`). Keep `id`, declared targets, and `$GIZLET_SAVE_DIR` JSON formats compatible with released versions.
- Keep `pubspec.lock` compatible with Flutter **3.47.0** (Dart 3.13) used by `flutter_gizlet` in CI (keep `petitparser` constrained to `<7.2.0` so `--enforce-lockfile` succeeds on both Dart 3.13 and newer local SDKs).
- Every push to `main` publishes `<version>-dev.<run number>` to the Gizlet Store dev channel. Tagging `v<version>` on a commit in `main` publishes the stable release; after tagging, raise `version` in `gizlet.toml` to the next plain semver.
- Design every screen to work cleanly at 640×480, 1024×768, and resized desktop windows using `GizletInputScope` and `GizletButtonIntent` (`gizlet_device_input` on Gizlet OS; `DesktopGizletInput` on local desktop). Never bind Escape, Tab, F1–F12, or modifier keys as Gizlet buttons, and never read `GIZLET_SWAP_AB` in app code.
- Route screen buttons through `ButtonHandlers` (`lib/src/ui/input.dart`), never a bare `Actions`/`CallbackAction` for `GizletButtonIntent`: a handler returns `true` when it handled the press, so `GizletInputScope` does not also move focus or activate the focused card. Give each button one job per screen and return focus to where the user was when a screen closes.
- Regenerate the Store screenshots with real content (`tool/capture_data.dart`, then `flutter test --no-pub tool/capture_screenshots.dart`, as the README describes) when a captured screen changes.
- Enforce Mali-G31 handheld UI rules: no `BoxShadow` blurs, no `InkSplash` ripples (`NoSplash`), no `ClipRRect` over dynamic/network imagery, and keep decorative animations isolated in `RepaintBoundary` at <= 24 FPS.
- Keep all personal state and cookies under `GIZLET_SAVE_DIR` (never in the repository) and follow `GIZLET_LANG` for localized text.
- Record every bundled third-party asset and Store art source in [ASSETS.md](ASSETS.md).
- Keep `README.md` and this file current when commands, controls, structure, or rules change.

Started with [gizlet/skill](https://github.com/gizlet/skill) at `a4b8e6a3474ff527400b2017a8354f121d9489f1`. Use its migration guide to adopt newer conventions.
