#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Resolve private per-unit directory from local path or ephemeral clone of a private Git repository.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
PRIV_LOCAL="${PIANO_PRIVATE_DIR:-$ROOT/private}"
PRIV_CLONE="$ROOT/build/private"
GENERIC="${PIANO_GENERIC_MODE:-false}"

if [[ "$GENERIC" == "true" ]]; then
    echo ""
    exit 0
fi

# Option 1: Clone from PIANO_PRIVATE_REPO into build/private (used by GitHub Actions)
if [[ -n "${PIANO_PRIVATE_REPO:-}" ]]; then
    rm -rf "$PRIV_CLONE"
    mkdir -p "$(dirname "$PRIV_CLONE")"
    REPO_URL="$PIANO_PRIVATE_REPO"
    if [[ -n "${PIANO_PRIVATE_TOKEN:-}" && "$REPO_URL" =~ ^https://github\.com/ ]]; then
        AUTH_URL="${REPO_URL/https:\/\/github.com\//https://x-access-token:${PIANO_PRIVATE_TOKEN}@github.com/}"
        git clone --depth 1 --quiet "$AUTH_URL" "$PRIV_CLONE"
    else
        git clone --depth 1 --quiet "$REPO_URL" "$PRIV_CLONE"
    fi
    rm -rf "$PRIV_CLONE/.git"
    echo "$PRIV_CLONE"
    exit 0
fi

# Option 2: Use local private/ directory
if [[ -d "$PRIV_LOCAL" ]]; then
    echo "$PRIV_LOCAL"
    exit 0
fi

echo ""
