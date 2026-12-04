#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Hook 25: Optionally build and install Droidloom Android runtime (+ LiteGapps) into rootfs.
set -euo pipefail

ROOTFS="${1:?Usage: 25-install-droidloom.sh <rootfs-dir>}"
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"

ENABLE_DROIDLOOM="${PIANO_ENABLE_DROIDLOOM:-false}"
ENABLE_GAPPS="${PIANO_ENABLE_DROIDLOOM_GAPPS:-true}"

if [[ "$ENABLE_DROIDLOOM" != "true" ]]; then
    echo "[25-install-droidloom] Droidloom disabled (PIANO_ENABLE_DROIDLOOM=$ENABLE_DROIDLOOM); skipping."
    exit 0
fi

DL_SCRIPT="$ROOT/tools/build-droidloom-debs.sh"
DL_CACHE="${DROIDLOOM_CACHE_DIR:-$ROOT/build/pkg-work/droidloom-cache}"
DL_DEBS="${DROIDLOOM_DEB_DIR:-$ROOT/build/droidloom-debs}"
mkdir -p "$DL_CACHE" "$DL_DEBS"

export DROIDLOOM_CACHE_DIR="$DL_CACHE"
export DROIDLOOM_DEB_DIR="$DL_DEBS"

shopt -s nullglob
base_debs=("$DL_DEBS"/droidloom-base_*.deb)
image_debs=("$DL_DEBS"/droidloom-image_*.deb)
runtime_debs=("$DL_DEBS"/droidloom-runtime_*.deb)
if (( ${#base_debs[@]} == 0 || ${#image_debs[@]} == 0 || ${#runtime_debs[@]} == 0 )); then
    echo "[25-install-droidloom] Building Droidloom Debian packages..."
    "$DL_SCRIPT" --no-gapps
fi

mkdir -p "$ROOTFS/tmp/droidloom-debs"
cp -f "$DL_DEBS"/droidloom-base_*.deb \
      "$DL_DEBS"/droidloom-image_*.deb \
      "$DL_DEBS"/droidloom-runtime_*.deb \
      "$ROOTFS/tmp/droidloom-debs/"

echo "[25-install-droidloom] Installing droidloom-base, droidloom-image, droidloom-runtime..."
chroot "$ROOTFS" /bin/bash -e <<'CHROOT_EOF'
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends \
    -o Dpkg::Options::="--force-confdef" \
    -o Dpkg::Options::="--force-confold" \
    /tmp/droidloom-debs/*.deb || apt-get -f install -y
rm -rf /tmp/droidloom-debs
CHROOT_EOF

if [[ "$ENABLE_GAPPS" == "true" ]]; then
    gapps_debs=("$DL_DEBS"/droidloom-gapps_*.deb)
    if (( ${#gapps_debs[@]} == 0 )); then
        echo "[25-install-droidloom] Building droidloom-gapps (LiteGapps) inside chroot..."
        "$DL_SCRIPT" --gapps-only --chroot "$ROOTFS"
    fi

    mkdir -p "$ROOTFS/tmp/droidloom-gapps"
    cp -f "$DL_DEBS"/droidloom-gapps_*.deb "$ROOTFS/tmp/droidloom-gapps/"
    chroot "$ROOTFS" /bin/bash -e <<'CHROOT_EOF'
export DEBIAN_FRONTEND=noninteractive
apt-get install -y --no-install-recommends \
    -o Dpkg::Options::="--force-confdef" \
    -o Dpkg::Options::="--force-confold" \
    /tmp/droidloom-gapps/*.deb || apt-get -f install -y
rm -rf /tmp/droidloom-gapps
CHROOT_EOF
fi

# Ensure root ownership (0:0) and non-writable group/other permissions (0755 / go-w)
# on system ancestor directories and Droidloom paths (required by droidloom-supervisor).
chown 0:0 "$ROOTFS" "$ROOTFS/etc" "$ROOTFS/usr" "$ROOTFS/usr/bin" "$ROOTFS/usr/lib" "$ROOTFS/usr/local" "$ROOTFS/usr/share"
chmod 0755 "$ROOTFS" "$ROOTFS/etc" "$ROOTFS/usr" "$ROOTFS/usr/bin" "$ROOTFS/usr/lib" "$ROOTFS/usr/local" "$ROOTFS/usr/share"
for dl_dir in \
    "$ROOTFS/usr/lib/droidloom" \
    "$ROOTFS/usr/share/droidloom" \
    "$ROOTFS/usr/share/licenses/droidloom-runtime" \
    "$ROOTFS/usr/share/licenses/droidloom-image" \
    "$ROOTFS/usr/share/licenses/droidloom-base" \
    "$ROOTFS/usr/share/licenses/droidloom-gapps" \
    "$ROOTFS/usr/share/doc/droidloom" \
    "$ROOTFS/etc/droidloom"; do
    if [[ -e "$dl_dir" ]]; then
        chown -R 0:0 "$dl_dir"
        chmod -R go-w "$dl_dir"
    fi
done
chown 0:0 "$ROOTFS"/usr/bin/droidloom* 2>/dev/null || true
chmod 0755 "$ROOTFS"/usr/bin/droidloom* 2>/dev/null || true

echo "[25-install-droidloom] Droidloom installed successfully (GApps: $ENABLE_GAPPS)."
