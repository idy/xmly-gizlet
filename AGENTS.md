# Ximalaya FM for Gizlet

This branch is an independent Rust and raylib implementation. See [README.md](README.md) for controls and supported audio sources. Keep the app ID and the legacy profile files intact. Use the native save namespace for new data.

Use `./scripts/dev.sh test` before committing. Build the handheld package with `./scripts/dev.sh package` on ARM64 Linux or in CI. Keep the Cargo lockfile and the Runtime 1 raylib ABI aligned. Use `gizlet-device-input` for all controls, `GIZLET_LANG` for the interface and `GIZLET_SAVE_DIR` for personal state. Keep network and playback work outside drawing. Test with a 640×480 framebuffer, a 1024×768 framebuffer and a wide window. Record art and font licenses in [ASSETS.md](ASSETS.md).

Follow [gizlet-dev](https://github.com/gizlet/skill/tree/a4b8e6a3474ff527400b2017a8354f121d9489f1/skills/gizlet-dev) for Store packaging. Push to a working branch during development. Main and matching version tags publish through the Store workflow.
