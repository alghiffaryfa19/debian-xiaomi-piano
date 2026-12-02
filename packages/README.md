# Debian 14 (Forky) Hardware & Desktop Integration Packages

`tools/build-debs.sh` builds the following `.deb` packages for `arm64` from the pinned upstream sources in `build/sources/` merged with the Debian- & SunUEFI-specific overrides in this directory:

| Package | Upstream Source | Description |
|---|---|---|
| `piano-local-firmware` | `yzddmr6/xiaomipad-8pro-mainline` (`firmware/`, `device/audio/`) | Stock ADSP, CDSP, Adreno 830 GPU/Zap, Iris VPU35, WCN7860 BT/Wi-Fi, Novatek touch, Nanosic keyboard, FS19xx speaker firmware, static sensor configs, and AudioReach topologies |
| `piano-device-support` | `yzddmr6/xiaomipad-8pro-mainline` + `packages/piano-device-support/` | Udev rules (adapted for `sunuefi_esp`/`sunuefi_root`), `piano-thp` service, `bluetooth-address`, `piano-pen-radio`, charging policy, USB NCM devmode (`192.168.88.2`), ALSA UCM2, `piano-grow-root.service`, and dracut config |
| `piano-thp` | `yzddmr6/xiaomipad-8pro-mainline` (`device/piano-thp/`) | Userspace THP touchscreen processor for Novatek NT36532E |
| `piano-sensors` & `piano-iio-sensor-proxy` | `yzddmr6/xiaomipad-8pro-mainline` (`device/sensors/`) | `hexagonrpcd`, `libssc`, and patched `iio-sensor-proxy` for accelerometer, gyroscope, and ambient light sensor |
| `piano-camerad` & `piano-iris-vaapi` | `yzddmr6/xiaomipad-8pro-mainline` (`device/camera/`, `device/video/iris-vaapi/`) | Front/rear camera daemon and Qualcomm Iris V4L2 VA-API hardware video acceleration |
| `piano-mesa` | `yzddmr6/xiaomipad-8pro-mainline` (`mesa/`) | Adreno 830 Turnip (Vulkan) and Freedreno (OpenGL) Mesa packages |
| `piano-fingerprint` | `BigfootACA/xiaomi-piano-libfprint-gfpia` + `packages/piano-fingerprint/` | `qcomtee-fs-supplicant`, `xiaomi-fingerprint-supplicant.service`, `libfprint-2-2` (`1:1.94.100+piano1` with `xiaomi_piano` driver), `fprintd` drop-in, and module autoload config |
| `piano-sunuefi-tools` | `slwyts/Project-SunUEFI` (`linux/userspace/`) | `piano-next-boot`, `piano-next-boot-helper`, Polkit policy, and desktop entries (`Return to Android`, `UEFI Boot Menu`) |
| `piano-gnome-mobile` | `packages/piano-gnome-mobile/` | GDM3 Wayland + `20-native-kms.conf`, dconf defaults (200% scale, auto-rotation, touchpad natural scroll), `monitors.xml` (3200x2136 @ 120Hz), ALSA UCM2, PipeWire 4-speaker upmix |
