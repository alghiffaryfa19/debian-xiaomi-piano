# Build Guide

Images are designed to be built on **GitHub Actions** (`ubuntu-24.04-arm` native ARM64 runner) so you do not need to compile the kernel or bootstrap an ARM64 rootfs on your local machine.

---

## 1. Build on GitHub Actions (Recommended)

1. Set up your private per-unit repository and secrets as described in [PRIVATE-FILES.md](PRIVATE-FILES.md).
2. On GitHub, open the **Actions** tab → first run **Build GNOME Shell Mobile (.deb) for Debian 14 (Forky)** (publishes `gnome-mobile-51`), then run **Build Debian 14 (Forky) GNOME Shell Mobile Images** → click **Run workflow**:
   - **build_mode**: `auto` (uses your private repo secrets automatically; falls back to `generic` on forks)
   - **autologin**: `true` (logs straight into GNOME Shell Mobile; fingerprint works for lock screen and `sudo`)
   - **publish_release**: `false` (note: private builds are **never** published to public GitHub Releases to protect your unit's data)
3. Once the run finishes, download the artifact **`debian-forky-gnome-mobile-piano-private`** from the workflow summary page and decompress the images:
   ```bash
   zstd -d esp.sparse.img.zst
   zstd -d root-debian-gnome-mobile.sparse.img.zst
   sha256sum -c SHA256SUMS
   ```

This gives you the three installation files:
- `SunUEFI-Module.zip` (Project-SunUEFI v1.0.0 boot assistant & UEFI firmware)
- `esp.sparse.img` (512 MiB FAT32 4K-sector EFI System Partition with `systemd-boot` + BLS)
- `root-debian-gnome-mobile.sparse.img` (Debian 14 Forky + GNOME Shell Mobile rootfs)

---

## 2. Local Build (Optional)

On an ARM64 Debian/Ubuntu Linux host (or x86_64 with `qemu-user-static` and `aarch64-linux-gnu-gcc`):

```bash
# Put your private files in ./private/ first (or pass --generic)
./build.sh all
```

Individual stages can also be run step-by-step:

```bash
./build.sh check      # Validate scripts, JSON, and private-leak guard
./build.sh sources    # Fetch pinned upstream git repositories
./build.sh sunuefi    # Download and verify SunUEFI-Module.zip
./build.sh kernel     # Build Linux 7.4-rc2 + fingerprint DTS + xiaomi-fp-uio (.deb)
./build.sh debs       # Build Debian Forky hardware & fingerprint .deb packages
sudo -E ./build.sh rootfs
./build.sh esp
./build.sh image      # Outputs in out/
```
