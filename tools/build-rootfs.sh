#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Assemble the Debian 14 (Forky) arm64 + GNOME Shell Mobile rootfs in build/rootfs/.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
ROOTFS_DIR="${ROOTFS_DIR:-$ROOT/build/rootfs}"
DEBS_DIR="${DEBS_OUT:-$ROOT/build/debs}"

if [[ "$(id -u)" -ne 0 ]]; then
    echo "ERROR: build-rootfs.sh must run as root (or via sudo)." >&2
    exit 1
fi

# Preserve any explicit CI / caller environment overrides before sourcing defaults.env
ENV_PIANO_USER="${PIANO_USER:-}"
ENV_PIANO_PASSWORD="${PIANO_PASSWORD:-}"
ENV_PIANO_PASSWORD_HASH="${PIANO_PASSWORD_HASH:-}"
ENV_PIANO_HOSTNAME="${PIANO_HOSTNAME:-}"
ENV_PIANO_LOCALE="${PIANO_LOCALE:-}"
ENV_PIANO_TIMEZONE="${PIANO_TIMEZONE:-}"
ENV_PIANO_AUTOLOGIN="${PIANO_AUTOLOGIN:-}"
ENV_PIANO_WLAN_REGION="${PIANO_WLAN_REGION:-}"
ENV_PIANO_SSH_AUTHORIZED_KEYS="${PIANO_SSH_AUTHORIZED_KEYS:-}"
ENV_PIANO_ENABLE_DROIDLOOM="${PIANO_ENABLE_DROIDLOOM:-}"
ENV_PIANO_ENABLE_DROIDLOOM_GAPPS="${PIANO_ENABLE_DROIDLOOM_GAPPS:-}"

# 1. Load defaults.env
source "$ROOT/config/defaults.env"

