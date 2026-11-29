#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Pre-commit / CI guard: ensure no private per-unit files, keys, or secrets are tracked by Git.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

FORBIDDEN_PATTERNS=(
    '^private/'
    '^build/'
    '^out/'
    '(^|/)thp-calibration\.json$'
    '(^|/)bluetooth-address$'
    '(^|/)wlan-address$'
    '(^|/)sensor-registry\.tar$'
    '(^|/)boot-signing\.pem$'
    '(^|/)boot-profile\.json$'
    '(^|/)boot-partitions\.json$'
    '(^|/)gfpia\.(mdt|elf|b0[0-9])$'
    '(^|/)piano-goodix-.*\.bin$'
    '(^|/)(request|payload)-[0-9].*\.bin$'
    '(^|/)lun0-(head|tail)\.bin$'
    '(^|/)build\.env$'
    '\.pem$'
    '\.key$'
)

TRACKED="$(git ls-files)"
LEAKS=0

for pat in "${FORBIDDEN_PATTERNS[@]}"; do
    if matches="$(printf '%s\n' "$TRACKED" | grep -E "$pat" || true)" && [[ -n "$matches" ]]; then
        echo "ERROR: Forbidden private file(s) tracked by git matching '$pat':" >&2
        echo "$matches" >&2
        LEAKS=1
    fi
done

if (( LEAKS != 0 )); then
    exit 1
fi

echo "[leak-check] OK: zero private per-unit files or keys tracked in git."
