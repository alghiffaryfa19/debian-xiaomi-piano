#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Build or fetch all Xiaomi Pad 8 Pro (piano) hardware, firmware, fingerprint,
# SunUEFI, and GNOME Shell Mobile .deb packages for Debian 14 (Forky) arm64 into build/debs/.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
SOURCES="$ROOT/build/sources"
MAINLINE="$SOURCES/xiaomipad-8pro-mainline"
SUNUEFI="$SOURCES/Project-SunUEFI"
FPREPO="$SOURCES/xiaomi-piano-libfprint-gfpia"
DEBS_OUT="${DEBS_OUT:-$ROOT/build/debs}"
WORK="$ROOT/build/pkg-work"

if [[ ! -d "$MAINLINE" || ! -d "$SUNUEFI" || ! -d "$FPREPO" ]]; then
    python3 "$ROOT/tools/fetch-sources.py" --only mainline_ref
    python3 "$ROOT/tools/fetch-sources.py" --only sunuefi
    python3 "$ROOT/tools/fetch-sources.py" --only fingerprint
fi

mkdir -p "$DEBS_OUT" "$WORK"

# 1. Package piano-gnome-mobile (Architecture: all) - audio UCM2, PipeWire upmix, display defaults
echo "[debs] Building piano-gnome-mobile..."
PM_STAGE="$WORK/piano-gnome-mobile"
rm -rf "$PM_STAGE"
mkdir -p "$PM_STAGE/DEBIAN"
cp -a "$ROOT/packages/piano-gnome-mobile/." "$PM_STAGE/"
cat > "$PM_STAGE/DEBIAN/control" <<'EOF'
Package: piano-gnome-mobile
Version: 1.0.0-1
Architecture: all
Maintainer: debian-xiaomi-piano <builder@localhost>
Section: x11
Priority: optional
Depends: gnome-shell, gdm3, mutter, gnome-settings-daemon
Description: GNOME Shell Mobile audio and display defaults for Xiaomi Pad 8 Pro
EOF
dpkg-deb --root-owner-group --build "$PM_STAGE" "$DEBS_OUT/piano-gnome-mobile_1.0.0-1_all.deb"

# 1b. Fetch GNOME Shell Mobile .deb packages from GitHub Release (gnome-mobile-51)
GNOME_MOBILE_RELEASE_URL="${GNOME_MOBILE_RELEASE_URL:-https://github.com/alghiffaryfa19/debian-xiaomi-piano/releases/download/gnome-mobile-51}"
for gdeb in gsd-mobile.deb mutter-mobile.deb gnome-shell-mobile.deb; do
    if [[ ! -f "$DEBS_OUT/$gdeb" ]]; then
        echo "[debs] Downloading $gdeb from $GNOME_MOBILE_RELEASE_URL..."
        curl -fsSL -o "$DEBS_OUT/$gdeb" "$GNOME_MOBILE_RELEASE_URL/$gdeb"
    fi
done

# 2. Package piano-sunuefi-tools from Project-SunUEFI (Architecture: all)
echo "[debs] Building piano-sunuefi-tools..."
SUN_STAGE="$WORK/piano-sunuefi-tools"
rm -rf "$SUN_STAGE"
mkdir -p "$SUN_STAGE/DEBIAN" \
         "$SUN_STAGE/usr/bin" \
         "$SUN_STAGE/usr/libexec" \
         "$SUN_STAGE/usr/share/polkit-1/actions" \
         "$SUN_STAGE/usr/share/applications"
install -m 755 "$SUNUEFI/linux/userspace/piano-next-boot" "$SUN_STAGE/usr/bin/piano-next-boot"
install -m 755 "$SUNUEFI/linux/userspace/piano-next-boot-helper" "$SUN_STAGE/usr/libexec/piano-next-boot-helper"
install -m 644 "$SUNUEFI/linux/userspace/org.sunuefi.boot-request.policy" "$SUN_STAGE/usr/share/polkit-1/actions/"
install -m 644 "$SUNUEFI/linux/userspace/org.sunuefi.ReturnAndroid.desktop" "$SUN_STAGE/usr/share/applications/"
install -m 644 "$SUNUEFI/linux/userspace/org.sunuefi.BootMenu.desktop" "$SUN_STAGE/usr/share/applications/"
cat > "$SUN_STAGE/DEBIAN/control" <<'EOF'
Package: piano-sunuefi-tools
Version: 1.0.0-1
Architecture: all
Maintainer: debian-xiaomi-piano <builder@localhost>
Section: admin
Priority: optional
Depends: python3, polkitd, pkexec
Description: Project-SunUEFI next-boot selector utility for Xiaomi Pad 8 Pro
EOF
dpkg-deb --root-owner-group --build "$SUN_STAGE" "$DEBS_OUT/piano-sunuefi-tools_1.0.0-1_all.deb"

