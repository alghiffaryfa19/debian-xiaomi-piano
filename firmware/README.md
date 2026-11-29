# Generic Device Firmware

Generic stock firmware shared across Xiaomi Pad 8 Pro (`piano`) units is fetched during the build from the pinned [`yzddmr6/xiaomipad-8pro-mainline`](https://github.com/yzddmr6/xiaomipad-8pro-mainline) commit defined in [`config/sources.json`](../config/sources.json) and verified against its SHA-256 lock manifests (`firmware/piano-*.json`):

- **ADSP & CDSP**: `qcom/sm8750/piano/adsp.*`, `adsp_dtb.*`, `cdsp.*`, `cdsp_dtb.*`
- **Adreno 830 GPU & Zap shader**: `qcom/gen80000_sqe.fw`, `gen80000_gmu.bin`, `gen80000_aqe.fw`, `qcom/sm8750/xiaomi/piano/gen80000_zap.mbn`
- **Qualcomm Iris VPU35**: `qcom/sm8750/vpu35_4v.mbn`
- **Bluetooth (WCN7860 ROM 0x20)**: `qca/gngbtfw20.mbn`, `gngbtnv20.*`
- **Wi-Fi (WCN7860 ath12k)**: `ath12k/WCN7860/hw2.0/{amss.bin,m3.bin,aux_ucode.bin,regdb.bin,qdss.cfg,board.bin}`
- **Touchscreen (Novatek NT36532E)**: `novatek/piano/novatek_nt36532_piano_fw_{csot,boe}.bin`
- **Magnetic Keyboard (Nanosic WN8030)**: `nanosic/piano/MCU_Upgrade.bin`
- **Quad Speakers (FourSemi FS19xx & AudioReach)**: `foursemi/piano/fs19xx.fsm` + compiled `Xiaomi-Pad-8-Pro-tplg.bin`
- **Static Sensor Configurations**: `sensors/odm/*`, `sensors/vendor/*`

Per-unit data (`thp-calibration.json`, factory `sensor-registry.tar`, Bluetooth/Wi-Fi MAC addresses, and the 30 Goodix `gfpia` fingerprint TA/model files) is **not** generic firmware and is injected exclusively from your private overlay (`private/` or `PIANO_PRIVATE_REPO`).
