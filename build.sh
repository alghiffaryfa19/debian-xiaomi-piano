#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Master build entrypoint for Debian 14 (Forky) + GNOME Shell Mobile on Xiaomi Pad 8 Pro (piano).
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

usage() {
    cat <<'EOF'
Usage: ./build.sh <command> [options]

Commands:
  sources     Fetch pinned upstream git repositories into build/sources/
  sunuefi     Download and verify SunUEFI-Module.zip from pinned Project-SunUEFI release
  kernel      Build Linux 7.4-rc2 kernel + fingerprint DTS patch + xiaomi-fp-uio (.deb)
  debs        Build/stage Debian 14 (Forky) hardware, fingerprint, SunUEFI, and GNOME Shell Mobile .deb packages
  droidloom   Build Droidloom Android runtime .deb packages (--no-gapps by default; pass args after -- or run via rootfs)
  rootfs      Assemble Debian 14 (Forky) arm64 + GNOME Shell Mobile rootfs (requires root/sudo)
  esp         Build 512 MiB 4K-sector FAT32 ESP image (SUNUEFI_ESP) with systemd-boot + BLS
  image       Build root-debian-gnome-mobile.sparse.img + esp.sparse.img + SHA256SUMS
  gpt         Generate offline LUN 0 GPT binaries (pass --mode single|dual)
  all         Run sources -> sunuefi -> kernel -> debs -> rootfs -> esp -> image
  check       Run syntax, JSON, patch dry-run, and private-file leak checks
  clean       Remove build/ and out/ directories

Options (for rootfs / all):
  --generic                 Build generic image without private per-unit files (fallback user: piano/piano)
  --private-dir <dir>       Path to local private per-unit overlay directory (default: ./private)
  --private-repo <url>      Git URL of private per-unit repository
  --user <username>         Override PIANO_USER
  --password <pass>         Override PIANO_PASSWORD
  --password-hash <hash>    Override PIANO_PASSWORD_HASH
  --autologin <true|false>              Override PIANO_AUTOLOGIN (default: true)
  --wlan-region <global|cn|auto>        WLAN board file region (default: global)
  --enable-droidloom <true|false>       Include Droidloom Android runtime in rootfs (default: false)
  --enable-droidloom-gapps <true|false> Inject LiteGapps when Droidloom is enabled (default: true)
EOF
}

CMD="${1:-help}"
shift || true

if [[ "$CMD" == "gpt" ]]; then
    exec "$ROOT/tools/build-gpt.sh" "$@"
fi

while [[ $# -gt 0 ]]; do
    case "$1" in
        --generic)        export PIANO_GENERIC_MODE="true"; shift ;;
        --private-dir)    export PIANO_PRIVATE_DIR="$2"; shift 2 ;;
        --private-repo)   export PIANO_PRIVATE_REPO="$2"; shift 2 ;;
        --user)           export PIANO_USER="$2"; shift 2 ;;
        --password)       export PIANO_PASSWORD="$2"; shift 2 ;;
        --password-hash)  export PIANO_PASSWORD_HASH="$2"; shift 2 ;;
        --autologin)              export PIANO_AUTOLOGIN="$2"; shift 2 ;;
        --wlan-region)            export PIANO_WLAN_REGION="$2"; shift 2 ;;
        --enable-droidloom)       export PIANO_ENABLE_DROIDLOOM="$2"; shift 2 ;;
        --enable-droidloom-gapps) export PIANO_ENABLE_DROIDLOOM_GAPPS="$2"; shift 2 ;;
        -h|--help)        usage; exit 0 ;;
        *) echo "Unknown option: $1" >&2; usage; exit 1 ;;
    esac
done

run_check() {
    echo "[check] 1. Checking bash script syntax..."
    for sh in "$ROOT/build.sh" "$ROOT"/tools/*.sh "$ROOT"/rootfs/hooks/*.sh "$ROOT"/packages/piano-device-support/usr/libexec/piano/piano-grow-root; do
        bash -n "$sh"
    done

    echo "[check] 2. Checking Python script syntax..."
    python3 -m py_compile "$ROOT"/tools/*.py

    echo "[check] 3. Validating JSON configuration files..."
    for jf in "$ROOT"/config/*.json \
              "$ROOT"/rootfs/overlay/etc/piano/layout.json \
              "$ROOT"/private.example/device/thp-calibration.json.example; do
        python3 -c "import json, sys; json.load(open(sys.argv[1]))" "$jf"
    done

    echo "[check] 4. Running private leak guard..."
    "$ROOT/tools/check-no-private-leaks.sh"

    echo "[check] All checks passed!"
}

case "$CMD" in
    sources) python3 "$ROOT/tools/fetch-sources.py" ;;
    sunuefi) python3 "$ROOT/tools/fetch-sunuefi-release.py" ;;
    kernel)  "$ROOT/tools/build-kernel.sh" ;;
    debs)      "$ROOT/tools/build-debs.sh" ;;
    droidloom) "$ROOT/tools/build-droidloom-debs.sh" --no-gapps ;;
    rootfs)    "$ROOT/tools/build-rootfs.sh" ;;
    esp)     python3 "$ROOT/tools/build-esp.py" ;;
    image)   "$ROOT/tools/build-images.sh" ;;
    all)
        python3 "$ROOT/tools/fetch-sources.py"
        python3 "$ROOT/tools/fetch-sunuefi-release.py"
        "$ROOT/tools/build-kernel.sh"
        "$ROOT/tools/build-debs.sh"
        if [[ "$(id -u)" -eq 0 ]]; then
            "$ROOT/tools/build-rootfs.sh"
        else
            sudo -E "$ROOT/tools/build-rootfs.sh"
        fi
        python3 "$ROOT/tools/build-esp.py"
        "$ROOT/tools/build-images.sh"
        ;;
    check)   run_check ;;
    clean)   rm -rf "$ROOT/build" "$ROOT/out" ;;
    help|-h|--help) usage ;;
    *) echo "Unknown command: $CMD" >&2; usage; exit 1 ;;
esac
