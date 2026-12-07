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

# the vendor trees must look like they are inside the kernel tree: their Kbuild
# files use $(srctree)/vendor/... includes
mkdir -p "$C/vendor"
ln -sfn "$M/vendor/oplus" "$C/vendor/oplus"
ln -sfn "$M/vendor/qcom" "$C/vendor/qcom"

# unique source dirs for this stage, in CSV order
mapfile -t DIRS < <(python3 - "$CSV" "$STAGE" <<'PY'
import csv, sys
stage = sys.argv[2]
seen = set()
skipped = 0
for r in csv.DictReader(open(sys.argv[1])):
    if r["status"] != "mapped" or not r["source_dir"]:
        continue
    # this stage builds M= directories out of the PJA110 vendor module tree;
    # SoC/5.15-kernel modules need their own build trees and are reported separately
    if r.get("tree", "") not in ("mods", ""):
        skipped += 1
        continue
    if stage == "first" and r["first_stage"].lower() != "true":
        continue
    if stage == "second" and r["second_stage"].lower() != "true":
        continue
    d = r["source_dir"]
    if d not in seen:
        seen.add(d)
        print(d)
print(f"# skipped_non_mods={skipped}", file=sys.stderr)
PY
)
echo "build_vendor_kbuild: stage=$STAGE, ${#DIRS[@]} source dirs"

declare -A DONE
built=0
for pass in 1 2 3 4 5; do
	progress=0
	for dir in "${DIRS[@]}"; do
		[ -n "${DONE[$dir]:-}" ] && continue
		[ -f "$C/$dir/Makefile" ] || [ -f "$C/$dir/Kbuild" ] || {
			echo "no Makefile/Kbuild: $dir" >> "$OUT/failed.txt"
			DONE[$dir]=1
			continue
		}
		log=$LOG/$(echo "$dir" | tr '/' '_').log
		# The 5.15 Kbuild files gate objects with obj-$(CONFIG_FOO); those symbols do
		# not exist in the 6.18 GKI .config, so force every CONFIG_* the directory
		# mentions to =m. This is what makes an out-of-tree 5.15 vendor dir build at all.
		cfg_args=""
		for c in $( (grep -rhoE 'CONFIG_[A-Za-z0-9_]+' "$C/$dir/Makefile" "$C/$dir/Kbuild" 2>/dev/null || true) | sort -u ); do
			cfg_args="$cfg_args $c=m"
		done
		set +e
		# shellcheck disable=SC2086
		make -C "$C" O="$O" ARCH=arm64 LLVM=1 LLVM_IAS=1 \
			M="$dir" KBUILD_EXTRA_SYMBOLS="$OUT/Module.symvers" \
			KCFLAGS="-D__ANDROID_COMMON_KERNEL__" $cfg_args \
			-k -j"$J" modules > "$log" 2>&1
		rc=$?
		set -e
		if [ $rc -eq 0 ]; then
			# a directory may descend into subdirs; collect every .ko, not just top level
			find "$C/$dir" -name '*.ko' -exec cp -f {} "$OUT/" \;
			find "$C/$dir" -name Module.symvers -exec cat {} + >> "$OUT/Module.symvers" 2>/dev/null || true
			sort -u -o "$OUT/Module.symvers" "$OUT/Module.symvers"
			DONE[$dir]=1
			built=$((built + 1))
			progress=$((progress + 1))
			echo "ok($pass): $dir"
		else
			tail -3 "$log" | sed "s|^|  $dir: |" | tail -3
		fi
	done
	[ $progress -eq 0 ] && break
	echo "build_vendor_kbuild: pass $pass built $progress dirs (total $built/${#DIRS[@]})"
done

find "$OUT" -maxdepth 1 -name '*.ko' -printf '%f\n' | sort > "$OUT/built.txt"
for dir in "${DIRS[@]}"; do
	[ -n "${DONE[$dir]:-}" ] || echo "$dir" >> "$OUT/failed.txt"
done
sort -u -o "$OUT/failed.txt" "$OUT/failed.txt"
echo "build_vendor_kbuild: $STAGE done: $(wc -l < "$OUT/built.txt") modules from $built dirs; \
$(wc -l < "$OUT/failed.txt") dirs failed (see $OUT/failed.txt)"
