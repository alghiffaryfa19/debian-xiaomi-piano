#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Hook 10: Provision build-time user, password, hostname, locale, timezone, and SDDM autologin.
set -euo pipefail

ROOTFS="${1:?Usage: 10-user-setup.sh <rootfs-dir>}"

PIANO_USER="${PIANO_USER:-}"
PIANO_PASSWORD="${PIANO_PASSWORD:-}"
PIANO_PASSWORD_HASH="${PIANO_PASSWORD_HASH:-}"
PIANO_HOSTNAME="${PIANO_HOSTNAME:-xiaomi-piano}"
PIANO_LOCALE="${PIANO_LOCALE:-en_US.UTF-8}"
PIANO_TIMEZONE="${PIANO_TIMEZONE:-Asia/Jakarta}"
PIANO_AUTOLOGIN="${PIANO_AUTOLOGIN:-true}"
PIANO_SSH_AUTHORIZED_KEYS="${PIANO_SSH_AUTHORIZED_KEYS:-}"
PIANO_GENERIC_MODE="${PIANO_GENERIC_MODE:-false}"

if [[ -z "$PIANO_USER" ]]; then
    if [[ "$PIANO_GENERIC_MODE" == "true" ]]; then
        PIANO_USER="piano"
        [[ -n "$PIANO_PASSWORD" || -n "$PIANO_PASSWORD_HASH" ]] || PIANO_PASSWORD="piano"
        echo "[10-user-setup] Generic mode: using fallback user 'piano'"
    else
        echo "ERROR: PIANO_USER is not set. Define it in private/build.env or pass --generic." >&2
        exit 1
    fi
fi

if [[ -z "$PIANO_PASSWORD_HASH" && -z "$PIANO_PASSWORD" ]]; then
    echo "ERROR: Either PIANO_PASSWORD_HASH or PIANO_PASSWORD must be provided for user '$PIANO_USER'." >&2
    exit 1
fi

if [[ ! "$PIANO_USER" =~ ^[a-z_][a-z0-9_-]*$ ]]; then
    echo "ERROR: Invalid username '$PIANO_USER'." >&2
    exit 1
fi

# Hostname & /etc/hosts
echo "$PIANO_HOSTNAME" > "$ROOTFS/etc/hostname"
cat > "$ROOTFS/etc/hosts" <<EOF
127.0.0.1   localhost
127.0.1.1   $PIANO_HOSTNAME
::1         localhost ip6-localhost ip6-loopback
ff02::1     ip6-allnodes
ff02::2     ip6-allrouters
EOF

# Locale & Timezone
sed -i "s/^# *\($PIANO_LOCALE\)/\1/" "$ROOTFS/etc/locale.gen" 2>/dev/null || true
if ! grep -q "^$PIANO_LOCALE" "$ROOTFS/etc/locale.gen" 2>/dev/null; then
    echo "$PIANO_LOCALE UTF-8" >> "$ROOTFS/etc/locale.gen"
fi
echo "LANG=$PIANO_LOCALE" > "$ROOTFS/etc/default/locale"
ln -sf "/usr/share/zoneinfo/$PIANO_TIMEZONE" "$ROOTFS/etc/localtime"
echo "$PIANO_TIMEZONE" > "$ROOTFS/etc/timezone"

# Create user and set password inside chroot
chroot "$ROOTFS" /bin/bash -e <<CHROOT_EOF
locale-gen >/dev/null 2>&1 || true

for grp in sudo video render audio input plugdev netdev bluetooth; do
    getent group "\$grp" >/dev/null || groupadd -r "\$grp"
done

if ! id -u "$PIANO_USER" >/dev/null 2>&1; then
    useradd -m -s /bin/bash -G sudo,video,render,audio,input,plugdev,netdev,bluetooth -c "Xiaomi Pad 8 Pro User" "$PIANO_USER"
else
    usermod -aG sudo,video,render,audio,input,plugdev,netdev,bluetooth "$PIANO_USER"
fi

# Lock root password
passwd -l root >/dev/null 2>&1 || true
CHROOT_EOF

if [[ -n "$PIANO_PASSWORD_HASH" ]]; then
    chroot "$ROOTFS" usermod -p "$PIANO_PASSWORD_HASH" "$PIANO_USER"
else
    printf '%s:%s\n' "$PIANO_USER" "$PIANO_PASSWORD" | chroot "$ROOTFS" chpasswd
fi

# Copy /etc/skel/.config defaults (KWin 3200x2136@120Hz scale 2, PowerDevil, Touchpad)
USER_HOME="$ROOTFS/home/$PIANO_USER"
mkdir -p "$USER_HOME/.config"
if [[ -d "$ROOTFS/etc/skel/.config" ]]; then
    cp -a "$ROOTFS/etc/skel/.config/." "$USER_HOME/.config/"
fi

# Optional SSH authorized_keys
if [[ -n "$PIANO_SSH_AUTHORIZED_KEYS" ]]; then
    mkdir -p "$USER_HOME/.ssh"
    printf '%s\n' "$PIANO_SSH_AUTHORIZED_KEYS" > "$USER_HOME/.ssh/authorized_keys"
    chmod 700 "$USER_HOME/.ssh"
    chmod 600 "$USER_HOME/.ssh/authorized_keys"
fi

chroot "$ROOTFS" chown -R "$PIANO_USER:$PIANO_USER" "/home/$PIANO_USER"

# GDM3 Auto-Login configuration (enabled by default)
mkdir -p "$ROOTFS/etc/gdm3"
if [[ "$PIANO_AUTOLOGIN" == "true" || "$PIANO_AUTOLOGIN" == "1" ]]; then
    cat > "$ROOTFS/etc/gdm3/daemon.conf" <<EOF
[daemon]
WaylandEnable=true
AutomaticLoginEnable=True
AutomaticLogin=$PIANO_USER
EOF
    echo "[10-user-setup] Configured GDM3 autologin for '$PIANO_USER'"
else
    cat > "$ROOTFS/etc/gdm3/daemon.conf" <<EOF
[daemon]
WaylandEnable=true
AutomaticLoginEnable=False
EOF
    echo "[10-user-setup] GDM3 autologin disabled"
fi
