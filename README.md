# libreokey/android

Android Godot 4.4 client for LibreOkey powered by [`libreokey/core`](https://github.com/libreokey/core) via Rust GDExtension (`arm64-v8a`, `armeabi-v7a`).

## Project Layout

- `project.godot` — Godot 4.4 GL Compatibility mobile configuration (`canvas_items`, landscape viewport, `<50 MB` APK/AAB budget)
- `libreokey_core.gdextension` — GDExtension library mapping for Android (`arm64-v8a`, `armeabi-v7a`) and host editor preview
- `assets/branding/libreokey.svg` — Adaptive vector application icon (CC0)
- `assets/portraits/portrait_01.svg` .. `portrait_08.svg` — Eight lightweight CC0 vector player portraits (`<3 KB` each)
- `assets/audio/*.ogg` — Eight procedurally synthesized CC0 Ogg Vorbis tactile SFX (`<150 KB` combined)
- `assets/CREDITS.md` — Asset attribution and CC0 1.0 licensing record
- `assets/i18n/translations.csv` — Turkish (`tr`, default) & English (`en`) translation table
- `theme/libreokey_theme.tres` — Eye-friendly deep matte slate & felt green theme
- `scripts/` — `ThemeManager`, `I18nManager`, `Haptics`, `AudioManager`, `PortraitCatalog`, `WinCelebration`, `GameTable`, `HotseatSetup`, `HotseatCurtain`, `TutorialMenu`, `TutorialPlayer`, and `main.gd`
- `scenes/` — Mobile scenes (`main.tscn`, `game_table.tscn`, `hotseat_setup.tscn`, `hotseat_curtain.tscn`, `tutorial_menu.tscn`, `tutorial_player.tscn`, `win_celebration.tscn`) with safe-area padding and `>=48dp` touch targets
- `rust/` — Rust GDExtension crate (`LibreOkeyBridge`) wrapping `libreokey-core`
- `packaging/android/export_presets.cfg.template` — Godot 4.4 Android APK + AAB export template (`arm64-v8a`, `armeabi-v7a`)
- `tools/` — `build_android_gdext.sh`, `render_export_presets.sh`, `check_bundle_size.sh`, `verify_project.py`
- `.github/workflows/` — `ci.yml` (Rust + project checks) & `release-android.yml` (automated APK + AAB export with `<50 MB` enforcement)

## Building & Verifying

### Host Rust GDExtension & Project Checks

```bash
cd rust
cargo fmt --all -- --check
cargo clippy --all-targets -- -D warnings
cargo test
cargo build --release
cd ..
python3 tools/verify_project.py
bash -n tools/*.sh
```

### Android Native Binaries (`arm64-v8a` + `armeabi-v7a`)

```bash
cargo install cargo-ndk
rustup target add aarch64-linux-android armv7-linux-androideabi
./tools/build_android_gdext.sh --release
```

### Automated APK & AAB Release Pipeline

Push a `v*` tag or run the `Release Android (APK & AAB)` workflow via `workflow_dispatch`.
Optional GitHub Actions secrets for release signing (falls back to debug signing when unset):

- `ANDROID_KEYSTORE_BASE64` — Base64-encoded JKS/PKCS12 release keystore
- `ANDROID_KEYSTORE_USER` — Keystore key alias
- `ANDROID_KEYSTORE_PASSWORD` — Keystore password

## License

- **Source code:** Licensed under the **GNU General Public License v3.0 or later** (`GPL-3.0-or-later`). See [`LICENSE`](LICENSE) for the full license text.
- **Visual & audio assets:** Dedicated to the public domain under **CC0 1.0 Universal** (`CC0-1.0`). See [`assets/CREDITS.md`](assets/CREDITS.md) for asset attribution details.
- **Trademarks:** The "LibreOkey" name and branding are not covered by the code license.