# 3. Fetch prebuilt hardware & firmware packages from yzddmr6 signed APT release
#    (excluding Ubuntu/GNOME/snap-specific packages) and adapt piano-device-support for SunUEFI
echo "[debs] Fetching hardware & firmware packages from yzddmr6 APT release..."
APT_BASE="$(python3 -c 'import json; print(json.load(open("'"$ROOT/config/sources.json"'"))["mainline_ref"]["apt_release_url"])')"
APT_CACHE="$WORK/yzddmr6-apt"
mkdir -p "$APT_CACHE"
curl -sSL "$APT_BASE/Packages" -o "$APT_CACHE/Packages"

WANTED_PKGS=(
    piano-local-firmware
    piano-device-support
    piano-sensors
    piano-iio-sensor-proxy
    piano-camerad
    piano-iris-vaapi
    piano-mesa
    libgbm1
    libegl-mesa0
    libglx-mesa0
    libgl1-mesa-dri
    mesa-libgallium
    mesa-vulkan-drivers
    mesa-va-drivers
)

python3 - "$APT_CACHE/Packages" "$APT_BASE" "$APT_CACHE" "${WANTED_PKGS[@]}" <<'PY'
import hashlib, pathlib, sys, urllib.request

pkg_index = pathlib.Path(sys.argv[1]).read_text()
base_url = sys.argv[2].rstrip("/")
out_dir = pathlib.Path(sys.argv[3])
wanted = set(sys.argv[4:])

blocks = [b.strip() for b in pkg_index.split("\n\n") if b.strip()]
records = {}
for b in blocks:
    rec = {}
    for line in b.splitlines():
        if ":" in line and not line.startswith(" "):
            k, v = line.split(":", 1)
            rec[k.strip()] = v.strip()
    if "Package" in rec:
        records[rec["Package"]] = rec

for name in sorted(wanted):
    if name not in records:
        raise RuntimeError(f"Package {name} not found in {base_url}/Packages")
    rec = records[name]
    rel = rec["Filename"].lstrip("./")
    url = f"{base_url}/{rel}"
    dest = out_dir / pathlib.Path(rel).name
    expected = rec["SHA256"]
    if not dest.is_file() or hashlib.sha256(dest.read_bytes()).hexdigest() != expected:
        print(f"  downloading {dest.name}...")
        urllib.request.urlretrieve(url, dest)
        actual = hashlib.sha256(dest.read_bytes()).hexdigest()
        if actual != expected:
            raise RuntimeError(f"SHA256 mismatch for {dest.name}")
PY

