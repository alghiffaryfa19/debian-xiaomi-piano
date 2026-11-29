#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Extract all per-unit private files from a rooted Xiaomi Pad 8 Pro (Android) over ADB
# directly into the private/ directory layout.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
SERIAL=""
OUT_DIR="$ROOT/private"
WITH_GPT="false"

while [[ $# -gt 0 ]]; do
    case "$1" in
        -s|--serial) SERIAL="$2"; shift 2 ;;
        -o|--output) OUT_DIR="$2"; shift 2 ;;
        --with-gpt)  WITH_GPT="true"; shift ;;
        -h|--help)
            echo "Usage: $0 [--serial <ADB_SERIAL>] [--output <private-dir>] [--with-gpt]"
            exit 0
            ;;
        *) echo "Unknown option: $1" >&2; exit 1 ;;
    esac
done

ADB=(adb)
[[ -n "$SERIAL" ]] && ADB+=( -s "$SERIAL" )

for tool in adb python3 dd sha256sum tar; do
    command -v "$tool" >/dev/null || { echo "ERROR: Missing host tool: $tool" >&2; exit 1; }
done

# Ensure reference repos are fetched so we can run extract-thp-calibration.py,
# stage-sensor-registry.py, and goodix-gfpia-gen.py
MAINLINE_DIR="$ROOT/build/sources/xiaomipad-8pro-mainline"
FP_REPO_DIR="$ROOT/build/sources/xiaomi-piano-libfprint-gfpia"
if [[ ! -d "$MAINLINE_DIR" || ! -d "$FP_REPO_DIR" ]]; then
    python3 "$ROOT/tools/fetch-sources.py" --only mainline_ref
    python3 "$ROOT/tools/fetch-sources.py" --only fingerprint
fi

DEV="$("${ADB[@]}" shell getprop ro.product.device | tr -d '\r')"
if [[ "$DEV" != "piano" ]]; then
    echo "ERROR: Expected device 'piano', got '$DEV'" >&2
    exit 1
fi
if ! "${ADB[@]}" shell su -c id 2>/dev/null | grep -q "uid=0"; then
    echo "ERROR: Root (su) is not accessible from ADB shell (uid 2000)." >&2
    echo "If you use KernelSU / SukiSU / APatch:" >&2
    echo "  1. Open the KernelSU app on your tablet" >&2
    echo "  2. Go to the 'Superuser' tab" >&2
    echo "  3. Find 'Shell' (com.android.shell) and enable Superuser access" >&2
    echo "  4. Re-run this script" >&2
    exit 1
fi

mkdir -p "$OUT_DIR/device" "$OUT_DIR/fingerprint/piano-fp" "$OUT_DIR/partitions"
WORK="$(mktemp -d)"
trap 'chmod -R u+w "$WORK" 2>/dev/null || true; rm -rf "$WORK"' EXIT

echo "[1/5] Extracting touch calibration (thp-calibration.json)..."
INI_NAME="$("${ADB[@]}" shell su -c 'dmesg | grep -oE "piano_nova_(csot|boe)_thp_config\.ini" | head -n 1' | tr -d '\r')"
if [[ -z "$INI_NAME" ]]; then
    INI_NAME="piano_nova_csot_thp_config.ini"
    echo "  (dmesg had no config_file_name; defaulting to $INI_NAME)"
fi
INI_PATH="$("${ADB[@]}" shell su -c "find /odm -name '$INI_NAME' | head -n 1" | tr -d '\r')"
"${ADB[@]}" exec-out su -c "cat '$INI_PATH'" > "$WORK/thp.ini"
python3 "$MAINLINE_DIR/tools/extract-thp-calibration.py" \
    --input "$WORK/thp.ini" \
    --output "$OUT_DIR/device/thp-calibration.json"

