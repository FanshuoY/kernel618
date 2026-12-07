#!/bin/bash
# fetch.sh: every source input at a pinned revision (shallow), into src/ and ref_8550/.
# PJA110 (OnePlus Ace 2 Pro, SM8550/kalama), GKI-first route.
# Idempotent: an input already at the pinned commit is left alone.
set -e
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

# path | url | revision
INPUTS=(
	# ACK 6.18.32 -- same base as OP13, known to build the kalama SoC modules
	"src/common|https://android.googlesource.com/kernel/common|ff4a6c3bb0f471a9dd186293a47b62c83829b97d"
	# the reference 6.18 port for SM8550: soc-sm8550.patch + k618_* helpers
	"ref_8550|https://github.com/JiaqiLi404/android_kernel_618_for_sm8550.git|c3956156ce7c4193c451dfda531fad72d35bfebb"
	# OnePlus SM8850 6.18 vendor tree; soc-sm8550.patch turns its SoC support into kalama
	"src/soc|https://github.com/OnePlusOSS/android_kernel_oneplus_sm8850.git|fc30e54174d254ff7f33622a9278e4435f6718d2"
	# PJA110's own 16.0.0 module/device tree (5.15.180, Kbuild/Android.mk)
	"src/mods8550|https://github.com/OnePlusOSS/android_kernel_modules_and_devicetree_oneplus_sm8550.git|de57127e10013d7269e791b43b8fce6718896e70"
	# PJA110's own 5.15 kernel tree (headers and comparison; sparse)
	"src/msm8550|https://github.com/OnePlusOSS/android_kernel_oneplus_sm8550.git|30483bd5380464b2fcdec9d5002ba4e4086620a0"
	# optional 6.6 fallback for drivers absent from the 5.15 tree
	"src/mods8750|https://github.com/OnePlusOSS/android_kernel_modules_and_devicetree_oneplus_sm8750.git|d50b305f7da9e14715a25120a4ac7b1a4b8b97c3"
	"src/mkbootimg|https://android.googlesource.com/platform/system/tools/mkbootimg|f5c284e8998dd8a085cf027bb518b6c2b84cf744"
	# Qualcomm touch-drivers techpack (qts, st_fts, focaltech, goodix, atmel)
	"src/touch-drivers|https://git.codelinaro.org/clo/la/platform/vendor/opensource/touch-drivers.git|f76c4b66c30efea9b43a604143bbbec6b75089c4"
)

fetch() {
	local path=$1 url=$2 rev=$3
	if [ -d "$path/.git" ] && [ "$(git -C "$path" rev-parse -q --verify HEAD)" = "$rev" ]; then
		echo "$path: present ($(git -C "$path" rev-parse --short HEAD))"
		return
	fi
	mkdir -p "$path"
	git -C "$path" init -q
	git -C "$path" remote remove origin 2> /dev/null || true
	git -C "$path" remote add origin "$url"
	git -C "$path" fetch -q --depth 1 --no-tags origin "$rev"
	git -C "$path" -c advice.detachedHead=false checkout -q --force FETCH_HEAD
	echo "$path: $(git -C "$path" rev-parse --short HEAD)"
}

# sparse checkout: only the directories the port needs (the whole trees are 1-2 GB)
fetch_sparse() {
	local path=$1 url=$2 rev=$3 dirs=$4
	if [ -d "$path/.git" ] && [ "$(git -C "$path" rev-parse -q --verify HEAD)" = "$rev" ]; then
		echo "$path: present ($(git -C "$path" rev-parse --short HEAD), sparse)"
		return
	fi
	mkdir -p "$path"
	git -C "$path" init -q
	git -C "$path" remote remove origin 2> /dev/null || true
	git -C "$path" remote add origin "$url"
	git -C "$path" sparse-checkout init --no-cone
	# shellcheck disable=SC2086
	git -C "$path" sparse-checkout set $dirs
	git -C "$path" fetch -q --depth 1 --no-tags --filter=blob:none origin "$rev"
	git -C "$path" -c advice.detachedHead=false checkout -q --force FETCH_HEAD
	echo "$path: $(git -C "$path" rev-parse --short HEAD) (sparse)"
}

