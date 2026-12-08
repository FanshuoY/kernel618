#!/bin/bash
# prepare_builtin_overlay.sh <ack-tree>
# v5 native-first stage A: keep ACK 6.18's native SM8550 drivers and add the
# PJA110 kalama compatible aliases.  No vendor clock/pinctrl/ICX/PHY tree is
# copied into ACK, so the vendor 6.11 framework ABI is not involved.
set -e
C=$(cd "$1" && pwd)
[ -d "$C/drivers" ] || { echo "prepare_builtin_overlay: $C/drivers missing"; exit 1; }

python3 "$(dirname "$0")/../tools/port_kalama_compat.py" "$C"

# A few native SM8550 drivers use qcom,sm8550-* names; keep the DT compatible
# check visible in the build log so a silently-missing alias cannot slip through.
for f in \
	drivers/clk/qcom/gcc-sm8550.c \
	drivers/clk/qcom/dispcc-sm8550.c \
	drivers/clk/qcom/tcsrcc-sm8550.c \
	drivers/pinctrl/qcom/pinctrl-sm8550.c \
	drivers/phy/qualcomm/phy-qcom-qmp-ufs.c \
	drivers/interconnect/qcom/sm8550.c; do
	grep -q 'kalama' "$C/$f" || {
		echo "prepare_builtin_overlay: $f has no kalama alias"
		exit 1
	}
done

echo "prepare_builtin_overlay: native-first aliases applied ($C)"
