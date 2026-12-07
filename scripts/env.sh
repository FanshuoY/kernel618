# env.sh: paths and toolchain for the PJA110 build scripts (sourced).
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
C=$ROOT/src/common		# ACK 6.18
O=$ROOT/out/gki			# its build
S=$ROOT/src/soc			# OnePlus SM8850 6.18 tree + soc-sm8550.patch (kalama)
M=$ROOT/src/mods8550		# PJA110 16.0.0 vendor/oplus + vendor/qcom/opensource (5.15, Kbuild)
M5=$ROOT/src/msm8550		# PJA110 5.15 kernel tree (headers / comparison, sparse)
REF=$ROOT/ref_8550/kernel-6.18	# the reference port's helpers
J=${JOBS:-$(nproc)}

# clang: Google's clang-r584948c when scripts/get_clang.sh fetched it, else LLVM 22, else PATH
for CLANG_DIR in "$ROOT/toolchain/clang-r584948c/bin" /usr/lib/llvm-22/bin; do
	[ -x "$CLANG_DIR/clang" ] && { PATH=$CLANG_DIR:$PATH; break; }
done
if [ "${USE_CCACHE:-1}" = 1 ] && command -v ccache > /dev/null; then
	mkdir -p "$ROOT/toolchain/ccache-bin"
	ln -sfn "$(command -v ccache)" "$ROOT/toolchain/ccache-bin/clang"
	PATH=$ROOT/toolchain/ccache-bin:$PATH
	export CCACHE_BASEDIR=$ROOT CCACHE_NOHASHDIR=1 CCACHE_SLOPPINESS=time_macros,include_file_mtime,include_file_ctime
fi
export PATH
export KBUILD_BUILD_HOST=build-host KBUILD_BUILD_USER=build-user KBUILD_BUILD_VERSION=1
export KBUILD_BUILD_TIMESTAMP="Sat Dec 06 00:00:00 UTC 2026"
KMAKE=(make -C "$C" O="$O" ARCH=arm64 LLVM=1 LLVM_IAS=1 LOCALVERSION= KCPPFLAGS=-D__ANDROID_COMMON_KERNEL__)

# soc_autoconf OUT: the vendor configuration as code built outside the SoC tree must see it.
# Every build against the SoC headers needs it forced in: those headers turn functions into
# inline stubs when an option looks off.
soc_autoconf() {
	local forced=" "
	[ -f "$ROOT/out/soc-forced-opts.txt" ] && forced=" $(cut -d= -f1 "$ROOT/out/soc-forced-opts.txt" | tr '\n' ' ')"
	awk -v forced="$forced" '
	     /^#ifndef CONFIG_/ { o = $2; sub(/_MODULE$/, "", o); if (index(forced, " " o " ")) { skip = 3 } }
	     /^#ifndef CONFIG_ARCH_/ && $2 != "CONFIG_ARCH_KALAMA" { skip = 3 }
	     /^#ifndef CONFIG_DEVFREQ_GOV_QCOM_(ADRENO_TZ|GPUBW_MON)(_MODULE)?$/ { skip = 3 }
	     skip { skip--; next } { print }' "$S/gen/autoconf_vendor.h" > "$1"
	grep -q 'CONFIG_ARCH_KALAMA' "$1" || { echo "soc_autoconf: CONFIG_ARCH_KALAMA is not in the SoC configuration"; return 1; }
	local drop=" "
	[ "$2" = techpacks ] && drop=" CONFIG_OPLUS_FEATURE_MM_OSVELTE "
	awk -F= -v drop="$drop" '/^CONFIG_/ && !index(drop, " " $1 " ") { n = $1; if ($2 == "m") n = n "_MODULE"; printf "#ifndef %s\n#define %s 1\n#endif\n", n, n }' \
		"$ROOT/device/pja110/oplus-features.config" >> "$1"
}

# oplus_overlay DIR TREE: the SoC repo's include links into a sibling vendor/oplus made again
# in DIR, pointing into TREE wherever TREE has the file and DIR has nothing yet.
oplus_overlay() {
	local d=$1 t=$2 l rel
	(cd "$S" && find include -type l -lname '*vendor/oplus/*') | while read -r l; do
		rel=$(readlink "$S/$l"); rel=${rel#*vendor/oplus/}
		[ -e "$t/$rel" ] || continue
		[ -e "$d/${l#include/}" ] && continue
		mkdir -p "$d/$(dirname "${l#include/}")"
		ln -sfn "$t/$rel" "$d/${l#include/}"
	done
	for l in soc/oplus/system/oplus_project.h:kernel/boot/include/oplus_project.h \
		soc/oplus/system/oplus_project_data_ocdt.h:kernel/boot/include/oplus_project_data_ocdt.h \
		soc/oplus/system/oplus_midplat.h:kernel/boot/include/oplus_midplat.h \
		linux/geas_ctrl.h:kernel/cpu/game_opt/geas_ctrl.h; do
		[ -e "$t/${l#*:}" ] && [ ! -e "$d/${l%%:*}" ] || continue
		mkdir -p "$d/$(dirname "${l%%:*}")"
		ln -sfn "$t/${l#*:}" "$d/${l%%:*}"
	done
}
