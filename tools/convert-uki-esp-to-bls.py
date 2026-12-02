#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Convert an existing UKI-based esp.sparse.img into a Type-1 BLS esp.sparse.img in place.

Extracts .linux, .initrd, .dtb, .cmdline, and .uname from the UKI inside an
already-built esp.sparse.img and repacks a new 512 MiB 4K-sector FAT32
esp.sparse.img using Type-1 BLS (/loader/entries/linux-<release>.conf +
/linux/<release>/{linux,initrd,board.dtb}), avoiding the UKI DXE_Heap memory
exhaustion ('EFI stub: ERROR: Failed to relocate kernel: Out of resources').
"""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import sys

os.environ["PATH"] = os.environ.get("PATH", "") + ":/usr/sbin:/sbin"


def run(cmd):
    print("+", " ".join(str(c) for c in cmd))
    subprocess.run([str(c) for c in cmd], check=True)


def extract_pe_sections(uki_path: Path, out_dir: Path) -> dict[str, Path]:
    sections = {}
    for sec, fname in (
        (".linux", "linux"),
        (".initrd", "initrd"),
        (".dtb", "board.dtb"),
        (".cmdline", "cmdline.txt"),
        (".uname", "uname.txt"),
    ):
        dest = out_dir / fname
        run(["objcopy", "-O", "binary", f"--only-section={sec}", uki_path, dest])
        sections[sec] = dest
    return sections


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, required=True, help="Existing UKI esp.sparse.img")
    parser.add_argument("--output", type=Path, required=True, help="Output Type-1 BLS esp.sparse.img")
    args = parser.parse_args()

    for tool in ("simg2img", "img2simg", "mkfs.vfat", "mcopy", "mdir", "objcopy"):
        if not shutil.which(tool):
            raise RuntimeError(f"Missing required host tool: {tool}")

    with tempfile.TemporaryDirectory(prefix="convert-esp-") as tmpdir:
        work = Path(tmpdir)
        in_raw = work / "in-esp.raw"
        run(["simg2img", args.input, in_raw])

        efi_extract = work / "extracted"
        efi_extract.mkdir()
        run(["mcopy", "-s", "-i", in_raw, "::/EFI", efi_extract])

        ukis = list((efi_extract / "EFI/Linux").glob("*.efi"))
        if not ukis:
            raise RuntimeError("No UKI found under /EFI/Linux/*.efi in input ESP image")
        uki_path = ukis[0]
        systemd_boot = efi_extract / "EFI/BOOT/BOOTAA64.EFI"

        sec_dir = work / "sections"
        sec_dir.mkdir()
        secs = extract_pe_sections(uki_path, sec_dir)

        krel = secs[".uname"].read_text(errors="ignore").strip("\x00 \n\r")
        if not krel:
            krel = uki_path.stem.removeprefix("debian-piano-").removeprefix("linux-")
        cmdline = secs[".cmdline"].read_text(errors="ignore").strip("\x00 \n\r")
        if "msm.separate_gpu_kms=1" in cmdline:
            cmdline = cmdline.replace(
                "msm.separate_gpu_kms=1",
                "msm.separate_gpu_kms=0 piano.boot=persistent systemd.gpt_auto=0",
            )

        print(f"[convert] Extracted UKI sections for kernel: {krel}")
        for k, p in secs.items():
            print(f"  {k:10s}: {p.stat().st_size:,} bytes")

        loader_conf = work / "loader.conf"
        loader_conf.write_text("timeout 3\nconsole-mode keep\n")
        entry_name = f"linux-{krel}.conf"
        entry_conf = work / entry_name
        entry_conf.write_text(
            f"title Debian GNU/Linux 14 (Forky) GNOME Shell Mobile\n"
            f"version {krel}\n"
            f"linux /linux/{krel}/linux\n"
            f"initrd /linux/{krel}/initrd\n"
            f"devicetree /linux/{krel}/board.dtb\n"
            f"options {cmdline}\n"
        )

        esp_files = {
            "/EFI/BOOT/BOOTAA64.EFI": systemd_boot,
            "/EFI/systemd/systemd-bootaa64.efi": systemd_boot,
            f"/linux/{krel}/linux": secs[".linux"],
            f"/linux/{krel}/initrd": secs[".initrd"],
            f"/linux/{krel}/board.dtb": secs[".dtb"],
            "/loader/loader.conf": loader_conf,
            f"/loader/entries/{entry_name}": entry_conf,
        }

        esp_tree = work / "esp-tree"
        for rel_dst, src in esp_files.items():
            target = esp_tree / rel_dst.lstrip("/")
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(src, target)

        out_raw = work / "out-esp.raw"
        with out_raw.open("wb") as f:
            f.truncate(512 * 1024 * 1024)
        run(["mkfs.vfat", "--invariant", "-S", "4096", "-F", "32", "-n", "SUNUEFI_ESP", out_raw])
        for child in sorted(esp_tree.iterdir()):
            run(["mcopy", "-s", "-m", "-i", out_raw, child, "::/"])

        args.output.parent.mkdir(parents=True, exist_ok=True)
        run(["img2simg", "-s", out_raw, args.output])

    print(f"[convert] Successfully wrote Type-1 BLS sparse ESP image: {args.output}")


if __name__ == "__main__":
    sys.exit(main())
