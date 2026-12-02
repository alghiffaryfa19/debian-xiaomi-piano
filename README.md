# Debian 14 (Forky) + GNOME Shell Mobile for Xiaomi Pad 8 Pro (`piano`)

Mainline Linux 7.4-rc2 with **Debian 14 (Forky)** and **GNOME Shell Mobile 51** on the Xiaomi Pad 8 Pro (`xiaomi,piano`, Snapdragon 8 Elite / SM8750).

## Key Features

- **Distro & Desktop**: Debian 14 (`forky`) `arm64` + GNOME Shell Mobile 51 (`World/MobileShell`, Wayland, 3200×2136 @ 120 Hz, 200% scale, GDM3 auto-login enabled by default).
- **Build-Time User & Per-Unit Provisioning**: Your user account, password, touch calibration, Wi-Fi/Bluetooth MACs, sensor calibration, and fingerprint firmware are baked directly into the rootfs during the build from a private repo/folder (never exposed to public forks).
- **UEFI & Dual/Single Boot**: Powered by [Project-SunUEFI](https://github.com/slwyts/Project-SunUEFI) (`SunUEFI-Module.zip` + `systemd-boot` UKI). Supports both **Dual Boot** (alongside Android) and **Single Boot** (maximum Linux storage).
- **Kernel, Firmware & Userspace**: Adapted from [yzddmr6/xiaomipad-8pro-mainline](https://github.com/yzddmr6/xiaomipad-8pro-mainline) and [yzddmr6/linux-sm8750](https://github.com/yzddmr6/linux-sm8750).
- **Fingerprint Reader**: Integrated from [BigfootACA/xiaomi-piano-libfprint-gfpia](https://github.com/BigfootACA/xiaomi-piano-libfprint-gfpia) (`xiaomi-fp-uio` + `qcomtee-fs-supplicant` + patched `libfprint-2-2` + `fprintd` / PAM).

## Hardware Support

| Hardware | Status | Notes |
|---|---|---|
| Display | Working | 3200×2136 @ 120 Hz default (60/90/120/144 Hz supported), 200% scale |
| GPU (Adreno 830) | Working | Vulkan (Turnip) & OpenGL (Freedreno) |
| Touchscreen | Working | Novatek NT36532E (`piano-thp`), CSOT & BOE auto-detected |
| Keyboard & Trackpad | Working | Official Xiaomi magnetic keyboard, backlight, natural scroll |
| Stylus | Working | Pressure, tilt, hover, and buttons (`piano-pen-radio`) |
| Wi-Fi & Bluetooth | Working | Qualcomm WCN7860 (`ath12k` / `hci_qca`) with factory MACs |
| Audio | Working | Quad speakers (`fs19xx` + AudioReach) with orientation routing & internal mic |
| Sensors & Rotation | Working | Accelerometer, gyro, ambient light (`piano-sensors` + `iio-sensor-proxy`) |
| Cameras & Video | Working | Front/rear cameras (`piano-camerad`) & Qualcomm Iris VA-API hardware codecs |
| Power & Charging | Working | Dual battery gauge, Xiaomi MiPPS / USB-PD fast charging, suspend |
| Fingerprint | Working | Side Goodix sensor via QTEE + `libfprint` / `fprintd` (lock screen & `sudo`) |

## Quick Guides

1. **[Private Per-Unit Files (`docs/PRIVATE-FILES.md`)](docs/PRIVATE-FILES.md)** — Extract your tablet's calibration, MACs, and fingerprint blobs and store them in a private repo.
2. **[Building Images (`docs/BUILD.md`)](docs/BUILD.md)** — Build on GitHub Actions runners (recommended) or locally.
3. **[Installation (`docs/INSTALL.md`)](docs/INSTALL.md)** — Dual Boot or Single Boot installation, switching to Android, and recovery.

## Credits & License

Integration scripts in this repository are licensed under [MIT](LICENSE). See [NOTICE](NOTICE) for full upstream attributions to **yzddmr6**, **slwyts/Project-SunUEFI**, and **BigfootACA**.