echo "[2/5] Extracting Bluetooth & Wi-Fi factory MAC addresses..."
"${ADB[@]}" shell settings get secure bluetooth_address | tr -d '\r' > "$OUT_DIR/device/bluetooth-address"
"${ADB[@]}" exec-out su -c 'cat /vendor/firmware/wlan/qca_cld/peach_v2/wlan_mac.bin' \
    | sed -n 's/^wlan0=\(..\)\(..\)\(..\)\(..\)\(..\)\(..\).*/\1:\2:\3:\4:\5:\6/p' \
    > "$OUT_DIR/device/wlan-address"

echo "[3/5] Extracting factory sensor registry (sensor-registry.tar)..."
mkdir -p "$WORK/persist-sensors"
"${ADB[@]}" exec-out su -c 'tar -C /mnt/vendor/persist/sensors -cf - registry' \
    | tar -C "$WORK/persist-sensors" -xf -
python3 "$MAINLINE_DIR/tools/stage-sensor-registry.py" \
    --registry "$WORK/persist-sensors/registry" \
    --output "$WORK/private-sensor-payload"
tar -C "$WORK/private-sensor-payload" -cf "$OUT_DIR/device/sensor-registry.tar" usr

echo "[4/5] Extracting Goodix gfpia TA and generating 20 initialisation payloads..."
FP_MNT="$("${ADB[@]}" shell su -c "find /vendor/firmware_mnt -name 'gfpia.mdt' | head -n 1" | tr -d '\r')"
FP_BASE_DIR="$(dirname "$FP_MNT")"
for ext in mdt b00 b01 b02 b03 b04 b05 b06 b07 b08; do
    "${ADB[@]}" exec-out su -c "cat '$FP_BASE_DIR/gfpia.$ext'" > "$OUT_DIR/fingerprint/piano-fp/gfpia.$ext"
done
"${ADB[@]}" exec-out su -c 'cat /odm/lib64/libgf_hal.so' > "$WORK/libgf_hal.so"
dd if="$WORK/libgf_hal.so" of="$WORK/piano-goodix-cap-s-2.bin" \
    iflag=skip_bytes,count_bytes skip=$((0x39c3e0)) count=$((0x4b540)) status=none
dd if="$WORK/libgf_hal.so" of="$WORK/piano-goodix-mistouch.bin" \
    iflag=skip_bytes,count_bytes skip=$((0x094da0)) count=$((0x48c88)) status=none
python3 "$FP_REPO_DIR/qcomtee/goodix-gfpia-gen.py" piano-active-group \
    --cap-s-model "$WORK/piano-goodix-cap-s-2.bin" \
    --mistouch-model "$WORK/piano-goodix-mistouch.bin" \
    --output-dir "$WORK/fp-gen"
(cd "$WORK/fp-gen" && sha256sum -c SHA256SUMS)
cp "$WORK/fp-gen"/*.bin "$OUT_DIR/fingerprint/piano-fp/"

if [[ "$WITH_GPT" == "true" ]]; then
    echo "[5/5] Backing up LUN 0 primary and backup GPT..."
    U_DEV="$("${ADB[@]}" shell su -c 'readlink -f /dev/block/by-name/userdata' | tr -d '\r')"
    LUN0="/dev/block/$(basename "$U_DEV" | sed 's/[0-9]*$//')"
    LUN0_NAME="$(basename "$LUN0")"
    SECTORS="$("${ADB[@]}" shell su -c "cat /sys/class/block/$LUN0_NAME/size" | tr -d '\r')"
    BLOCKS=$((SECTORS / 8))
    "${ADB[@]}" exec-out su -c "dd if=$LUN0 bs=4096 count=34 2>/dev/null" > "$OUT_DIR/partitions/lun0-head.bin"
    "${ADB[@]}" exec-out su -c "dd if=$LUN0 bs=4096 skip=$((BLOCKS - 34)) 2>/dev/null" > "$OUT_DIR/partitions/lun0-tail.bin"
    echo "LUN0_BLOCKS=$BLOCKS" > "$OUT_DIR/partitions/lun0-blocks.env"
fi

if [[ ! -f "$OUT_DIR/build.env" ]]; then
    cp "$ROOT/private.example/build.env.example" "$OUT_DIR/build.env"
fi

echo "Done! All per-unit private files extracted to: $OUT_DIR"
