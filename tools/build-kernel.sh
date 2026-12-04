#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Build the mainline Linux 7.4-rc2 Piano kernel + fingerprint DTS patch + xiaomi-fp-uio module
# and package as linux-image-<release>_arm64.deb.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
KSRC="${KERNEL_SOURCE:-$ROOT/build/sources/linux-sm8750}"
FP_SRC="${FP_SOURCE:-$ROOT/build/sources/xiaomi-piano-libfprint-gfpia}"
MAINLINE_SRC="${MAINLINE_SOURCE:-$ROOT/build/sources/xiaomipad-8pro-mainline}"
KOUT="${KERNEL_OUT:-$ROOT/build/kernel-out}"
DEBS_OUT="${DEBS_OUT:-$ROOT/build/debs}"

readarray -t KMETA < <(python3 - "$ROOT/config/sources.json" <<'PY'
import json, sys
k = json.load(open(sys.argv[1]))["kernel"]
print(k["kernel_release"])
print(k["dtb"])
print(" ".join(k["release_config_fragments"]))
print(" ".join(k["extra_config_fragments"]))
print(" ".join(k["patches"]))
PY
)
KRELEASE="${KMETA[0]}"
KDTB="${KMETA[1]}"
read -r -a REL_FRAGS <<< "${KMETA[2]}"
read -r -a EXTRA_FRAGS <<< "${KMETA[3]}"
read -r -a PATCHES <<< "${KMETA[4]}"