# 2. Load private/build.env if available (local private/ or cloned PIANO_PRIVATE_REPO)
PRIV_DIR="$("$ROOT/tools/sync-private.sh")"
if [[ -n "$PRIV_DIR" && -f "$PRIV_DIR/build.env" ]]; then
    echo "[rootfs] Loading build configuration from $PRIV_DIR/build.env"
    while IFS='=' read -r raw_key raw_val || [[ -n "$raw_key" ]]; do
        key="$(echo "$raw_key" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
        [[ -z "$key" || "$key" =~ ^# ]] && continue
        val="$(echo "$raw_val" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
        if [[ "$val" =~ ^\"(.*)\"$ ]]; then
            val="${BASH_REMATCH[1]}"
        elif [[ "$val" =~ ^\'(.*)\'$ ]]; then
            val="${BASH_REMATCH[1]}"
        fi
        printf -v "$key" '%s' "$val"
        export "$key"
    done < "$PRIV_DIR/build.env"
fi

# 3. Apply non-empty environment overrides (e.g. GitHub Actions Secrets / inputs)
[[ -n "$ENV_PIANO_USER" ]] && PIANO_USER="$ENV_PIANO_USER"
[[ -n "$ENV_PIANO_PASSWORD" ]] && PIANO_PASSWORD="$ENV_PIANO_PASSWORD"
[[ -n "$ENV_PIANO_PASSWORD_HASH" ]] && PIANO_PASSWORD_HASH="$ENV_PIANO_PASSWORD_HASH"
[[ -n "$ENV_PIANO_HOSTNAME" ]] && PIANO_HOSTNAME="$ENV_PIANO_HOSTNAME"
[[ -n "$ENV_PIANO_LOCALE" ]] && PIANO_LOCALE="$ENV_PIANO_LOCALE"
[[ -n "$ENV_PIANO_TIMEZONE" ]] && PIANO_TIMEZONE="$ENV_PIANO_TIMEZONE"
[[ -n "$ENV_PIANO_AUTOLOGIN" ]] && PIANO_AUTOLOGIN="$ENV_PIANO_AUTOLOGIN"
[[ -n "$ENV_PIANO_WLAN_REGION" ]] && PIANO_WLAN_REGION="$ENV_PIANO_WLAN_REGION"
[[ -n "$ENV_PIANO_SSH_AUTHORIZED_KEYS" ]] && PIANO_SSH_AUTHORIZED_KEYS="$ENV_PIANO_SSH_AUTHORIZED_KEYS"
[[ -n "$ENV_PIANO_ENABLE_DROIDLOOM" ]] && PIANO_ENABLE_DROIDLOOM="$ENV_PIANO_ENABLE_DROIDLOOM"
[[ -n "$ENV_PIANO_ENABLE_DROIDLOOM_GAPPS" ]] && PIANO_ENABLE_DROIDLOOM_GAPPS="$ENV_PIANO_ENABLE_DROIDLOOM_GAPPS"

export PIANO_USER PIANO_PASSWORD PIANO_PASSWORD_HASH PIANO_HOSTNAME \
       PIANO_LOCALE PIANO_TIMEZONE PIANO_AUTOLOGIN PIANO_WLAN_REGION PIANO_SSH_AUTHORIZED_KEYS \
       PIANO_GENERIC_MODE PIANO_ENABLE_DROIDLOOM PIANO_ENABLE_DROIDLOOM_GAPPS

readarray -t CFG < <(python3 - "$ROOT/config/debian-forky.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
print(d["suite"])
print(d["arch"])
print(d["mirror"])
print(",".join(d["components"]))
print(",".join(d["base_packages"] + d["gnome_mobile_packages"]))
PY
)
SUITE="${CFG[0]}"
ARCH="${CFG[1]}"
MIRROR="${CFG[2]}"
COMPONENTS="${CFG[3]}"
PACKAGES="${CFG[4]}"

rm -rf "$ROOTFS_DIR"
mkdir -p "$ROOTFS_DIR"

echo "[rootfs] Bootstrapping Debian 14 ($SUITE) [$ARCH] + GNOME Shell Mobile..."
KEYRING="/usr/share/keyrings/debian-archive-keyring.gpg"
if [[ ! -f "$KEYRING" ]] || ! gpg --list-keys --keyring "$KEYRING" 78DBA3BC47EF2265 >/dev/null 2>&1; then
    echo "[rootfs] Installing latest debian-archive-keyring (2025.1) for Debian 14 Forky..."
    curl -sSL https://deb.debian.org/debian/pool/main/d/debian-archive-keyring/debian-archive-keyring_2025.1_all.deb -o /tmp/debian-archive-keyring.deb
    dpkg -i /tmp/debian-archive-keyring.deb
    rm -f /tmp/debian-archive-keyring.deb
fi

if command -v mmdebstrap >/dev/null 2>&1; then
    mmdebstrap \
        --architectures="$ARCH" \
        --components="$COMPONENTS" \
        --keyring="$KEYRING" \
        --include="$PACKAGES" \
        "$SUITE" "$ROOTFS_DIR" "$MIRROR"
else
    debootstrap \
        --arch="$ARCH" \
        --components="$COMPONENTS" \
        --keyring="$KEYRING" \
        --include="$PACKAGES" \
        "$SUITE" "$ROOTFS_DIR" "$MIRROR"
fi

echo "[rootfs] Applying static rootfs overlay..."
rm -f "$ROOTFS_DIR/etc/apt/sources.list"
cp -a "$ROOT/rootfs/overlay/." "$ROOTFS_DIR/"
mkdir -p "$ROOTFS_DIR/boot/efi"

mount_Pseudo() {
    mount -t proc proc "$ROOTFS_DIR/proc"
    mount -t sysfs sysfs "$ROOTFS_DIR/sys"
    mount --bind /dev "$ROOTFS_DIR/dev"
    mount --bind /dev/pts "$ROOTFS_DIR/dev/pts"
}
umount_Pseudo() {
    umount -lf "$ROOTFS_DIR/dev/pts" 2>/dev/null || true
    umount -lf "$ROOTFS_DIR/dev" 2>/dev/null || true
    umount -lf "$ROOTFS_DIR/sys" 2>/dev/null || true
    umount -lf "$ROOTFS_DIR/proc" 2>/dev/null || true
}
trap umount_Pseudo EXIT
mount_Pseudo

export SUNUEFI_OFFLINE_ROOTFS=1

echo "[rootfs] Running Hook 10: User & Auto-Login setup..."
"$ROOT/rootfs/hooks/10-user-setup.sh" "$ROOTFS_DIR"

echo "[rootfs] Running Hook 20: Installing Piano kernel & hardware packages..."
"$ROOT/rootfs/hooks/20-install-debs.sh" "$ROOTFS_DIR" "$DEBS_DIR"

echo "[rootfs] Running Hook 25: Optional Droidloom Android runtime..."
"$ROOT/rootfs/hooks/25-install-droidloom.sh" "$ROOTFS_DIR"

echo "[rootfs] Running Hook 30: Injecting private per-unit files..."
"$ROOT/rootfs/hooks/30-inject-private.sh" "$ROOTFS_DIR" "$PRIV_DIR"

echo "[rootfs] Running Hook 40: Finalizing services, PAM fprintd, and dracut initramfs..."
"$ROOT/rootfs/hooks/40-finalize.sh" "$ROOTFS_DIR"

umount_Pseudo
trap - EXIT
echo "[rootfs] Rootfs ready at: $ROOTFS_DIR"
