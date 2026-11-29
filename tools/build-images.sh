#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Build ext4 root image (PIANOROOT), convert root & ESP to Android sparse images,
# stage verified SunUEFI-Module.zip, and generate out/SHA256SUMS.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
ROOTFS_DIR="${ROOTFS_DIR:-$ROOT/build/rootfs}"
OUT_DIR="${OUT_DIR:-$ROOT/out}"

source "$ROOT/config/defaults.env"
HEADROOM_MIB="${PIANO_ROOT_HEADROOM_MIB:-1536}"

for tool in mke2fs img2simg sha256sum; do
    command -v "$tool" >/dev/null || { echo "ERROR: Missing required tool: $tool" >&2; exit 1; }
done

if [[ ! -d "$ROOTFS_DIR/usr" ]]; then
    echo "ERROR: Rootfs directory $ROOTFS_DIR does not exist. Run './build.sh rootfs' first." >&2
    exit 1
fi

mkdir -p "$OUT_DIR"

# 1. Build ESP if not already built
ESP_RAW="$OUT_DIR/esp.img"
if [[ ! -f "$ESP_RAW" ]]; then
    python3 "$ROOT/tools/build-esp.py" --rootfs "$ROOTFS_DIR" --output "$ESP_RAW"
fi

# 2. Build Root ext4 image (4096-byte block size, label PIANOROOT)
USED_MIB="$(du -sm "$ROOTFS_DIR" | awk '{print $1}')"
TOTAL_MIB=$(( ((USED_MIB + HEADROOM_MIB + 63) / 64) * 64 ))
ROOT_RAW="$OUT_DIR/root-debian-plasma-mobile.ext4.img"

echo "[images] Packing rootfs (${USED_MIB} MiB used -> ${TOTAL_MIB} MiB ext4 image)..."
rm -f "$ROOT_RAW"
truncate -s "${TOTAL_MIB}M" "$ROOT_RAW"
mke2fs -t ext4 -b 4096 -L PIANOROOT -d "$ROOTFS_DIR" -F "$ROOT_RAW"

# 3. Convert both to Android sparse images for SunUEFI WebUI & stock Fastboot
echo "[images] Converting to Android sparse images..."
img2simg -s "$ESP_RAW" "$OUT_DIR/esp.sparse.img"
img2simg -s "$ROOT_RAW" "$OUT_DIR/root-debian-plasma-mobile.sparse.img"
rm -f "$ESP_RAW" "$ROOT_RAW"

# 4. Stage verified SunUEFI-Module.zip from Project-SunUEFI release
python3 "$ROOT/tools/fetch-sunuefi-release.py"
cp -f "$ROOT/build/sunuefi/SunUEFI-Module.zip" "$OUT_DIR/SunUEFI-Module.zip"

# 5. Generate SHA256SUMS
(
    cd "$OUT_DIR"
    sha256sum SunUEFI-Module.zip esp.sparse.img root-debian-plasma-mobile.sparse.img > SHA256SUMS
)

echo "[images] Release artifacts ready in $OUT_DIR:"
cat "$OUT_DIR/SHA256SUMS"
