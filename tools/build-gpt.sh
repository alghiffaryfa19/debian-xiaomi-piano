#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Offline LUN 0 GPT partition table builder for Xiaomi Pad 8 Pro (piano) using Project-SunUEFI layout:
#   - entry 34: userdata     (16 GiB for --mode single; configurable for --mode dual)
#   - entry 35: sunuefi_esp  (512 MiB EFI System Partition)
#   - entry 36: sunuefi_root (remaining LUN 0 space, Linux filesystem)
#
# Never touches a connected tablet; works strictly on a loop-mounted sparse file from LUN 0 GPT backup.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="single"
ANDROID_GIB=""
HEAD_BIN=""
TAIL_BIN=""
BLOCKS=""
OUT_DIR=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --mode)        MODE="$2"; shift 2 ;;
        --android-gib) ANDROID_GIB="$2"; shift 2 ;;
        --head)        HEAD_BIN="$2"; shift 2 ;;
        --tail)        TAIL_BIN="$2"; shift 2 ;;
        --blocks)      BLOCKS="$2"; shift 2 ;;
        --output)      OUT_DIR="$2"; shift 2 ;;
        -h|--help)
            cat <<'EOF'
Usage: build-gpt.sh [--mode single|dual] [--android-gib <GiB>]
                    [--head <lun0-head.bin>] [--tail <lun0-tail.bin>] [--blocks <4K-blocks>]
                    [--output <out-dir>]

Defaults to reading private/partitions/{lun0-head.bin,lun0-tail.bin,lun0-blocks.env}.
  --mode single : shrinks Android userdata to 16 GiB (minimum required by ABL/Fastboot),
                  creates 512 MiB sunuefi_esp, and allocates all remaining space to sunuefi_root.
  --mode dual   : keeps Android userdata at 200 GiB (512 GB unit) or 110 GiB (256 GB unit),
                  creates 512 MiB sunuefi_esp, and allocates remaining space to sunuefi_root.
EOF
            exit 0
            ;;
        *) echo "Unknown option: $1" >&2; exit 1 ;;
    esac
done

for tool in sgdisk sfdisk uuidgen dd sha256sum truncate; do
    command -v "$tool" >/dev/null || { echo "ERROR: Missing required tool: $tool" >&2; exit 1; }
done

PART_DIR="$ROOT/private/partitions"
[[ -n "$HEAD_BIN" ]] || HEAD_BIN="$PART_DIR/lun0-head.bin"
[[ -n "$TAIL_BIN" ]] || TAIL_BIN="$PART_DIR/lun0-tail.bin"
[[ -n "$OUT_DIR" ]]  || OUT_DIR="$ROOT/out/gpt-$MODE"

if [[ -z "$BLOCKS" && -f "$PART_DIR/lun0-blocks.env" ]]; then
    # shellcheck disable=SC1090
    source "$PART_DIR/lun0-blocks.env"
    BLOCKS="${LUN0_BLOCKS:-}"
fi

if [[ ! -f "$HEAD_BIN" || ! -f "$TAIL_BIN" || -z "$BLOCKS" ]]; then
    echo "ERROR: Missing LUN 0 GPT backup inputs (--head, --tail, --blocks)." >&2
    echo "Run 'tools/extract-private-files.sh --with-gpt' first or pass explicit paths." >&2
    exit 1
fi

# 1 GiB = 262,144 blocks of 4096 bytes; 512 MiB = 131,072 blocks of 4096 bytes
GIB_BLOCKS=262144
ESP_BLOCKS=131072

if [[ "$MODE" == "single" ]]; then
    USERDATA_GIB="${ANDROID_GIB:-16}"
elif [[ "$MODE" == "dual" ]]; then
    if [[ -n "$ANDROID_GIB" ]]; then
        USERDATA_GIB="$ANDROID_GIB"
    elif (( BLOCKS > 100000000 )); then
        USERDATA_GIB=200
    else
        USERDATA_GIB=110
    fi
else
    echo "ERROR: --mode must be 'single' or 'dual'" >&2
    exit 1
fi

A=$((USERDATA_GIB * GIB_BLOCKS))
E=$ESP_BLOCKS

mkdir -p "$OUT_DIR"
WORK_IMG="$OUT_DIR/lun0-sparse.img"
rm -f "$WORK_IMG"
truncate -s $((BLOCKS * 4096)) "$WORK_IMG"
dd if="$HEAD_BIN" of="$WORK_IMG" bs=4096 conv=notrunc status=none
dd if="$TAIL_BIN" of="$WORK_IMG" bs=4096 seek=$((BLOCKS - 34)) conv=notrunc status=none

sfdisk --sector-size 4096 --json "$WORK_IMG" > "$OUT_DIR/gpt-before.json"

readarray -t UMETA < <(python3 - "$OUT_DIR/gpt-before.json" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))["partitiontable"]
parts = {p.get("name"): p for p in data["partitions"]}
if "userdata" not in parts:
    raise SystemExit("ERROR: 'userdata' partition not found in LUN 0 GPT")
u = parts["userdata"]
print(u["node"].split("p")[-1] if "p" in u.get("node", "") else "34")
print(u["start"])
print(u["type"])
print(u["uuid"])
print(data["firstlba"])
print(data["lastlba"])
PY
)

S="${UMETA[1]}"
T="${UMETA[2]}"
U="${UMETA[3]}"
FIRST="${UMETA[4]}"
LAST="${UMETA[5]}"

ESP_UUID="$(uuidgen)"
ROOT_UUID="$(uuidgen)"
ESP_TYPE="C12A7328-F81F-11D2-BA4B-00A0C93EC93B"
LINUX_TYPE="0FC63DAF-8483-4772-8E79-3D69D8477DE4"

sgdisk --set-alignment=256 \
    --delete=34 \
    --new=34:$S:$((S + A - 1)) --typecode=34:$T --partition-guid=34:$U --change-name=34:userdata \
    --new=35:$((S + A)):$((S + A + E - 1)) --typecode=35:$ESP_TYPE --partition-guid=35:$ESP_UUID --change-name=35:sunuefi_esp \
    --new=36:$((S + A + E)):0 --typecode=36:$LINUX_TYPE --partition-guid=36:$ROOT_UUID --change-name=36:sunuefi_root \
    "$WORK_IMG" >/dev/null

sgdisk --verify "$WORK_IMG" | grep -q "No problems found" || {
    echo "ERROR: sgdisk verification failed" >&2
    exit 1
}

sfdisk --sector-size 4096 --json "$WORK_IMG" > "$OUT_DIR/gpt-after.json"

dd if="$WORK_IMG" of="$OUT_DIR/new-primary.bin" bs=4096 count="$FIRST" status=none
dd if="$WORK_IMG" of="$OUT_DIR/new-backup.bin" bs=4096 skip=$((LAST + 1)) status=none
rm -f "$WORK_IMG"

(cd "$OUT_DIR" && sha256sum new-primary.bin new-backup.bin gpt-before.json gpt-after.json > SHA256SUMS)

ROOT_GIB=$(( (LAST - (S + A + E) + 1) / GIB_BLOCKS ))
echo "[gpt] Built verified LUN 0 GPT ($MODE mode) in $OUT_DIR:"
echo "  Entry 34: userdata     = ${USERDATA_GIB} GiB"
echo "  Entry 35: sunuefi_esp  = 512 MiB"
echo "  Entry 36: sunuefi_root = ~${ROOT_GIB} GiB"
