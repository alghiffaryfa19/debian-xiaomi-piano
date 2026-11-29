#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Fetch and verify pinned upstream git repositories into build/sources/."""
import argparse
import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
CONFIG = ROOT / "config/sources.json"


def run(cmd, cwd=None):
    print("+", " ".join(str(x) for x in cmd))
    subprocess.run(cmd, cwd=cwd, check=True)


def fetch_repo(name, url, commit, dest_root):
    dest = dest_root / name
    if not dest.exists():
        dest.parent.mkdir(parents=True, exist_ok=True)
        run(["git", "clone", "--filter=blob:none", "--no-checkout", url, str(dest)])
    rc = subprocess.run(
        ["git", "-C", str(dest), "cat-file", "-e", f"{commit}^{{commit}}"],
        capture_output=True,
    ).returncode
    if rc != 0:
        run(["git", "-C", str(dest), "fetch", "--depth=1", "origin", commit])
    run(["git", "-C", str(dest), "checkout", "--detach", "--force", commit])
    actual = subprocess.check_output(
        ["git", "-C", str(dest), "rev-parse", "HEAD"], text=True
    ).strip()
    if actual != commit:
        raise RuntimeError(f"{name}: expected commit {commit}, got {actual}")
    print(f"[sources] {name} ready at {actual}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--output-dir",
        type=Path,
        default=ROOT / "build/sources",
        help="Destination directory for upstream sources",
    )
    parser.add_argument(
        "--only",
        choices=("all", "kernel", "mainline_ref", "sunuefi", "fingerprint"),
        default="all",
    )
    args = parser.parse_args()

    cfg = json.loads(CONFIG.read_text())
    keys = (
        ("kernel", "mainline_ref", "sunuefi", "fingerprint")
        if args.only == "all"
        else (args.only,)
    )
    for key in keys:
        entry = cfg[key]
        fetch_repo(entry["name"], entry["url"], entry["commit"], args.output_dir)


if __name__ == "__main__":
    sys.exit(main())
