#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Hook 40: Enable services, configure PAM fingerprint auth, build dracut initramfs, and scrub caches.
set -euo pipefail

ROOTFS="${1:?Usage: 40-finalize.sh <rootfs-dir>}"

chroot "$ROOTFS" /bin/bash -e <<'CHROOT_EOF'
export DEBIAN_FRONTEND=noninteractive

# Enable essential system, desktop, hardware, and fingerprint services
UNITS=(
    NetworkManager.service
    gdm.service
    gdm3.service
    bluetooth.service
    fprintd.service
    xiaomi-fingerprint-supplicant.service
    piano-grow-root.service
    piano-charging.service
    piano-pen-radio.service
    piano-hexagonrpcd-sns.service
    iio-sensor-proxy.service
    piano-camerad.service
    piano-wlan-region.service
    systemd-timesyncd.service
)

for unit in "${UNITS[@]}"; do
    if [[ -f "/usr/lib/systemd/system/$unit" || -f "/lib/systemd/system/$unit" || -f "/etc/systemd/system/$unit" ]]; then
        systemctl enable "$unit" 2>/dev/null || true
    fi
done

# Disable piano-keyboard-auth: devauth TZApp returns 0xaa000006 without sending a token,
# leaving /dev/nanosic_auth open and causing 5 s IRQ stalls in hid-nanosic-wn8030.
systemctl disable piano-keyboard-auth.service 2>/dev/null || true

# Compile system dconf database for GNOME Shell Mobile defaults
if command -v dconf >/dev/null 2>&1; then
    dconf update || true
fi

# Keep pam_fprintd out of common-auth: GDM and GNOME lockscreen already use
# /etc/pam.d/gdm-fingerprint, and having pam_fprintd in common-auth causes
# gdm-password to race Claim() against gdm-fingerprint and exhaust D-Bus.
if command -v pam-auth-update >/dev/null 2>&1; then
    pam-auth-update --disable fprintd --force || true
fi

# Build dracut initramfs for the installed Piano kernel
KVER="$(ls -1 /lib/modules | grep -E 'piano' | sort -V | tail -n 1 || true)"
if [[ -z "$KVER" ]]; then
    KVER="$(ls -1 /lib/modules | sort -V | tail -n 1 || true)"
fi
if [[ -n "$KVER" ]]; then
    depmod -a "$KVER"
    dracut --force --no-hostonly --kver "$KVER" "/boot/initrd.img-$KVER"
    echo "[40-finalize] Built initramfs /boot/initrd.img-$KVER"
fi

# Clean package caches, SSH host keys (regenerated on first boot), and machine-id
apt-get clean
rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*
rm -f /etc/ssh/ssh_host_*
: > /etc/machine-id
rm -f /var/lib/dbus/machine-id
ln -sf /etc/machine-id /var/lib/dbus/machine-id
CHROOT_EOF

# Configure WLAN board file region (SunUEFI omits Android's hwid.hwid_value on /proc/cmdline)
WLAN_REGION="${PIANO_WLAN_REGION:-global}"
case "$WLAN_REGION" in
    global)
        mkdir -p "$ROOTFS/etc/systemd/system/piano-wlan-region.service.d"
        cat > "$ROOTFS/etc/systemd/system/piano-wlan-region.service.d/region.conf" <<'EOF'
[Service]
ExecStart=
ExecStart=/bin/sh -c 'test -f /usr/lib/firmware/piano-region-gl/ath12k/WCN7860/hw2.0/board.bin && printf "/usr/lib/firmware/piano-region-gl" > /sys/module/firmware_class/parameters/path'
EOF
        echo "[40-finalize] Configured WLAN board file region: global (piano-region-gl)"
        ;;
    cn)
        rm -f "$ROOTFS/etc/systemd/system/piano-wlan-region.service.d/region.conf"
        echo "[40-finalize] Configured WLAN board file region: cn (default board.bin)"
        ;;
    auto)
        rm -f "$ROOTFS/etc/systemd/system/piano-wlan-region.service.d/region.conf"
        echo "[40-finalize] Configured WLAN board file region: auto (cmdline hwid.hwid_value)"
        ;;
    *)
        echo "ERROR: Invalid PIANO_WLAN_REGION='$WLAN_REGION' (expected: global|cn|auto)" >&2
        exit 1
        ;;
esac

# Ensure root ownership (0:0) and 0755 permissions on top-level system directories
# (required by droidloom-supervisor; guards against tar/deb extraction overrides).
chown 0:0 "$ROOTFS" "$ROOTFS/etc" "$ROOTFS/usr" "$ROOTFS/usr/bin" "$ROOTFS/usr/lib" "$ROOTFS/usr/local" "$ROOTFS/usr/share"
chmod 0755 "$ROOTFS" "$ROOTFS/etc" "$ROOTFS/usr" "$ROOTFS/usr/bin" "$ROOTFS/usr/lib" "$ROOTFS/usr/local" "$ROOTFS/usr/share"

echo "[40-finalize] Rootfs finalization complete."
