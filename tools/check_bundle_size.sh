#!/usr/bin/env bash
set -euo pipefail

# Enforce LibreOkey's strict <50 MB (52,428,800 bytes) mobile bundle size budget
# on exported Android APK and AAB artifacts.
#
# Usage:
#   ./tools/check_bundle_size.sh [--max-bytes 52428800] <artifact1> [artifact2 ...]

MAX_BYTES=52428800
FILES=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --max-bytes)
      if [[ $# -lt 2 ]]; then
        echo "error: --max-bytes requires a numeric argument" >&2
        exit 2
      fi
      MAX_BYTES="$2"
      shift 2
      ;;
    -h|--help)
      echo "Usage: $0 [--max-bytes 52428800] <artifact.apk|artifact.aab> [...]"
      exit 0
      ;;
    *)
      FILES+=("$1")
      shift
      ;;
  esac
done

if [[ ! "${MAX_BYTES}" =~ ^[0-9]+$ ]] || [[ "${MAX_BYTES}" -le 0 ]]; then
  echo "error: --max-bytes must be a positive integer (got '${MAX_BYTES}')" >&2
  exit 2
fi

if [[ ${#FILES[@]} -eq 0 ]]; then
  FILES=("dist/libreokey-android.apk" "dist/libreokey-android.aab")
fi

max_mib="$(awk "BEGIN { printf \"%.2f\", ${MAX_BYTES} / (1024 * 1024) }")"
echo "==> Checking Android bundle size budget (strictly < ${MAX_BYTES} bytes / ${max_mib} MiB):"

failed=0
for artifact in "${FILES[@]}"; do
  if [[ ! -f "${artifact}" ]]; then
    echo "  [FAIL] missing artifact: ${artifact}" >&2
    failed=1
    continue
  fi

  size_bytes="$(wc -c < "${artifact}")"
  if [[ "${size_bytes}" -le 0 ]]; then
    echo "  [FAIL] empty artifact: ${artifact}" >&2
    failed=1
    continue
  fi

  size_mib="$(awk "BEGIN { printf \"%.2f\", ${size_bytes} / (1024 * 1024) }")"
  pct="$(awk "BEGIN { printf \"%.1f\", (${size_bytes} * 100.0) / ${MAX_BYTES} }")"

  if [[ "${size_bytes}" -ge "${MAX_BYTES}" ]]; then
    echo "  [FAIL] ${artifact}: ${size_mib} MiB (${size_bytes} bytes, ${pct}% of budget) >= ${MAX_BYTES} bytes" >&2
    failed=1
  else
    echo "  [PASS] ${artifact}: ${size_mib} MiB (${size_bytes} bytes, ${pct}% of budget)"
  fi
done

if [[ "${failed}" -ne 0 ]]; then
  echo "error: one or more Android artifacts exceeded or failed the <50 MB size budget" >&2
  exit 1
fi

echo "==> All Android artifacts are strictly under the ${max_mib} MiB budget."
