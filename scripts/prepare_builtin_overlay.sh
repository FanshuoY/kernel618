#!/bin/bash
# prepare_builtin_overlay.sh <soc-tree> <ack-tree>
# v4 stage A: merge the 6.18-native kalama SoC drivers from src/soc into ACK src/common.
# Only driver subtrees and missing headers are overlaid; ACK core (kernel/mm/fs/...) is untouched.
set -e
S=$(cd "$1" && pwd)
C=$(cd "$2" && pwd)
[ -d "$S/drivers" ] || { echo "prepare_builtin_overlay: $S/drivers missing"; exit 1; }
[ -d "$C/drivers" ] || { echo "prepare_builtin_overlay: $C/drivers missing"; exit 1; }

# Only the four trees that actually carry kalama code.  The rest of the boot
# path (UFS host, IOMMU, RPMh regulator, SPMI, MMC, DWC3) stays ACK 6.18 so we
# do not replace working 6.18 drivers with 6.11 vendor copies.
DIRS="drivers/clk/qcom
	drivers/pinctrl/qcom
	drivers/interconnect/qcom
	drivers/phy/qualcomm"

for d in $DIRS; do
	[ -d "$S/$d" ] || { echo "prepare_builtin_overlay: skip missing $d"; continue; }
	mkdir -p "$C/$d"
	# Keep ACK 6.18's common clock/pinctrl/interconnect/PHY framework and only
	# add the kalama files that ACK does not have.
	cp -a -n "$S/$d/." "$C/$d/"
	echo "overlay: $d"
done

# Kconfig/Makefile are never overwritten by the -n copy; merge only the kalama
# entries.  This is the difference between "files landed" and "Kbuild sees them".
MERGE=$(cd "$(dirname "$0")/.." && pwd)/tools/merge_soc_kconfig.py
python3 "$MERGE" "$S/drivers/clk/qcom/Kconfig" "$C/drivers/clk/qcom/Kconfig" \
	SM_GCC_KALAMA SM_CAMCC_KALAMA SM_DISPCC_KALAMA SM_GPUCC_KALAMA \
	SM_TCSRCC_KALAMA SM_VIDEOCC_KALAMA SM_DEBUGCC_KALAMA
python3 "$MERGE" "$S/drivers/pinctrl/qcom/Kconfig" "$C/drivers/pinctrl/qcom/Kconfig" \
	PINCTRL_KALAMA
python3 "$MERGE" "$S/drivers/interconnect/qcom/Kconfig" "$C/drivers/interconnect/qcom/Kconfig" \
	INTERCONNECT_QCOM_KALAMA
python3 "$MERGE" "$S/drivers/phy/qualcomm/Kconfig" "$C/drivers/phy/qualcomm/Kconfig" \
	PHY_QCOM_UFS_V4_KALAMA

# pinctrl-kalama.c is a 5.15/6.11 file; ACK 6.18 changed msm_pingroup and
# removed the QUP-I3C side table.  Port it once after the overlay.
python3 "$(dirname "$0")/../tools/port_pinctrl_kalama.py" \
	"$C/drivers/pinctrl/qcom/pinctrl-kalama.c"

# Vendor clock sources carry clk_regmap.vdd_data and clk_rcg2.flags; ACK 6.18
# uses the mainline structures.  Add the harmless vdd_data tail and translate
# the RCG fields before the first compile.
python3 "$(dirname "$0")/../tools/port_kalama_clocks.py" "$C/drivers/clk/qcom"

# src/soc is a Kleaf tree: its driver dirs have modules.bzl, not Makefiles.  ACK's
# Makefile survives the overlay, so append the kalama objects explicitly.
append_makefile() {
	f=$1; shift
	[ -f "$f" ] || { echo "prepare_builtin_overlay: missing $f"; return; }
	for line in "$@"; do
		grep -qF "$line" "$f" || printf '%s\n' "$line" >> "$f"
	done
}
append_makefile "$C/drivers/clk/qcom/Makefile" \
	'obj-$(CONFIG_SM_GCC_KALAMA) += gcc-kalama.o' \
	'obj-$(CONFIG_SM_CAMCC_KALAMA) += camcc-kalama.o' \
	'obj-$(CONFIG_SM_DISPCC_KALAMA) += dispcc-kalama.o' \
	'obj-$(CONFIG_SM_GPUCC_KALAMA) += gpucc-kalama.o' \
	'obj-$(CONFIG_SM_TCSRCC_KALAMA) += tcsrcc-kalama.o' \
	'obj-$(CONFIG_SM_VIDEOCC_KALAMA) += videocc-kalama.o' \
	'obj-$(CONFIG_SM_DEBUGCC_KALAMA) += debugcc-kalama.o'
append_makefile "$C/drivers/pinctrl/qcom/Makefile" \
	'obj-$(CONFIG_PINCTRL_KALAMA) += pinctrl-kalama.o'
append_makefile "$C/drivers/interconnect/qcom/Makefile" \
	'obj-$(CONFIG_INTERCONNECT_QCOM_KALAMA) += kalama.o'
append_makefile "$C/drivers/phy/qualcomm/Makefile" \
	'obj-$(CONFIG_PHY_QCOM_UFS_V4_KALAMA) += phy-qcom-ufs-qmp-v4-kalama.o'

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
