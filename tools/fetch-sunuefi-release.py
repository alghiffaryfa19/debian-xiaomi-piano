#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Download and verify prebuilt SunUEFI-Module.zip from pinned Project-SunUEFI release."""
import argparse
import hashlib
import json
from pathlib import Path
import urllib.request
import sys

ROOT = Path(__file__).resolve().parents[1]
CONFIG = ROOT / "config/sources.json"


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def download(url: str, dest: Path, expected_sha256: str) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    if dest.is_file() and sha256_file(dest) == expected_sha256:
        print(f"[sunuefi] {dest.name} already verified ({expected_sha256[:12]}...)")
        return
    tmp = dest.with_suffix(dest.suffix + ".part")
    print(f"[sunuefi] Downloading {url} -> {dest}")
    req = urllib.request.Request(url, headers={"User-Agent": "debian-xiaomi-piano/1.0"})
    with urllib.request.urlopen(req, timeout=120) as resp, tmp.open("wb") as out:
        while True:
            buf = resp.read(1024 * 1024)
            if not buf:
                break
            out.write(buf)
    actual = sha256_file(tmp)
    if actual != expected_sha256:
        tmp.unlink(missing_ok=True)
        raise RuntimeError(
            f"SHA-256 mismatch for {dest.name}: expected {expected_sha256}, got {actual}"
        )
    tmp.replace(dest)
    print(f"[sunuefi] Verified {dest.name} ({actual})")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--output-dir",
        type=Path,
        default=ROOT / "build/sunuefi",
        help="Output directory for SunUEFI release artifacts",
    )
    parser.add_argument(
        "--include-fastboot-test",
        action="store_true",
        help="Also download SunUEFI-UEFI-Fastboot.zip for temporary fastboot boot testing",
    )
    args = parser.parse_args()

    sun = json.loads(CONFIG.read_text())["sunuefi"]
    artifacts = sun["artifacts"]

    names = ["SunUEFI-Module.zip"]
    if args.include_fastboot_test and "SunUEFI-UEFI-Fastboot.zip" in artifacts:
        names.append("SunUEFI-UEFI-Fastboot.zip")

    for name in names:
        meta = artifacts[name]
        download(meta["url"], args.output_dir / name, meta["sha256"])


if __name__ == "__main__":
    sys.exit(main())
