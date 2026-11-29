#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Build Project-SunUEFI 512 MiB 4K-sector FAT32 ESP image (SUNUEFI_ESP) with systemd-boot + UKI."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import sys

ROOT = Path(__file__).resolve().parents[1]
MIB = 1024 * 1024
MAC_RE = re.compile(r"^(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$")


def run(cmd):
    print("+", " ".join(str(c) for c in cmd))
    subprocess.run([str(c) for c in cmd], check=True)


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def find_node_by_compatible(dtb: Path, target_compat: str) -> str | None:
    def walk(path: str) -> str | None:
        try:
            props = subprocess.check_output(
                ["fdtget", "-p", str(dtb), path], text=True, stderr=subprocess.DEVNULL
            ).split()
            if "compatible" in props:
                compats = subprocess.check_output(
                    ["fdtget", "-t", "s", str(dtb), path, "compatible"],
                    text=True,
                    stderr=subprocess.DEVNULL,
                ).split()
                if target_compat in compats:
                    return path
            children = subprocess.check_output(
                ["fdtget", "-l", str(dtb), path], text=True, stderr=subprocess.DEVNULL
            ).split()
        except subprocess.CalledProcessError:
            return None
        for child in children:
            sub = f"{path.rstrip('/')}/{child}"
            found = walk(sub)
            if found:
                return found
        return None

    return walk("/")


def inject_mac_into_dtb(dtb: Path, bt_file: Path | None, wlan_file: Path | None):
    if bt_file and bt_file.is_file():
        mac = bt_file.read_text().strip()
        if not MAC_RE.match(mac):
            raise ValueError(f"Invalid Bluetooth MAC in {bt_file}")
        # Bluetooth DT binding local-bd-address is LSB-first
        octets = [f"{int(x, 16):02x}" for x in reversed(mac.split(":"))]
        node = find_node_by_compatible(dtb, "qcom,wcn7860-bt")
        if node:
            run(["fdtput", "-t", "bx", str(dtb), node, "local-bd-address", *octets])
            print(f"[esp] Injected Bluetooth local-bd-address into DTB node {node}")

    if wlan_file and wlan_file.is_file():
        mac = wlan_file.read_text().strip()
        if not MAC_RE.match(mac):
            raise ValueError(f"Invalid WLAN MAC in {wlan_file}")
        octets = [f"{int(x, 16):02x}" for x in mac.split(":")]
        node = find_node_by_compatible(dtb, "pci17cb,1107")
        if node:
            run(["fdtput", "-t", "bx", str(dtb), node, "local-mac-address", *octets])
            print(f"[esp] Injected WLAN local-mac-address into DTB node {node}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rootfs", type=Path, default=ROOT / "build/rootfs")
    parser.add_argument("--output", type=Path, default=ROOT / "out/esp.img")
    parser.add_argument("--size-mib", type=int, default=512)
    args = parser.parse_args()

    for tool in ("mkfs.vfat", "mcopy", "fdtget", "fdtput"):
        if not shutil.which(tool):
            raise RuntimeError(f"Missing required host tool: {tool}")

    cfg = json.loads((ROOT / "config/debian-forky.json").read_text())
    cmdline = cfg["kernel_cmdline"]

    boot_dir = args.rootfs / "boot"
    kernels = sorted(boot_dir.glob("vmlinuz-*"))
    if not kernels:
        raise RuntimeError(f"No kernel found in {boot_dir}/vmlinuz-*")
    kernel_path = kernels[-1]
    krel = kernel_path.name.removeprefix("vmlinuz-")
    initrd_path = boot_dir / f"initrd.img-{krel}"
    dtb_path = args.rootfs / f"usr/lib/linux-image-{krel}/piano.dtb"
    if not dtb_path.is_file():
        dtb_path = boot_dir / f"dtb-{krel}"

    efi_dir = args.rootfs / "usr/lib/systemd/boot/efi"
    systemd_boot_efi = efi_dir / "systemd-bootaa64.efi"
    efi_stub = efi_dir / "linuxaa64.efi.stub"

    for p in (kernel_path, initrd_path, dtb_path, systemd_boot_efi, efi_stub):
        if not p.is_file():
            raise RuntimeError(f"Required boot input missing: {p}")

    ukify_Candidates = [
        shutil.which("ukify"),
        "/usr/lib/systemd/ukify",
        str(args.rootfs / "usr/bin/ukify"),
        str(args.rootfs / "usr/lib/systemd/ukify"),
    ]
    ukify_bin = next((c for c in ukify_Candidates if c and Path(c).is_file()), None)
    if not ukify_bin:
        raise RuntimeError("ukify is not installed on host or in rootfs")

    with tempfile.TemporaryDirectory(prefix="piano-esp-") as tmpdir:
        work = Path(tmpdir)
        work_dtb = work / "piano.dtb"
        shutil.copyfile(dtb_path, work_dtb)

        bt_file = args.rootfs / "etc/piano/bluetooth-address"
        wlan_file = args.rootfs / "etc/piano/wlan-address"
        inject_mac_into_dtb(work_dtb, bt_file, wlan_file)

        uki_name = f"debian-piano-{krel}.efi"
        uki_path = work / uki_name
        os_release = args.rootfs / "etc/os-release"

        run(
            [
                ukify_bin,
                "build",
                "--linux",
                kernel_path,
                "--initrd",
                initrd_path,
                "--devicetree",
                work_dtb,
                "--cmdline",
                cmdline,
                "--os-release",
                f"@{os_release}",
                "--uname",
                krel,
                "--stub",
                efi_stub,
                "--efi-arch",
                "aa64",
                "--output",
                uki_path,
            ]
        )

        loader_conf = work / "loader.conf"
        loader_conf.write_text("timeout 3\nconsole-mode keep\ndefault @saved\n")

        esp_files = {
            "/EFI/BOOT/BOOTAA64.EFI": systemd_boot_efi,
            "/EFI/systemd/systemd-bootaa64.efi": systemd_boot_efi,
            f"/EFI/Linux/{uki_name}": uki_path,
            "/loader/loader.conf": loader_conf,
        }

        esp_tree = work / "esp-tree"
        for rel_dst, src in esp_files.items():
            target = esp_tree / rel_dst.lstrip("/")
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(src, target)

        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.unlink(missing_ok=True)
        with args.output.open("wb") as f:
            f.truncate(args.size_mib * MIB)

        # Project-SunUEFI requires 4096-byte logical sectors on UFS
        run(
            [
                "mkfs.vfat",
                "--invariant",
                "-S",
                "4096",
                "-F",
                "32",
                "-n",
                "SUNUEFI_ESP",
                args.output,
            ]
        )

        for child in sorted(esp_tree.iterdir()):
            run(["mcopy", "-s", "-m", "-i", args.output, child, "::/"])

        for rel_dst, src in esp_files.items():
            readback = work / ("rb-" + rel_dst.lstrip("/").replace("/", "_"))
            run(["mcopy", "-i", args.output, "::" + rel_dst, readback])
            if sha256_file(readback) != sha256_file(src):
                raise RuntimeError(f"ESP readback verification failed for {rel_dst}")

    print(f"[esp] Built and verified 4K-sector FAT32 ESP image: {args.output}")


if __name__ == "__main__":
    sys.exit(main())