mkdir -p "$DEBS_OUT"
shopt -s nullglob
EXISTING_KDEB=("$DEBS_OUT"/linux-image-"${KRELEASE}"_*_arm64.deb)
if (( ${#EXISTING_KDEB[@]} > 0 )) && [[ "${FORCE_KERNEL_REBUILD:-0}" != "1" ]]; then
    echo "[kernel] Cached kernel package already exists: ${EXISTING_KDEB[0]}"
    echo "[kernel] Skipping kernel compilation (set FORCE_KERNEL_REBUILD=1 to rebuild)."
    exit 0
fi
rm -f "$DEBS_OUT"/linux-image-*_arm64.deb

if [[ ! -d "$KSRC" || ! -d "$FP_SRC" ]]; then
    python3 "$ROOT/tools/fetch-sources.py" --only kernel
    python3 "$ROOT/tools/fetch-sources.py" --only fingerprint
fi
if [[ ! -d "$MAINLINE_SRC/third_party/v4l2loopback" ]]; then
    python3 "$ROOT/tools/fetch-sources.py" --only mainline_ref
fi

# Apply patches idempotently
for p in "${PATCHES[@]}"; do
    PATCH_FILE="$ROOT/$p"
    if git -C "$KSRC" apply --check "$PATCH_FILE" 2>/dev/null; then
        echo "[kernel] Applying patch: $p"
        git -C "$KSRC" apply "$PATCH_FILE"
    else
        echo "[kernel] Patch already applied or checked: $p"
    fi
done

HOST_ARCH="$(uname -m)"
MAKE_ARGS=( -C "$KSRC" O="$KOUT" ARCH=arm64 LOCALVERSION= )
if [[ "$HOST_ARCH" != "aarch64" && "$HOST_ARCH" != "arm64" ]]; then
    CROSS_PREFIX="${CROSS_COMPILE:-aarch64-linux-gnu-}"
    MAKE_ARGS+=( CROSS_COMPILE="$CROSS_PREFIX" )
    if command -v ccache >/dev/null 2>&1; then
        MAKE_ARGS+=( CC="ccache ${CROSS_PREFIX}gcc" )
    fi
else
    if command -v ccache >/dev/null 2>&1; then
        MAKE_ARGS+=( CC="ccache gcc" )
    fi
fi

mkdir -p "$KOUT" "$DEBS_OUT"
# Suppress -g<sha>-dirty suffix from scripts/setlocalversion when DTS patches are applied
: > "$KSRC/.scmversion"
export ARCH=arm64
make "${MAKE_ARGS[@]}" defconfig

FRAG_PATHS=()
for f in "${REL_FRAGS[@]}"; do FRAG_PATHS+=( "$KSRC/$f" ); done
for f in "${EXTRA_FRAGS[@]}"; do FRAG_PATHS+=( "$ROOT/$f" ); done

"$KSRC/scripts/kconfig/merge_config.sh" -m -O "$KOUT" "$KOUT/.config" "${FRAG_PATHS[@]}"
LOCAL_SUFFIX="-${KRELEASE##*-}"
"$KSRC/scripts/config" --file "$KOUT/.config" \
    --set-str LOCALVERSION "$LOCAL_SUFFIX" \
    --disable LOCALVERSION_AUTO \
    --disable MODVERSIONS

if [[ -n "${SUDO_USER:-}" && -d "/home/${SUDO_USER}/.cargo/bin" ]]; then
    export PATH="/home/${SUDO_USER}/.cargo/bin:$PATH"
    export RUSTUP_HOME="${RUSTUP_HOME:-/home/${SUDO_USER}/.rustup}"
    export CARGO_HOME="${CARGO_HOME:-/home/${SUDO_USER}/.cargo}"
fi

if ! make "${MAKE_ARGS[@]}" rustavailable >/dev/null 2>&1; then
    echo "[kernel] Kernel Rust toolchain not installed on runner; disabling CONFIG_RUST for GCC build"
    "$KSRC/scripts/config" --file "$KOUT/.config" \
        --disable RUST \
        --disable ANDROID_BINDER_IPC_RUST
fi

make "${MAKE_ARGS[@]}" olddefconfig
make "${MAKE_ARGS[@]}" -j"$(nproc)" Image dtbs modules
REAL_REL="$(cat "$KOUT/include/config/kernel.release")"
echo "[kernel] Built Linux kernel release: $REAL_REL"

# Build out-of-tree BigfootACA xiaomi-fp-uio.ko against the exact kernel build directory
echo "[kernel] Building out-of-tree module: xiaomi-fp-uio.ko"
FP_MOD_BUILD="$ROOT/build/xiaomi-fp-uio"
rm -rf "$FP_MOD_BUILD"
mkdir -p "$FP_MOD_BUILD"
cp -a "$FP_SRC/xiaomi-fp-uio-dkms/." "$FP_MOD_BUILD/"
if [[ "$HOST_ARCH" != "aarch64" && "$HOST_ARCH" != "arm64" ]]; then
    make -C "$KOUT" M="$FP_MOD_BUILD" ARCH=arm64 CROSS_COMPILE="${CROSS_COMPILE:-aarch64-linux-gnu-}" modules
else
    make -C "$KOUT" M="$FP_MOD_BUILD" ARCH=arm64 modules
fi

# Build v4l2loopback (pinned and vendored by yzddmr6) against this kernel: piano-camerad
# feeds the ISP output into /dev/video40-41, and the upstream prebuilt module only matches
# the upstream kernel ABI.
echo "[kernel] Building out-of-tree module: v4l2loopback.ko"
V4L2LB_PIN="$MAINLINE_SRC/third_party/v4l2loopback"
V4L2LB_BUILD="$ROOT/build/v4l2loopback"
V4L2LB_SHA="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["sha256"])' "$V4L2LB_PIN/source.json")"
echo "$V4L2LB_SHA  $V4L2LB_PIN/source.tar" | sha256sum -c --quiet
rm -rf "$V4L2LB_BUILD"
mkdir -p "$V4L2LB_BUILD"
tar -xf "$V4L2LB_PIN/source.tar" -C "$V4L2LB_BUILD"
if [[ ! -f "$V4L2LB_BUILD/v4l2loopback.c" ]]; then
    V4L2LB_BUILD="$(dirname "$(find "$V4L2LB_BUILD" -name v4l2loopback.c -print -quit)")"
fi
if [[ "$HOST_ARCH" != "aarch64" && "$HOST_ARCH" != "arm64" ]]; then
    make -C "$KOUT" M="$V4L2LB_BUILD" ARCH=arm64 CROSS_COMPILE="${CROSS_COMPILE:-aarch64-linux-gnu-}" modules
else
    make -C "$KOUT" M="$V4L2LB_BUILD" ARCH=arm64 modules
fi

# Stage Debian package
PKG_NAME="linux-image-$REAL_REL"
PKG_VER="${REAL_REL//-/.}"
STAGE="$ROOT/build/pkg-$PKG_NAME"
rm -rf "$STAGE"
mkdir -p "$STAGE/DEBIAN" "$STAGE/boot" "$STAGE/usr/lib/$PKG_NAME"

make "${MAKE_ARGS[@]}" INSTALL_MOD_PATH="$STAGE/usr" INSTALL_MOD_STRIP=1 modules_install
EXTRA_MOD_DIR="$STAGE/usr/lib/modules/$REAL_REL/extra"
mkdir -p "$EXTRA_MOD_DIR"
cp "$FP_MOD_BUILD/xiaomi-fp-uio.ko" "$EXTRA_MOD_DIR/"
install -m 0644 "$V4L2LB_BUILD/v4l2loopback.ko" "$EXTRA_MOD_DIR/"
rm -f "$STAGE/usr/lib/modules/$REAL_REL/build" "$STAGE/usr/lib/modules/$REAL_REL/source"
depmod -b "$STAGE/usr" "$REAL_REL"

cp "$KOUT/arch/arm64/boot/Image" "$STAGE/boot/vmlinuz-$REAL_REL"
cp "$KOUT/System.map" "$STAGE/boot/System.map-$REAL_REL"
cp "$KOUT/.config" "$STAGE/boot/config-$REAL_REL"
cp "$KOUT/$KDTB" "$STAGE/usr/lib/$PKG_NAME/piano.dtb"
cp "$KOUT/$KDTB" "$STAGE/boot/dtb-$REAL_REL"

cat > "$STAGE/DEBIAN/control" <<EOF
Package: $PKG_NAME
Version: $PKG_VER-1
Architecture: arm64
Maintainer: debian-xiaomi-piano <builder@localhost>
Section: kernel
Priority: optional
Provides: linux-image
Depends: kmod, dracut
Description: Mainline Linux kernel $REAL_REL for Xiaomi Pad 8 Pro (piano)
 Built from yzddmr6/linux-sm8750 with Project-SunUEFI EFI stub configuration
 BigfootACA Goodix fingerprint UIO driver (xiaomi-fp-uio) and v4l2loopback.
EOF

cat > "$STAGE/DEBIAN/postinst" <<EOF
#!/bin/sh
set -eu
depmod -a "$REAL_REL" || true
if [ -d /etc/kernel/postinst.d ] && [ "\${SUNUEFI_OFFLINE_ROOTFS:-0}" != "1" ]; then
    run-parts --arg="$REAL_REL" --arg="/boot/vmlinuz-$REAL_REL" /etc/kernel/postinst.d || true
fi
EOF
chmod 755 "$STAGE/DEBIAN/postinst"

DEB_PATH="$DEBS_OUT/${PKG_NAME}_${PKG_VER}-1_arm64.deb"
dpkg-deb --root-owner-group --build "$STAGE" "$DEB_PATH"
echo "[kernel] Built package: $DEB_PATH"
