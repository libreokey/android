#!/usr/bin/env bash
set -euo pipefail

# Render Godot 4.4 export_presets.cfg from packaging/android/export_presets.cfg.template.
# Supports release keystore signing via environment variables with automatic debug fallback.
#
# Environment variables:
#   ANDROID_VERSION_CODE       Integer Android versionCode (default: 1)
#   ANDROID_VERSION_NAME       String Android versionName (default: 0.1.0)
#   ANDROID_KEYSTORE_PATH      Path to release keystore (optional; triggers release signing)
#   ANDROID_KEYSTORE_USER      Release keystore alias (optional)
#   ANDROID_KEYSTORE_PASSWORD  Release keystore password (optional)
#   ANDROID_DEBUG_KEYSTORE_PATH Path to debug keystore (default: /tmp/libreokey-debug.keystore)

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
TEMPLATE_PATH="${PROJECT_ROOT}/packaging/android/export_presets.cfg.template"
OUTPUT_PATH="${1:-${PROJECT_ROOT}/export_presets.cfg}"

if [[ ! -f "${TEMPLATE_PATH}" ]]; then
  echo "error: export presets template missing at ${TEMPLATE_PATH}" >&2
  exit 1
fi

VERSION_CODE="${ANDROID_VERSION_CODE:-1}"
VERSION_NAME="${ANDROID_VERSION_NAME:-0.1.0}"
RELEASE_KEYSTORE_PATH="${ANDROID_KEYSTORE_PATH:-}"
RELEASE_KEYSTORE_USER="${ANDROID_KEYSTORE_USER:-}"
RELEASE_KEYSTORE_PASSWORD="${ANDROID_KEYSTORE_PASSWORD:-}"
DEBUG_KEYSTORE_PATH="${ANDROID_DEBUG_KEYSTORE_PATH:-/tmp/libreokey-debug.keystore}"

if [[ ! "${VERSION_CODE}" =~ ^[0-9]+$ ]] || [[ "${VERSION_CODE}" -le 0 ]]; then
  echo "error: ANDROID_VERSION_CODE must be a positive integer (got '${VERSION_CODE}')" >&2
  exit 1
fi

python3 - "${TEMPLATE_PATH}" "${OUTPUT_PATH}" \
  "${VERSION_CODE}" "${VERSION_NAME}" \
  "${RELEASE_KEYSTORE_PATH}" "${RELEASE_KEYSTORE_USER}" "${RELEASE_KEYSTORE_PASSWORD}" \
  "${DEBUG_KEYSTORE_PATH}" <<'PY'
import pathlib
import sys

template_path = pathlib.Path(sys.argv[1])
output_path = pathlib.Path(sys.argv[2])
version_code, version_name, ks_path, ks_user, ks_pass, dbg_path = sys.argv[3:9]

def gd_escape(val: str) -> str:
    return val.replace("\\", "\\\\").replace('"', '\\"')

content = template_path.read_text(encoding="utf-8")
replacements = {
    "__ANDROID_VERSION_CODE__": version_code,
    "__ANDROID_VERSION_NAME__": gd_escape(version_name),
    "__ANDROID_KEYSTORE_PATH__": gd_escape(ks_path),
    "__ANDROID_KEYSTORE_USER__": gd_escape(ks_user),
    "__ANDROID_KEYSTORE_PASSWORD__": gd_escape(ks_pass),
    "__ANDROID_DEBUG_KEYSTORE_PATH__": gd_escape(dbg_path),
}
for token, value in replacements.items():
    content = content.replace(token, value)

output_path.write_text(content, encoding="utf-8")
PY

if [[ -n "${RELEASE_KEYSTORE_PATH}" && -n "${RELEASE_KEYSTORE_USER}" && -n "${RELEASE_KEYSTORE_PASSWORD}" ]]; then
  echo "==> Rendered ${OUTPUT_PATH} (version=${VERSION_NAME} code=${VERSION_CODE}, mode=release-signed)"
else
  echo "==> Rendered ${OUTPUT_PATH} (version=${VERSION_NAME} code=${VERSION_CODE}, mode=debug-fallback)"
fi
