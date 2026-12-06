#!/usr/bin/env bash
set -euo pipefail

# Build libreokey/core Rust GDExtension for Android ABIs (arm64-v8a, armeabi-v7a)
# and install stripped shared libraries into bin/android/<abi>/.
#
# Usage:
#   ./tools/build_android_gdext.sh [--release|release|--debug|debug]

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
RUST_DIR="${PROJECT_ROOT}/rust"
OUT_DIR="${PROJECT_ROOT}/bin/android"
RAW_PROFILE="${1:-release}"
PROFILE="${RAW_PROFILE#--}"
LIB_FILENAME="liblibreokey_android_gdext.so"
ABIS=("arm64-v8a" "armeabi-v7a")

if [[ "${PROFILE}" != "release" && "${PROFILE}" != "debug" ]]; then
  echo "error: profile must be 'release'/'--release' or 'debug'/'--debug' (got '${RAW_PROFILE}')" >&2
  exit 1
fi

if ! command -v cargo >/dev/null 2>&1; then
  echo "error: 'cargo' not found in PATH. Install Rust via https://rustup.rs" >&2
  exit 1
fi

if ! cargo ndk --version >/dev/null 2>&1; then
  cat >&2 <<'EOF'
error: 'cargo-ndk' is not installed.
Install prerequisites:
  cargo install cargo-ndk
  rustup target add aarch64-linux-android armv7-linux-androideabi
EOF
  exit 1
fi

NDK_ROOT="${ANDROID_NDK_HOME:-${NDK_HOME:-}}"
if [[ -z "${NDK_ROOT}" ]]; then
  echo "warn: ANDROID_NDK_HOME is unset; relying on cargo-ndk auto-detection" >&2
fi

resolve_llvm_strip() {
  if command -v llvm-strip >/dev/null 2>&1; then
    command -v llvm-strip
    return 0
  fi
  if [[ -n "${NDK_ROOT}" ]]; then
    local candidate
    for candidate in "${NDK_ROOT}"/toolchains/llvm/prebuilt/*/bin/llvm-strip; do
      if [[ -x "${candidate}" ]]; then
        printf '%s\n' "${candidate}"
        return 0
      fi
    done
  fi
  return 1
}

mkdir -p "${OUT_DIR}/arm64-v8a" "${OUT_DIR}/armeabi-v7a"

CARGO_ARGS=(
  ndk
  -t arm64-v8a
  -t armeabi-v7a
  --platform 24
  -o "${OUT_DIR}"
  build
  --manifest-path "${RUST_DIR}/Cargo.toml"
)

if [[ "${PROFILE}" == "release" ]]; then
  CARGO_ARGS+=(--release)
fi

echo "==> Building Android GDExtension (${PROFILE}) for: ${ABIS[*]}"
cargo "${CARGO_ARGS[@]}"

STRIP_BIN=""
if [[ "${PROFILE}" == "release" ]]; then
  STRIP_BIN="$(resolve_llvm_strip || true)"
fi

echo "==> Installed Android GDExtension binaries:"
total_bytes=0
for abi in "${ABIS[@]}"; do
  so_path="${OUT_DIR}/${abi}/${LIB_FILENAME}"
  if [[ ! -f "${so_path}" ]]; then
    echo "error: expected binary missing at ${so_path}" >&2
    exit 1
  fi
  if [[ -n "${STRIP_BIN}" ]]; then
    "${STRIP_BIN}" --strip-unneeded "${so_path}" || true
  fi
  bytes="$(wc -c < "${so_path}")"
  total_bytes=$((total_bytes + bytes))
  human_size="$(du -h "${so_path}" | awk '{print $1}')"
  printf "  - %-12s %s (%s bytes)\n" "${abi}" "${human_size}" "${bytes}"
done

total_mb="$(awk "BEGIN { printf \"%.2f\", ${total_bytes} / (1024 * 1024) }")"
echo "==> Combined native GDExtension payload: ${total_mb} MiB (budget target: <50 MB APK/AAB)"