# KernelSU: BakaSU at a pinned commit. Its Kbuild reads the version code from
# `git rev-list --count HEAD`, so keep the history (blobless).
KSU_URL=https://github.com/Baka-SU/BakaSU.git
KSU_REV=57b2db6076f439cfd489f14576444e8f0f2f0a25
fetch_ksu() {
	local path=src/KernelSU
	if [ "$(git -C "$path" rev-parse -q --verify HEAD 2> /dev/null)" = "$KSU_REV" ]; then
		echo "$path: present ($(git -C "$path" rev-parse --short HEAD))"
		return
	fi
	if [ ! -d "$path/.git" ]; then
		git clone -q --filter=blob:none --no-checkout "$KSU_URL" "$path"
	else
		git -C "$path" fetch -q --tags --filter=blob:none origin
	fi
	git -C "$path" -c advice.detachedHead=false checkout -q "$KSU_REV"
	echo "$path: $(git -C "$path" rev-parse --short HEAD) (version code $((30000 + $(git -C "$path" rev-list --count HEAD) + 700)))"
}

# PJA110 5.15 tree: headers, board files and the few drivers the 6.18 SoC tree lacks.
MSM8550_DIRS="/include /drivers/soc /drivers/clk/qcom /drivers/pinctrl/qcom
	/drivers/interconnect/qcom /drivers/phy/qualcomm /drivers/ufs /drivers/scsi/ufs
	/drivers/usb/dwc3 /drivers/gpu/drm/msm /drivers/media/platform/qcom /kernel/sched
	/arch/arm64 /drivers/iommu /drivers/mmc /drivers/nvme /drivers/nvmem
	/drivers/regulator /drivers/spmi /drivers/thermal /drivers/hwspinlock
	/drivers/firmware /drivers/mailbox /drivers/power /drivers/rtc /drivers/slimbus
	/drivers/virt /drivers/dma-buf /drivers/irqchip /drivers/cpufreq /net/qrtr
	/drivers/base /drivers/mfd /drivers/bus /drivers/extcon"
# 6.6 fallback drivers
MSM8750_DIRS="/vendor/oplus /include /drivers/soc/qcom/dcvs /drivers/leds/fan
	/drivers/leds/aw210xx /drivers/regulator/camera_aw37004 /drivers/thermal/qcom
	/drivers/clk/qcom /drivers/pinctrl/qcom /drivers/interconnect/qcom
	/drivers/phy/qualcomm /drivers/firmware/arm_scmi /kernel/sched/walt"

pids=()
for item in "${INPUTS[@]}"; do
	IFS='|' read -r path url rev <<< "$item"
	case "$path" in
		src/msm8550) fetch_sparse "$path" "$url" "$rev" "$MSM8550_DIRS" & ;;
		src/mods8550) fetch_sparse "$path" "$url" "$rev" "/vendor/oplus /vendor/qcom/opensource" & ;;
		src/mods8750) fetch_sparse "$path" "$url" "$rev" "$MSM8750_DIRS" & ;;
		*) fetch "$path" "$url" "$rev" & ;;
	esac
	pids+=($!)
done
fetch_ksu & pids+=($!)
for p in "${pids[@]}"; do wait "$p"; done

# apply the reference's kalama integration to the SM8850 SoC tree
SOC=src/soc
want=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["target_tree"])' ref_8550/provenance/soc-baseline.json)
if [ "$(git -C "$SOC" log -1 --format=%s 2> /dev/null)" != "Apply reference 6.18 SoC integration" ]; then
	git -C "$SOC" apply --index --whitespace=nowarn "$ROOT/ref_8550/patches/soc-sm8550.patch"
	[ "$(git -C "$SOC" write-tree)" = "$want" ] || { echo "fetch: SoC tree differs from the reference ($(git -C "$SOC" write-tree) != $want)"; exit 1; }
	git -C "$SOC" -c user.name=pja110-port -c user.email=pja110-port@localhost commit -q -m "Apply reference 6.18 SoC integration"
fi
echo "src/soc: reference integration $(git -C "$SOC" rev-parse --short HEAD) (tree $want)"

# OnePlus' SoC headers link into a sibling vendor/oplus; point it at the PJA110 module tree
mkdir -p vendor
ln -sfn ../src/mods8550/vendor/oplus vendor/oplus
echo "vendor/oplus -> $(readlink vendor/oplus)"
