#!/bin/bash
# config_gki.sh <kernel src> <out dir> [make args...]: gki_defconfig plus what PJA110 needs.
set -e
C=$(cd "$1" && pwd); O=$2; shift 2
mkdir -p "$O"; O=$(cd "$O" && pwd)
M="make -C $C O=$O ARCH=arm64 LLVM=1 LLVM_IAS=1 $*"
$M gki_defconfig > "$O/../gki-config.log" 2>&1

KNAME=-pja110.GKI618
# kernel-own modules PJA110's stock second stage loads that gki_defconfig lacks.
# Keep this list conservative: every entry must be a real symbol in 6.18; the loop below fails loudly.
GKI_MODS="MTD MTD_BLKDEVS MTD_BLOCK MTD_OOPS MTD_BLOCK2MTD MTD_OF_PARTS
	  QCOM_PMIC_GLINK UCSI_PMIC_GLINK USB_EHSET_TEST_FIXTURE IR_SPI IIO_BUFFER_CB
	  TLS PTP_1588_CLOCK_KVM DRM_LONTIUM_LT9611UXC COMMON_CLK_SCMI"
# PJA110 extras: optional on the first run (symbol names may differ in 6.18); warn, do not fail.
OPT_MODS="NVME_CORE BLK_DEV_NVME SG SLIMBUS SLIM_QCOM_NGD_CTRL
	  RTC_DRV_PM8XXX PWM_QTI_LPG LEDS_QTI_FLASH LEDS_QTI_TRI_LED
	  LEDS_QPNP_VIBRATOR_LDO REGMAP_SPMI NVMEM_QCOM_QFPROM NVMEM_QCOM_SPMI_SDAM
	  QCOM_SPMI_ADC5_GEN3 QCOM_SPMI_TEMP_ALARM QCOM_VADC_COMMON QCOM_SPMI_PMIC
	  SPMI_PMIC_ARB SPMI_PMIC_ARB_DEBUG"
GKI_SELECTED="SND_SOC_HDMI_CODEC"

args=""
for c in $GKI_MODS $OPT_MODS; do args="$args -m $c"; done

# MEMCG_V1: PJA110 boots with androidboot.memcg=1; ColorOS mounts the v1 memory cgroup.
# STATIC_USERMODEHELPER off: the reference's batch module loader is a usermode helper.
# Debug info/BTF as the stock kernel; SHA-256 module signatures.
$C/scripts/config --file "$O/.config" $args -d STATIC_USERMODEHELPER \
	-e DEBUG_INFO_BTF -e MODULE_ALLOW_BTF_MISMATCH -e MEMCG_V1 \
	-e RUST -e GENDWARFKSYMS -d MODULE_SIG_SHA1 -e MODULE_SIG_SHA256 --set-val LOG_BUF_SHIFT 18 \
	--set-str LOCALVERSION "$KNAME" -d LOCALVERSION_AUTO
$M olddefconfig >> "$O/../gki-config.log" 2>&1

for c in MEMCG_V1 RUST ASHMEM GENDWARFKSYMS DEBUG_INFO_DWARF5 DEBUG_INFO_BTF \
	MODULE_ALLOW_BTF_MISMATCH MODULE_SIG_SHA256; do
	grep -q "^CONFIG_$c=y" "$O/.config" || { echo "config_gki: CONFIG_$c did not take"; exit 1; }
done
for c in $GKI_MODS; do
	grep -q "^CONFIG_$c=m" "$O/.config" || { echo "config_gki: CONFIG_$c=m did not take"; exit 1; }
done
for c in $OPT_MODS; do
	grep -q "^CONFIG_$c=m" "$O/.config" || echo "config_gki: optional CONFIG_$c=m not available (ignored)"
done
for c in $GKI_SELECTED; do
	grep -qE "^CONFIG_$c=[ym]" "$O/.config" || { echo "config_gki: CONFIG_$c did not take"; exit 1; }
done
grep -q '^# CONFIG_STATIC_USERMODEHELPER is not set' "$O/.config" || { echo "config_gki: STATIC_USERMODEHELPER still on"; exit 1; }
echo "config_gki: ok ($(grep '^CONFIG_MODULE_SIG_HASH' "$O/.config"))"
