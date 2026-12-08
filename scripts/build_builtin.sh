#!/bin/bash
# build_builtin.sh: ACK 6.18 native SM8550 drivers + PJA110 compatible aliases -> out/builtin/Image.
# Stage A of v5: boot-critical drivers are =y; no PJA110 5.15 external modules are built.
set -e
. "$(dirname "$0")/env.sh"
C=$ROOT/src/common
O=$ROOT/out/builtin
mkdir -p "$ROOT/out" "$O"
rm -f "$O/Image" "$O/.config" "$O/System.map" "$O/include/config/kernel.release"

# ACK already contains the SM8550 GCC/DISPCC/TCSRCC/TLMM/UFS/PHY/ICX drivers.
# Only their of_match tables need the kalama compatible aliases.
bash "$ROOT/scripts/prepare_builtin_overlay.sh" "$C"

bash "$ROOT/tools/config_builtin.sh" "$C" "$O"

start=$(date +%s)
make -C "$C" O="$O" ARCH=arm64 LLVM=1 LLVM_IAS=1 \
	KCPPFLAGS=-D__ANDROID_COMMON_KERNEL__ \
	-j"$J" -k Image > "$ROOT/out/builtin-build.log" 2>&1 || {
	grep -E ': (fatal )?error: |\*\*\* ' "$ROOT/out/builtin-build.log" | head -80
	echo "build_builtin: FAILED after $(( $(date +%s) - start )) s"
	exit 1
}
cp -f "$O/arch/arm64/boot/Image" "$O/Image"
grep -qE '^6\.18\.[0-9]+-pja110\.BUILTIN\+?$' "$O/include/config/kernel.release" \
	|| { echo "build_builtin: kernel release is $(cat "$O/include/config/kernel.release" 2>/dev/null)"; exit 1; }
echo "build_builtin: built in $(( $(date +%s) - start )) s: $(cat "$O/include/config/kernel.release"), \
Image $(stat -c %s "$O/Image") bytes, $(grep -c ' warning: ' "$ROOT/out/builtin-build.log" || true) warnings"
