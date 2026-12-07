#!/bin/bash
# build_vendor_kbuild.sh [first|second|all]
#
# PJA110's 5.15 vendor tree is Kbuild/Android.mk based (not Bazel). Build each
# module directory out of tree against out/gki, in retry passes so that symbols
# exported by a later directory become available to an earlier one.
#
# Inputs:
#   analysis/pja110/module_source_map.csv   (scripts/map_modules.py)
#   out/gki/Module.symvers                  (scripts/build_gki.sh)
# Outputs:
#   out/vendor-<stage>/*.ko
#   out/vendor-<stage>/Module.symvers       (combined)
#   out/vendor-<stage>-built.txt
#   out/vendor-<stage>-failed.txt
set -e
. "$(dirname "$0")/env.sh"
STAGE=${1:-first}
case "$STAGE" in first|second|all) ;; *) echo "usage: $0 [first|second|all]"; exit 2 ;; esac
CSV=$ROOT/analysis/pja110/module_source_map.csv
[ -f "$CSV" ] || { echo "build_vendor_kbuild: missing $CSV (run scripts/map_modules.py first)"; exit 1; }
[ -f "$O/Module.symvers" ] || { echo "build_vendor_kbuild: build the kernel first (scripts/build_gki.sh)"; exit 1; }

OUT=$ROOT/out/vendor-$STAGE
LOG=$OUT/logs
rm -rf "$OUT"; mkdir -p "$OUT" "$LOG"
: > "$OUT/Module.symvers"
: > "$OUT/failed.txt"

# the vendor trees must look like they are inside the kernel tree: their Kbuild
# files use $(srctree)/vendor/... includes
mkdir -p "$C/vendor"
ln -sfn "$M/vendor/oplus" "$C/vendor/oplus"
ln -sfn "$M/vendor/qcom" "$C/vendor/qcom"

# The 5.15 vendor sources include headers as <soc/oplus/...>, <linux/qcom_scm.h>,
# <linux/ipc_logging.h>, etc. Those live in the 5.15 kernel tree's include/ and in
# vendor/oplus/kernel/*/include, not in ACK 6.18. Build a small include overlay
# instead of patching every include line.
INC=$OUT/include
mkdir -p "$INC"
oplus_overlay "$INC" "$M/vendor/oplus" || true
for pair in \
	"soc/oplus/boot:kernel/boot/include" \
	"soc/oplus/system:kernel/boot/include" \
	"soc/oplus/dfr:kernel/dfr/include"; do
	src=$M/vendor/oplus/${pair#*:}
	[ -d "$src" ] || continue
	dst=$INC/${pair%%:*}
	mkdir -p "$(dirname "$dst")"
	rm -rf "$dst"
	ln -sfn "$src" "$dst"
done
mkdir -p "$INC/asm"
printf '#include <linux/unaligned.h>\n' > "$INC/asm/unaligned.h"

INC_FLAGS="-I$INC"
if [ -d "$M5/include" ]; then
	INC_FLAGS="$INC_FLAGS -I$M5/include -I$M5/arch/arm64/include"
fi
KCFLAGS_BASE="-D__ANDROID_COMMON_KERNEL__ -Wno-error $INC_FLAGS"

# unique source dirs for this stage, in CSV order; tree|dir
mapfile -t DIRS < <(python3 - "$CSV" "$STAGE" <<'PY'
import csv, sys
stage = sys.argv[2]
seen = set()
skipped = 0
for r in csv.DictReader(open(sys.argv[1])):
    if r["status"] != "mapped" or not r["source_dir"]:
        continue
    tree_raw = r.get("tree", "") or "mods"
    # map_modules.py emits mods8550 / msm8550 / soc; older CSVs emit mods
    tree = {"mods": "mods", "mods8550": "mods",
            "msm": "msm", "msm8550": "msm"}.get(tree_raw, tree_raw)
    # soc (SM8850 Bazel tree) needs its own generator; this stage builds
    # mods (PJA110 vendor modules) and msm (PJA110 5.15 kernel modules)
    if tree not in ("mods", "msm"):
        skipped += 1
        continue
    if stage == "first" and r["first_stage"].lower() != "true":
        continue
    if stage == "second" and r["second_stage"].lower() != "true":
        continue
    key = f"{tree}|{r['source_dir']}"
    if key not in seen:
        seen.add(key)
        print(key)
print(f"# skipped_non_mods_msm={skipped}", file=sys.stderr)
PY
)
echo "build_vendor_kbuild: stage=$STAGE, ${#DIRS[@]} source dirs"

declare -A DONE
built=0
for pass in 1 2 3 4 5; do
	progress=0
	for entry in "${DIRS[@]}"; do
		[ -n "${DONE[$entry]:-}" ] && continue
		tree=${entry%%|*}
		dir=${entry#*|}
		if [ "$tree" = "msm" ]; then
			SRC="$M5/$dir"
			MARG="$SRC"
		else
			SRC="$C/$dir"
			MARG="$dir"
		fi
		[ -f "$SRC/Makefile" ] || [ -f "$SRC/Kbuild" ] || {
			echo "no Makefile/Kbuild: $entry" >> "$OUT/failed.txt"
			DONE[$entry]=1
			continue
		}
		log=$LOG/$(echo "$entry" | tr '/|' '__').log
		# The 5.15 Kbuild files gate objects with obj-$(CONFIG_FOO); those symbols do
		# not exist in the 6.18 GKI .config, so force every CONFIG_* the directory
		# mentions to =m. This is what makes an out-of-tree 5.15 vendor dir build at all.
		cfg_args=""
		for c in $( (grep -rhoE 'CONFIG_[A-Za-z0-9_]+' "$SRC/Makefile" "$SRC/Kbuild" 2>/dev/null || true) | sort -u ); do
			cfg_args="$cfg_args $c=m"
		done
		set +e
		# shellcheck disable=SC2086
		make -C "$C" O="$O" ARCH=arm64 LLVM=1 LLVM_IAS=1 \
			M="$MARG" KBUILD_EXTRA_SYMBOLS="$OUT/Module.symvers" \
			KCFLAGS="$KCFLAGS_BASE" $cfg_args \
			-k -j"$J" modules > "$log" 2>&1
		rc=$?
		set -e
		if [ $rc -eq 0 ]; then
			# a directory may descend into subdirs; collect every .ko, not just top level
			find "$SRC" -name '*.ko' -exec cp -f {} "$OUT/" \;
			find "$SRC" -name Module.symvers -exec cat {} + >> "$OUT/Module.symvers" 2>/dev/null || true
			sort -u -o "$OUT/Module.symvers" "$OUT/Module.symvers"
			DONE[$entry]=1
			built=$((built + 1))
			progress=$((progress + 1))
			echo "ok($pass): $entry"
		else
			tail -3 "$log" | sed "s|^|  $entry: |" | tail -3
		fi
	done
	[ $progress -eq 0 ] && break
	echo "build_vendor_kbuild: pass $pass built $progress dirs (total $built/${#DIRS[@]})"
done

find "$OUT" -maxdepth 1 -name '*.ko' -printf '%f\n' | sort > "$OUT/built.txt"
for entry in "${DIRS[@]}"; do
	[ -n "${DONE[$entry]:-}" ] || echo "$entry" >> "$OUT/failed.txt"
done
sort -u -o "$OUT/failed.txt" "$OUT/failed.txt"
echo "build_vendor_kbuild: $STAGE done: $(wc -l < "$OUT/built.txt") modules from $built dirs; \
$(wc -l < "$OUT/failed.txt") dirs failed (see $OUT/failed.txt)"