for deb in "$APT_CACHE"/*.deb; do
    base="$(basename "$deb")"
    if [[ "$base" == piano-device-support_* ]]; then
        echo "[debs] Adapting piano-device-support for Debian 14 Forky + Project-SunUEFI..."
        DS_STAGE="$WORK/piano-device-support-repack"
        rm -rf "$DS_STAGE"
        dpkg-deb -R "$deb" "$DS_STAGE"
        # Remove Ubuntu Slot-A boot rotation hooks (SunUEFI handles booting)
        rm -f "$DS_STAGE/etc/initramfs/post-update.d/zz-piano-boot" \
              "$DS_STAGE/etc/kernel/postinst.d/zz-piano-boot" \
              "$DS_STAGE/etc/kernel/postrm.d/zz-piano-boot" \
              "$DS_STAGE/usr/sbin/piano-boot-update" \
              "$DS_STAGE/usr/sbin/piano-boot-switch" \
              "$DS_STAGE/usr/sbin/piano-slot-success" \
              "$DS_STAGE/usr/lib/systemd/system/piano-slot-success.service" \
              "$DS_STAGE/usr/lib/systemd/system/piano-emergency-android.service" \
              "$DS_STAGE/usr/share/applications/piano-switch-to-android.desktop"
        # Overlay our SunUEFI-compatible udev rule, dracut config, layout.json, and piano-grow-root service
        cp -a "$ROOT/packages/piano-device-support/." "$DS_STAGE/"
        mkdir -p "$DS_STAGE/etc/piano"
        cp -f "$ROOT/rootfs/overlay/etc/piano/layout.json" "$DS_STAGE/etc/piano/layout.json"
        # Allow charge-indicator@tablet-linux on GNOME Shell 51 (MobileShell 51.1.mobile.23)
        CHARGE_META="$DS_STAGE/usr/share/gnome-shell/extensions/charge-indicator@tablet-linux/metadata.json"
        if [[ -f "$CHARGE_META" ]]; then
            python3 - "$CHARGE_META" <<'PY'
import json, pathlib, sys
p = pathlib.Path(sys.argv[1])
data = json.loads(p.read_text())
versions = list(data.get("shell-version", []))
if "51" not in versions:
    versions.append("51.1.mobile.23")
data["shell-version"] = versions
p.write_text(json.dumps(data, indent=4) + "\n")
PY
        fi
        chmod 755 "$DS_STAGE/usr/libexec/piano/piano-grow-root"
        for script in postinst postrm prerm; do
            if [[ -f "$DS_STAGE/DEBIAN/$script" ]]; then
                sed -i \
                    -e 's/piano-slot-success\.service //g' \
                    -e 's/piano-emergency-android\.service //g' \
                    -e 's/piano-emergency-android\.service//g' \
                    "$DS_STAGE/DEBIAN/$script"
            fi
        done
        dpkg-deb --root-owner-group --build "$DS_STAGE" "$DEBS_OUT/$base"
    else
        cp -f "$deb" "$DEBS_OUT/$base"
    fi
done

# 4. Build BigfootACA fingerprint stack: qcomtee-fs-supplicant + libfprint-2-2 (with xiaomi_piano) + piano-fingerprint
echo "[debs] Building BigfootACA fingerprint packages (piano-fingerprint & libfprint-2-2)..."
FP_BUILD="$WORK/fp-build"
rm -rf "$FP_BUILD"
mkdir -p "$FP_BUILD"

CC_BIN="gcc"
if [[ "$(uname -m)" != "aarch64" && "$(uname -m)" != "arm64" ]]; then
    CC_BIN="${CROSS_COMPILE:-aarch64-linux-gnu-}gcc"
fi

# Compile qcomtee-fs-supplicant, qcomtee-qseecom, xiaomi-fp-run
KSRC_HEADERS="$ROOT/kernel/uapi"
if [[ ! -f "$KSRC_HEADERS/linux/tee.h" ]]; then
    KSRC_HEADERS="$SOURCES/linux-sm8750/include/uapi"
fi
KPROP_HEADERS=""
if [[ -f "$KSRC_HEADERS/linux/tee.h" ]]; then
    KPROP_HEADERS="-I$KSRC_HEADERS"
fi

"$CC_BIN" -O2 -Wall -Wextra $KPROP_HEADERS -pthread \
    "$FPREPO/qcomtee/qcomtee-fs-supplicant.c" -o "$FP_BUILD/qcomtee-fs-supplicant"
"$CC_BIN" -O2 -Wall -Wextra $KPROP_HEADERS \
    "$FPREPO/qcomtee/qcomtee-qseecom.c" -o "$FP_BUILD/qcomtee-qseecom"
"$CC_BIN" -O2 -Wall -Wextra $KPROP_HEADERS \
    "$FPREPO/qcomtee/xiaomi-fp-run.c" -o "$FP_BUILD/xiaomi-fp-run"

# Build patched libfprint-2-2 when running natively on arm64 (GitHub Actions ubuntu-24.04-arm or Debian Forky container)
if [[ "$(uname -m)" == "aarch64" || "$(uname -m)" == "arm64" ]] && command -v meson >/dev/null 2>&1; then
    LIBFP_VER="1.94.100"
    LIBFP_URL="https://gitlab.freedesktop.org/libfprint/libfprint/-/archive/v$LIBFP_VER/libfprint-v$LIBFP_VER.tar.gz"
    curl -sSL "$LIBFP_URL" -o "$FP_BUILD/libfprint.tar.gz"
    tar -xzf "$FP_BUILD/libfprint.tar.gz" -C "$FP_BUILD"
    LSRC="$FP_BUILD/libfprint-v$LIBFP_VER"
    mkdir -p "$LSRC/libfprint/drivers/xiaomi-piano"
    cp "$FPREPO/libfprint"/{gfpia.c,gfpia.h,gfpia-tee.c,gfpia-tee.h,xiaomi-piano.c} \
       "$LSRC/libfprint/drivers/xiaomi-piano/"
    if [[ -f "$KSRC_HEADERS/linux/tee.h" ]]; then
        mkdir -p "$LSRC/libfprint/drivers/xiaomi-piano/linux"
        cp "$KSRC_HEADERS/linux/tee.h" "$LSRC/libfprint/drivers/xiaomi-piano/linux/tee.h"
    fi
    python3 - "$LSRC" <<'PY'
import pathlib, sys
src = pathlib.Path(sys.argv[1])
m = src / "libfprint/meson.build"
t = m.read_text()
entry = """    'xiaomi_piano' : files(
        'drivers/xiaomi-piano/xiaomi-piano.c',
        'drivers/xiaomi-piano/gfpia.c',
        'drivers/xiaomi-piano/gfpia-tee.c',
    ),
"""
anchor = "    'elanmoc' : files('drivers/elanmoc/elanmoc.c'),\n"
if "xiaomi_piano" not in t:
    m.write_text(t.replace(anchor, anchor + entry, 1))
tm = src / "tests/meson.build"
tt = tm.read_text()
old = "    foreach driver_test: drivers_tests\n"
if old in tt:
    tm.write_text(tt.replace(old, "    foreach driver_test, _ : drivers_tests\n", 1))
PY
    meson setup "$LSRC/build" "$LSRC" \
        --prefix=/usr \
        --libdir=lib/aarch64-linux-gnu \
        -Dc_args="${KPROP_HEADERS}" \
        -Dintrospection=false \
        -Ddoc=false \
        -Dgtk-examples=false \
        -Dinstalled-tests=false \
        -Ddrivers=xiaomi_piano
    ninja -C "$LSRC/build"
    LSTAGE="$WORK/libfprint-2-2"
    rm -rf "$LSTAGE"
    DESTDIR="$LSTAGE" ninja -C "$LSRC/build" install
    mkdir -p "$LSTAGE/DEBIAN"
    cat > "$LSTAGE/DEBIAN/control" <<'EOF'
Package: libfprint-2-2
Version: 1:1.94.100+piano1
Architecture: arm64
Maintainer: debian-xiaomi-piano <builder@localhost>
Section: libs
Priority: optional
Depends: libc6, libglib2.0-0t64, libgudev-1.0-0, libgusb2a | libgusb2, libpixman-1-0
Provides: libfprint-xiaomi-piano
Description: async fingerprint library of fprint project (with Xiaomi Pad 8 Pro Goodix gfpia driver)
EOF
    dpkg-deb --root-owner-group --build "$LSTAGE" "$DEBS_OUT/libfprint-2-2_1.94.100+piano1_arm64.deb"
fi

# Package piano-fingerprint
FP_STAGE="$WORK/piano-fingerprint"
rm -rf "$FP_STAGE"
mkdir -p "$FP_STAGE/DEBIAN" "$FP_STAGE/usr/bin" "$FP_STAGE/var/lib/xiaomi-fingerprint"
cp -a "$ROOT/packages/piano-fingerprint/." "$FP_STAGE/"
install -m 755 "$FP_BUILD/qcomtee-fs-supplicant" "$FP_STAGE/usr/bin/"
install -m 755 "$FP_BUILD/qcomtee-qseecom" "$FP_STAGE/usr/bin/"
install -m 755 "$FP_BUILD/xiaomi-fp-run" "$FP_STAGE/usr/bin/"
install -m 755 "$FPREPO/qcomtee/goodix-gfpia-gen.py" "$FP_STAGE/usr/bin/goodix-gfpia-gen"
cat > "$FP_STAGE/DEBIAN/control" <<'EOF'
Package: piano-fingerprint
Version: 1.0.0-1
Architecture: arm64
Maintainer: debian-xiaomi-piano <builder@localhost>
Section: admin
Priority: optional
Depends: libc6, fprintd, libpam-fprintd, libfprint-2-2 (>= 1:1.94.100+piano1)
Description: Xiaomi Pad 8 Pro Goodix gfpia QTEE supplicant and fprintd integration
EOF
dpkg-deb --root-owner-group --build "$FP_STAGE" "$DEBS_OUT/piano-fingerprint_1.0.0-1_arm64.deb"

echo "[debs] All packages built in $DEBS_OUT:"
ls -lh "$DEBS_OUT"/*.deb
