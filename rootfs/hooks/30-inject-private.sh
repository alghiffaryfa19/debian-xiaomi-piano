#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Hook 30: Inject private per-unit files (THP calibration, BT/WLAN MACs, sensor registry,
# Goodix gfpia fingerprint TA & payloads) into the rootfs.
set -euo pipefail

ROOTFS="${1:?Usage: 30-inject-private.sh <rootfs-dir> <private-dir>}"
PRIV_DIR="${2:-}"
PIANO_GENERIC_MODE="${PIANO_GENERIC_MODE:-false}"

mkdir -p "$ROOTFS/etc/piano"

HAS_THP="false"
HAS_BT="false"
HAS_WLAN="false"
HAS_SENSORS="false"
HAS_FP="false"

validate_mac() {
    local file="$1"
    local mac
    mac="$(tr -d '[:space:]' < "$file")"
    [[ "$mac" =~ ^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$ ]]
}

if [[ -n "$PRIV_DIR" && -d "$PRIV_DIR" ]]; then
    # 1. Touch calibration
    if [[ -f "$PRIV_DIR/device/thp-calibration.json" ]]; then
        install -m 600 -o 0 -g 0 "$PRIV_DIR/device/thp-calibration.json" "$ROOTFS/etc/piano/thp-calibration.json"
        HAS_THP="true"
    fi

    # 2. Bluetooth address
    if [[ -f "$PRIV_DIR/device/bluetooth-address" ]]; then
        if ! validate_mac "$PRIV_DIR/device/bluetooth-address"; then
            echo "ERROR: Invalid MAC format in $PRIV_DIR/device/bluetooth-address" >&2
            exit 1
        fi
        install -m 600 -o 0 -g 0 "$PRIV_DIR/device/bluetooth-address" "$ROOTFS/etc/piano/bluetooth-address"
        HAS_BT="true"
    fi

    # 3. Wi-Fi address
    if [[ -f "$PRIV_DIR/device/wlan-address" ]]; then
        if ! validate_mac "$PRIV_DIR/device/wlan-address"; then
            echo "ERROR: Invalid MAC format in $PRIV_DIR/device/wlan-address" >&2
            exit 1
        fi
        install -m 600 -o 0 -g 0 "$PRIV_DIR/device/wlan-address" "$ROOTFS/etc/piano/wlan-address"
        HAS_WLAN="true"
    fi

    # 4. Private sensor registry
    if [[ -f "$PRIV_DIR/device/sensor-registry.tar" ]]; then
        tar --no-same-owner --no-same-permissions -xf "$PRIV_DIR/device/sensor-registry.tar" -C "$ROOTFS"
        if [[ -d "$ROOTFS/usr/share/piano/sensors/registry-private" ]]; then
            chown -R 0:0 "$ROOTFS/usr/share/piano/sensors/registry-private"
            HAS_SENSORS="true"
        fi
    fi

    # 5. Fingerprint firmware (30 Goodix TA & payload files)
    FP_SRC="$PRIV_DIR/fingerprint/piano-fp"
    if [[ -d "$FP_SRC" ]]; then
        shopt -s nullglob
        FP_FILES=("$FP_SRC"/gfpia.mdt "$FP_SRC"/gfpia.b0* "$FP_SRC"/request-*.bin "$FP_SRC"/payload-*.bin)
        if (( ${#FP_FILES[@]} > 0 )); then
            if (( ${#FP_FILES[@]} != 30 )); then
                echo "ERROR: Expected exactly 30 fingerprint files in $FP_SRC, found ${#FP_FILES[@]}" >&2
                exit 1
            fi
            FP_DST="$ROOTFS/usr/lib/firmware/qcom/sm8750/xiaomi/piano-fp"
            mkdir -p "$FP_DST"
            install -m 644 -o 0 -g 0 "${FP_FILES[@]}" "$FP_DST/"
            HAS_FP="true"
        fi
    fi
fi

if [[ "$PIANO_GENERIC_MODE" != "true" && "$HAS_THP" != "true" ]]; then
    echo "WARNING: thp-calibration.json not found in private overlay; touchscreen will require manual /etc/piano/thp-calibration.json installation." >&2
fi

# Write sanitized build manifest (booleans only; never store MACs or secrets)
cat > "$ROOTFS/etc/piano/build-manifest.json" <<EOF
{
  "distro": "Debian 14 (forky)",
  "desktop": "GNOME Shell Mobile",
  "bootloader": "Project-SunUEFI",
  "generic_mode": $PIANO_GENERIC_MODE,
  "provisioned": {
    "thp_calibration": $HAS_THP,
    "bluetooth_address": $HAS_BT,
    "wlan_address": $HAS_WLAN,
    "sensor_registry": $HAS_SENSORS,
    "fingerprint_firmware": $HAS_FP
  }
}
EOF
chmod 644 "$ROOTFS/etc/piano/build-manifest.json"

echo "[30-inject-private] Provisioned: thp=$HAS_THP bt=$HAS_BT wlan=$HAS_WLAN sensors=$HAS_SENSORS fp=$HAS_FP"
