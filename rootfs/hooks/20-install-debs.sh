#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Hook 20: Install locally built Xiaomi Pad 8 Pro Debian Forky .deb packages and kernel.
set -euo pipefail

ROOTFS="${1:?Usage: 20-install-debs.sh <rootfs-dir> <debs-dir>}"
DEBS_DIR="${2:?Usage: 20-install-debs.sh <rootfs-dir> <debs-dir>}"

shopt -s nullglob
DEBS=("$DEBS_DIR"/*.deb)
if (( ${#DEBS[@]} == 0 )); then
    echo "ERROR: No .deb packages found in $DEBS_DIR. Run './build.sh kernel' and './build.sh debs' first." >&2
    exit 1
fi

mkdir -p "$ROOTFS/tmp/piano-debs"
cp -f "${DEBS[@]}" "$ROOTFS/tmp/piano-debs/"

chroot "$ROOTFS" /bin/bash -e <<'CHROOT_EOF'
export DEBIAN_FRONTEND=noninteractive
apt-get update
# Replace stock iio-sensor-proxy with piano-iio-sensor-proxy (which Provides: iio-sensor-proxy)
# and install all locally built Piano packages.
apt-get install -y --no-install-recommends --allow-downgrades \
    -o Dpkg::Options::="--force-confdef" \
    -o Dpkg::Options::="--force-confold" \
    -o Dpkg::Options::="--force-overwrite" \
    /tmp/piano-debs/*.deb iio-sensor-proxy-
rm -rf /tmp/piano-debs
CHROOT_EOF

echo "[20-install-debs] Installed ${#DEBS[@]} packages into rootfs."
