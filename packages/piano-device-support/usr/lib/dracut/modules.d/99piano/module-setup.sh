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
    # Include early GPU KMS, touchscreen, and keyboard firmware in initramfs; ADSP/BT/VPU
    # load from the real rootfs after switch-root, keeping initrd small for SunUEFI DXE_Heap.
    for f in /usr/lib/firmware/qcom/gen80000_gmu.bin \
             /usr/lib/firmware/qcom/gen80000_aqe.fw \
             /usr/lib/firmware/qcom/gen80000_sqe.fw \
             /usr/lib/firmware/qcom/sm8750/xiaomi/piano/gen80000_zap.mbn \
             /usr/lib/firmware/novatek/piano/novatek_nt36532_piano_fw_csot.bin \
             /usr/lib/firmware/novatek/piano/novatek_nt36532_piano_fw_boe.bin \
             /usr/lib/firmware/nanosic/piano/MCU_Upgrade.bin; do
        [[ -e "$f" ]] && inst_simple "$f"
    done
}
