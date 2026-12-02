# Installation Guide (Dual Boot & Single Boot)

This guide covers installing Debian 14 (Forky) + GNOME Shell Mobile on the Xiaomi Pad 8 Pro (`piano`) using [Project-SunUEFI](https://github.com/slwyts/Project-SunUEFI).

## Prerequisites

- Xiaomi Pad 8 Pro (`piano`) with an **unlocked bootloader**.
- Rooted Android (**KernelSU** or **SukiSU**).
- Back up your important Android data and stock `boot_a` partition before starting.
- Three files from your build output (`out/`):
  1. `SunUEFI-Module.zip`
  2. `esp.sparse.img`
  3. `root-debian-gnome-mobile.sparse.img`

---

## Option A: Dual Boot (Recommended — Keeps Android)

Everything can be done directly on the tablet using the SunUEFI Android assistant:

1. **Install SunUEFI Bootloader Module**:
   - Extract `SunUEFI-Module.zip` once to get `SunUEFI-Piano-<version>.zip`.
   - Open KernelSU / SukiSU → **Modules** → install `SunUEFI-Piano-<version>.zip`.
   - Press **Volume Up** when prompted to install the combined bootloader, then **Reboot**.
2. **Create Linux Partitions (`sunuefi_esp` & `sunuefi_root`)**:
   - Open KernelSU / SukiSU and tap **Open WebUI** on the SunUEFI module card.
   - Go to **Storage (存储)** → tap **Create Independent Partitions (创建独立分区)** → choose the storage size for Linux → confirm and **Reboot**.
   - *(Skip this step if `sunuefi_esp` and `sunuefi_root` already exist.)*
3. **Flash ESP & Rootfs Images**:
   - Option 1 (On Tablet): Copy `esp.sparse.img` and `root-debian-gnome-mobile.sparse.img` to the tablet, open SunUEFI WebUI → **Storage** → select both images → tap **Install Selected Images (安装所选镜像)**.
   - Option 2 (From Computer via Fastboot):
     ```bash
     adb reboot bootloader
     fastboot -s <SERIAL> -S 128M flash sunuefi_esp esp.sparse.img
     fastboot -s <SERIAL> -S 128M flash sunuefi_root root-debian-gnome-mobile.sparse.img
     fastboot -s <SERIAL> reboot
     ```
4. **Boot into Debian GNOME Shell Mobile**:
   - In SunUEFI WebUI → **Boot (启动)** → choose **UEFI** and **Linux** → tap **Save and Reboot (保存并重启)**.

---

## Option B: Single Boot (Linux-Only — Maximum Linux Storage)

Android's `userdata` partition cannot be deleted completely because Qualcomm ABL and Fastboot require it by name. Single Boot shrinks `userdata` to a 16 GiB emergency stub, creates a 512 MiB `sunuefi_esp`, and allocates all remaining storage (~445 GiB on 512 GB models / ~215 GiB on 256 GB models) to `sunuefi_root`.

> **Warning:** This erases all Android user data.

1. **Install SunUEFI Bootloader in Android first**:
   - Install `SunUEFI-Piano-<version>.zip` in KernelSU / SukiSU (press **Volume Up**), reboot Android once, and in SunUEFI WebUI → **Boot**, set the default boot preference to **UEFI → Linux**.
2. **Generate Single-Boot Partition Table on Host**:
   - With `private/partitions/` populated via `./tools/extract-private-files.sh --with-gpt`, run:
     ```bash
     ./build.sh gpt --mode single
     ```
   - This outputs verified `out/gpt-single/new-primary.bin` and `out/gpt-single/new-backup.bin`.
3. **Write Partition Table & Flash Images**:
   - Write `new-backup.bin` and `new-primary.bin` to LUN 0 from a maintenance RAM boot (or resize `userdata` to 16 GiB and create `sunuefi_esp` + `sunuefi_root`), then reboot into Fastboot (`Power + Volume Down`) and flash:
     ```bash
     fastboot -s <SERIAL> erase userdata
     fastboot -s <SERIAL> erase metadata
     fastboot -s <SERIAL> -S 128M flash sunuefi_esp esp.sparse.img
     fastboot -s <SERIAL> -S 128M flash sunuefi_root root-debian-gnome-mobile.sparse.img
     fastboot -s <SERIAL> reboot
     ```

---

## First Boot & Everyday Use

- **Auto-Resize & Auto-Login**: On first boot, `piano-grow-root.service` automatically expands the root filesystem to fill `sunuefi_root`, and GDM3 logs straight into your GNOME Shell Mobile account.
- **Enroll Fingerprint**:
  Open a terminal (Console) or Settings → System → Users and run:
  ```bash
  fprintd-enroll
  ```
  Touch the side power/fingerprint sensor repeatedly until enrollment completes. Your fingerprint will now unlock the GNOME Shell Mobile lock screen and authenticate `sudo`.
  *(If finger detection ever stops responding, delete `/var/lib/xiaomi-fingerprint/data/vendor_de/0/fpdata/gf_fdt_base.so` and retry.)*
- **Switch to Android**:
  - From Debian: run `piano-next-boot android --reboot` (or tap **Return to Android** in the app drawer).
  - At startup: use Volume Up/Down during the 3-second boot selector screen and press Power.
- **USB Developer Mode (SSH over USB cable)**:
  ```bash
  sudo piano-devmode on
  # From host PC: ssh <your-user>@192.168.88.2
  ```
- **Recovery**:
  - Hold **Power + Volume Down** to enter stock Fastboot at any time.
  - While SunUEFI is running (`fastboot devices` shows `SunUEFI-piano`), run `fastboot -s SunUEFI-piano oem ramlog` to inspect UEFI boot diagnostics if needed.
