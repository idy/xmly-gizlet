# Ximalaya Pocket · 喜马拉雅随身听

A native, controller-first player for the public Ximalaya podcast catalog on Gizlet OS. This independent Rust implementation uses raylib 6, Gizlet Sans and the system GStreamer stack. It keeps the application ID `dev.idy.xmly`. The `native-audio` branch produces preview builds only.

![Record shelf, player, episode list and number dial](store/preview.png)

## Start listening

Turn the record rack with Left and Right. Press **A** to play or resume. **Down** opens the episode list. In the list, press **Right** to dial an episode number. Select the digit with Left or Right and change it with Up or Down. **A** positions the list at that number. Press **A** again to start listening. **Left** in the list takes you back to your place.

When you play a show, the two reels turn with the playback clock. The amount of tape moves from one reel to the other. **Select** opens the sleep timer. Choose the end of this episode or 10, 20, 30 or 60 minutes. The FN menu on devices with media session support can keep the audio playing in the background.

## Sources and limits

The nine initial shows link to public RSS feeds hosted by Ximalaya. Directory search uses the [iTunes Search API](https://developer.apple.com/library/archive/documentation/AudioVideo/Conceptual/iTuneSearchAPI/) in the Chinese storefront and keeps only Ximalaya feeds. A number opens the corresponding public album feed. The app plays published RSS audio enclosures. The contents, order and length of a feed may differ from the official app. The dial counts episodes available in the feed, starting with the oldest dated episode. A feed can disappear or offer only a subset of the show.

No Ximalaya account, cloud library, VIP access, paid audio or offline audio download is included. Select on an album or unavailable feed displays a QR code pointing to the original page on your phone. The web player on gizlet.io restricts external network access, and the app requires native GStreamer and a device media session. Only the ARM64 handheld is a package target.

## Controls

The handheld and desktop read `gizlet-device-input`. Gizlet OS applies the A/B swap. No mouse is required. Desktop keys below are the defaults.

| Button | Keyboard | Action |
| --- | --- | --- |
| D-pad | Arrows or WASD | Flip sleeves, choose an item or digit. In the player seek −15 / +30 seconds, Up opens the queue and Down returns to the rack |
| A | Space, Enter, K | Play, pause, resume, confirm or retry |
| B | Backspace, J | Back, library from the rack, backspace in search |
| X | I | Search on the rack, reverse the list, clear search or cycle playback rates from 0.75× to 2× |
| Y | U | Save a show, play a search result, open the queue or enter text on a phone |
| L1 / R1 | Q / E | Previous / next record, page or episode. Choose keyboard or suggestions when searching |
| L2 / R2 | Z / C | Move 70 rows in a long list |
| Start | P | Player, queue or submit search |
| Select | O | Sleep timer or link to the original album |

Search offers local pinyin suggestions for a small list of topics, recent searches and saved show names. Try `sgyy` for 三国演义. Use R1 to choose a suggestion, or Y for arbitrary Chinese text. The latter opens a single-use HTTP input page on a private IPv4 network. Use a trusted Wi-Fi network. Anyone who can read the QR link can send one search during its two-minute lifetime. Returning from the screen ends the session. The phone has no controls for playback, history or accounts.

The app sends approved search terms to the directory and requests public feeds, audio and artwork directly from their respective hosts. No intermediary server is needed. Covers are cached locally. Every profile has its own `native-v1` directory in `GIZLET_SAVE_DIR` (desktop fallback under `$XDG_DATA_HOME/dev.idy.xmly` or `~/.local/share/dev.idy.xmly`). Existing profiles, cookies and legacy save files are left untouched. The new player starts a fresh history. Bookmarks follow episode identifiers as feeds change. The last 40 shows and 5,000 episode positions are kept. `GIZLET_LANG` selects Chinese or English.

## Build and test

Use stable Rust with rustfmt and Clippy, CMake, Clang, pkg-config, and GStreamer with base, good and AAC decoding plugins. macOS development uses the command line tools and Homebrew `cmake pkg-config gstreamer`. The Linux CI workflow lists the Ubuntu development headers and plugins for offline tests. Install `gstreamer1.0-libav` for desktop AAC playback on Ubuntu. Add `GIZLET_FONT_DIR` pointing at the Runtime 1 fonts to preview the device typography.

| Command | Result |
| --- | --- |
| `./scripts/dev.sh run` | Open a resizable native desktop window |
| `./scripts/dev.sh build` | Build the release executable with the locked dependencies |
| `./scripts/dev.sh test` | Check formatting, run Clippy, run offline tests including real WAV playback through a synchronized silent sink |
| `./scripts/dev.sh run --check-audio` | Opt in to real network playback, seek and rate checks for the nine initial shows, with silent output |
| `./scripts/dev.sh run --capture OUTPUT` | Render Chinese or English previews using real public feeds, artwork and a silent pipeline. Use a separate `GIZLET_SAVE_DIR` for capture caches |
| `./scripts/dev.sh package` | Build the ARM64 Linux executable and verify the `.gzl` in `dist/` |

Packaging needs Python 3.11+ (`PYTHON` can select it), curl and squashfs-tools. The SDK script reads the published Gizlet OS v0.28.0 Runtime 1 image and checks its SHA-256 against the [release manifest](https://github.com/gizlet/os/releases/tag/v0.28.0). Set `GIZLET_RUNTIME_IMAGE` to reuse that exact image offline. For a native ARM64 Linux build, install the distribution's GStreamer and GLib development packages plus the EGL, GLES, DRM and GBM runtime libraries. Only raylib is linked from the target image on that host. CI also resolves the resulting executable with the Runtime 1 loader. Cross builds on a Mac or x86 Linux host use the image's ARM64 libraries, Zig, cargo-zigbuild and the Rust `aarch64-unknown-linux-gnu` target. Use a recent Runtime 1 with Gizlet Sans, `libraylib.so.600` and GStreamer. Without the optional `scaletempo` plugin, non-default speeds may change voice pitch.

## Project layout

`src/app.rs` owns navigation and focus. `src/ui/` draws the shelf, tape, menus and number dial. `src/catalog.rs` reads directory responses and RSS on workers. `src/audio.rs` owns the GStreamer pipeline. `src/player.rs` manages queue order, transport and timers. `src/media.rs` maps the moving 200-item system queue. `src/profile.rs` writes snapshots atomically. `src/search.rs` and `src/phone.rs` handle input.

Branch builds are available as GitHub Actions artifacts. The Store job runs only on `main` or a release tag. A stable tag must match the plain version in `gizlet.toml` and refer to a commit on `main`.

Released under the [MIT License](LICENSE). See [ASSETS.md](ASSETS.md) for credits.
