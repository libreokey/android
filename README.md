# libreokey/android

Android Godot 4.4 client for LibreOkey powered by [`libreokey/core`](https://github.com/libreokey/core) via Rust GDExtension (`arm64-v8a`, `armeabi-v7a`).

## Project Layout

- `project.godot` — Godot 4.4 GL Compatibility mobile configuration (`canvas_items`, landscape viewport, `<50 MB` APK/AAB budget)
- `libreokey_core.gdextension` — GDExtension library mapping for Android (`arm64-v8a`, `armeabi-v7a`) and host editor preview
- `assets/branding/libreokey.svg` — Adaptive vector application icon
- `assets/i18n/translations.csv` — Turkish (`tr`, default) & English (`en`) translation table
- `theme/libreokey_theme.tres` — Eye-friendly deep matte slate & felt green theme
- `scripts/` — `ThemeManager` (palette, Okabe-Ito colorblind mode, `>=48dp` & safe-area helpers), `I18nManager` (TR+EN runtime switching), and `main.gd`
- `scenes/main.tscn` — Mobile shell scene with safe-area padding, touch controls, tile preview, and live `LibreOkeyBridge` diagnostics
- `rust/` — Rust GDExtension crate (`LibreOkeyBridge`) wrapping `libreokey-core`
- `tools/build_android_gdext.sh` — Cross-compile helper using `cargo-ndk` for `arm64-v8a` and `armeabi-v7a`

## Building & Verifying

### Host Rust GDExtension Checks

```bash
cd rust
cargo fmt --all -- --check
cargo clippy --all-targets -- -D warnings
cargo test
cargo build --release
```

### Android Native Binaries (`arm64-v8a` + `armeabi-v7a`)

```bash
cargo install cargo-ndk
rustup target add aarch64-linux-android armv7-linux-androideabi
./tools/build_android_gdext.sh release
```
