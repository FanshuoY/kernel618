#!/bin/bash
# build_gki.sh: ACK 6.18 + PJA110 config -> out/gki (Image, in-tree modules),
# and the in-tree modules installed (stripped) under out/gki-staging.
set -e
. "$(dirname "$0")/env.sh"
mkdir -p "$ROOT/out"
# optional: the port's ACK shims are applied when tools/prep_common.sh exists
[ -x "$ROOT/tools/prep_common.sh" ] && bash "$ROOT/tools/prep_common.sh"
bash "$ROOT/tools/config_gki.sh" "$C" "$O"
start=$(date +%s)
"${KMAKE[@]}" -j"$J" Image modules > "$ROOT/out/gki-build.log" 2>&1 || {
	grep -E ': (fatal )?error: |\*\*\* ' "$ROOT/out/gki-build.log" | head -30
	echo "build_gki: FAILED after $(( $(date +%s) - start )) s"
	exit 1
}
rm -rf "$ROOT/out/gki-staging"
"${KMAKE[@]}" INSTALL_MOD_PATH="$ROOT/out/gki-staging" INSTALL_MOD_STRIP=1 modules_install > /dev/null
rm -f "$ROOT"/out/gki-staging/lib/modules/*/build "$ROOT"/out/gki-staging/lib/modules/*/source
grep -qE '^6\.18\.[0-9]+-pja110\.GKI618$' "$O/include/config/kernel.release" \
	|| { echo "build_gki: kernel release is $(cat "$O/include/config/kernel.release")"; exit 1; }
echo "build_gki: built in $(( $(date +%s) - start )) s: $(cat "$O/include/config/kernel.release"), \
$(find "$ROOT/out/gki-staging" -name '*.ko' | wc -l) modules, $(grep -c ' warning: ' "$ROOT/out/gki-build.log") warnings"
