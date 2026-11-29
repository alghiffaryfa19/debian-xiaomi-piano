# Private Per-Unit Files Guide

Each Xiaomi Pad 8 Pro (`piano`) has unit-specific calibration, MAC addresses, and proprietary fingerprint TA blobs. This project keeps those files in a separate **private repository** (or local `.gitignore`d `private/` folder) and injects them automatically during the rootfs/ESP build.

If someone forks this public repository, they cannot access your private repo or secrets; their fork automatically builds in `--generic` mode.

---

## 1. Extract Files from Your Tablet

Connect your tablet (running rooted stock Android with USB debugging enabled) to a Linux computer and run:

```bash
./tools/extract-private-files.sh --serial <ADB_SERIAL> --with-gpt
```

This creates the `private/` directory with all required files:

| Path in `private/` | Installed Location in Rootfs / ESP | Purpose |
|---|---|---|
| `build.env` | Build-time user setup | Sets `PIANO_USER`, `PIANO_PASSWORD_HASH`, `PIANO_HOSTNAME`, `PIANO_TIMEZONE`, `PIANO_AUTOLOGIN` |
| `device/thp-calibration.json` | `/etc/piano/thp-calibration.json` (`0600`) | Touchscreen calibration (supports optional top-level `"invert_y": true` or `false` to flip vertical touch axis) |
| `device/bluetooth-address` | `/etc/piano/bluetooth-address` + DTB `local-bd-address` | Factory Bluetooth MAC address |
| `device/wlan-address` | `/etc/piano/wlan-address` + DTB `local-mac-address` | Factory Wi-Fi MAC address |
| `device/sensor-registry.tar` | `/usr/share/piano/sensors/registry-private/` | Factory sensor & ADSP calibration |
| `fingerprint/piano-fp/*` (30 files) | `/usr/lib/firmware/qcom/sm8750/xiaomi/piano-fp/` | Goodix `gfpia` TA (`gfpia.mdt`, `.b00..b08`) + 20 generated model payloads |
| `partitions/lun0-*` | Used offline by `tools/build-gpt.sh` | LUN 0 GPT backup (used only if building a Single Boot partition table) |

---

## 2. Configure Your User & Password

Edit `private/build.env`:

```bash
PIANO_USER="fauzan"
# Generate hash with: openssl passwd -6 'your-secret-password'
PIANO_PASSWORD_HASH='$6$...'
PIANO_HOSTNAME="piano-debian"
PIANO_TIMEZONE="Asia/Jakarta"
PIANO_AUTOLOGIN="true"
```

---

## 3. Store in a Private GitHub Repository (for GitHub Actions Build)

1. Create a new **Private** repository on GitHub (for example `your-username/piano-private`).
2. Push the contents of `private/` to that private repository:
   ```bash
   cd private
   git init -b main
   git add .
   git commit -m "Add unit private files"
   git remote add origin https://github.com/<your-username>/piano-private.git
   git push -u origin main
   ```
3. In your **public** `debian-xiaomi-piano` repository on GitHub, go to **Settings → Secrets and variables → Actions** and add:
   - `PIANO_PRIVATE_REPO`: `https://github.com/<your-username>/piano-private.git`
   - `PIANO_PRIVATE_TOKEN`: A Fine-Grained Personal Access Token with **Contents: Read-only** access to `piano-private`.
   - *(Optional)* `PIANO_USER` and `PIANO_PASSWORD_HASH` if you prefer keeping credentials in GitHub Secrets instead of `build.env`.
