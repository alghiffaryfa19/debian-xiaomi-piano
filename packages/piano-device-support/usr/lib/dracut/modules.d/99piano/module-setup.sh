#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
check() { [[ -f /etc/piano/layout.json ]]; }
depends() { echo systemd; }
installkernel() {
    instmods nvmem_qcom-spmi-sdam nvmem-reboot-mode \
             arm_smmu pinctrl_sm8750 qcom_cpucp_mbox \
             phy_qcom_qmp_ufs ufs_qcom
}
install() {
    inst_multiple /bin/sh mount mkdir tr grep od awk readlink sleep sync modprobe systemctl
    inst_simple /usr/libexec/piano/piano-physical-platform
    rm -f "$initdir/init"
    inst_simple "$moddir/init" /init
    # Include built-in A830 GPU, ADSP (required by Audio, USB Type-C PD/DisplayPort pmic_glink,
    # battery/charger, and sensors), Bluetooth, touchscreen, and keyboard firmware in initramfs.
    # Omit CDSP firmware from initramfs so CDSP does not enter a crash loop and keeps initrd compact.
    for f in /usr/lib/firmware/qcom/gen80000_gmu.bin \
             /usr/lib/firmware/qcom/gen80000_aqe.fw \
             /usr/lib/firmware/qcom/gen80000_sqe.fw \
             /usr/lib/firmware/qcom/sm8750/xiaomi/piano/gen80000_zap.mbn \
             /usr/lib/firmware/qcom/sm8750/vpu35_4v.mbn \
             /usr/lib/firmware/novatek/piano/novatek_nt36532_piano_fw_csot.bin \
             /usr/lib/firmware/novatek/piano/novatek_nt36532_piano_fw_boe.bin \
             /usr/lib/firmware/nanosic/piano/MCU_Upgrade.bin \
             /usr/lib/firmware/qca/gngbtfw20.mbn \
             /usr/lib/firmware/qca/gngbtnv20.* \
             /usr/lib/firmware/qcom/sm8750/piano/adsp.* \
             /usr/lib/firmware/qcom/sm8750/piano/adsp_dtb.*; do
        [[ -e "$f" ]] && inst_simple "$f"
    done
}
