#!/bin/bash
# prepare_builtin_overlay.sh <soc-tree> <ack-tree>
# v4 stage A: merge the 6.18-native kalama SoC drivers from src/soc into ACK src/common.
# Only driver subtrees and missing headers are overlaid; ACK core (kernel/mm/fs/...) is untouched.
set -e
S=$(cd "$1" && pwd)
C=$(cd "$2" && pwd)
[ -d "$S/drivers" ] || { echo "prepare_builtin_overlay: $S/drivers missing"; exit 1; }
[ -d "$C/drivers" ] || { echo "prepare_builtin_overlay: $C/drivers missing"; exit 1; }

# SoC driver directories that carry the kalama code; ACK has older/generic versions.
DIRS="drivers/clk/qcom
	drivers/pinctrl/qcom
	drivers/interconnect/qcom
	drivers/phy/qualcomm
	drivers/ufs
	drivers/iommu
	drivers/regulator
	drivers/spmi
	drivers/soc/qcom
	drivers/mailbox
	drivers/firmware
	drivers/thermal
	drivers/nvmem
	drivers/mmc/host
	drivers/usb/dwc3
	drivers/power/reset
	drivers/rtc
	drivers/hwspinlock
	drivers/mfd
	drivers/base/regmap
	net/qrtr"

for d in $DIRS; do
	[ -d "$S/$d" ] || { echo "prepare_builtin_overlay: skip missing $d"; continue; }
	mkdir -p "$C/$d"
	cp -a "$S/$d/." "$C/$d/"
	echo "overlay: $d"
done

# vendor headers are included as <soc/qcom/...>, <linux/...>; add only files ACK lacks.
if [ -d "$S/include" ]; then
	mkdir -p "$C/include"
	cp -a -n "$S/include/." "$C/include/" 2>/dev/null || true
fi
if [ -d "$S/arch/arm64/include" ]; then
	mkdir -p "$C/arch/arm64/include"
	cp -a -n "$S/arch/arm64/include/." "$C/arch/arm64/include/" 2>/dev/null || true
fi

# The ACK tree has no ARCH_KALAMA platform symbol; append it if absent.
if ! grep -q 'config ARCH_KALAMA' "$C/arch/arm64/Kconfig.platforms"; then
	cat >> "$C/arch/arm64/Kconfig.platforms" <<'EOF'

config ARCH_KALAMA
	bool "Enable support for Qualcomm Technologies, Inc. Kalama"
	depends on ARCH_QCOM
	help
	  This enables support for Qualcomm Technologies, Inc. Kalama
	  chipset (SM8550).
EOF
fi

# src/soc has OnePlus' unpublished power/oplus Kconfig hook; keep it out of the ACK build.
for f in Kconfig.msm Kconfig.oplus Kconfig.qtvm; do
	[ -f "$S/$f" ] && cp -f "$S/$f" "$C/$f"
done
if [ -f "$C/Kconfig.msm" ]; then
	sed -i '/drivers\/power\/oplus\/Kconfig/d' "$C/Kconfig.msm"
fi
# Kconfig.msm is OnePlus' aggregator; ACK already sources the per-directory
# Kconfigs, so do not source it again (it would duplicate symbols).
if [ -f "$C/Kconfig.msm" ]; then
	sed -i '/drivers\/power\/oplus\/Kconfig/d' "$C/Kconfig.msm"
fi

echo "prepare_builtin_overlay: done ($S -> $C)"
