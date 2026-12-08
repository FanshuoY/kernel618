#!/usr/bin/env python3
"""Add PJA110 (kalama) compatible aliases to ACK 6.18 native SM8550 drivers.

The PJA110 DT uses qcom,kalama-* compatibles, while ACK 6.18 ships native
SM8550 drivers with qcom,sm8550-* compatibles.  For the boot-critical blocks
whose register layout / clock IDs are shared (GCC, DISPCC, TCSRCC, TLMM,
UFS QMP PHY and the RPMh interconnect), duplicate the native of_match entry
and only replace the compatible string.  The .data pointer is preserved.

This is deliberately idempotent: rerunning it does not add duplicates.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

ALIASES: dict[str, list[tuple[str, str]]] = {
    "drivers/clk/qcom/gcc-sm8550.c": [
        ("qcom,sm8550-gcc", "qcom,kalama-gcc-v2syscon"),
    ],
    "drivers/clk/qcom/dispcc-sm8550.c": [
        ("qcom,sm8550-dispcc", "qcom,kalama-dispccsyscon"),
    ],
    "drivers/clk/qcom/tcsrcc-sm8550.c": [
        ("qcom,sm8550-tcsrcc", "qcom,kalama-tcsrccsyscon"),
    ],
    "drivers/pinctrl/qcom/pinctrl-sm8550.c": [
        ("qcom,sm8550-tlmm", "qcom,kalama-pinctrl-v2"),
    ],
    "drivers/phy/qualcomm/phy-qcom-qmp-ufs.c": [
        ("qcom,sm8550-qmp-ufs-phy", "qcom,ufs-phy-qmp-v4-kalama"),
    ],
    "drivers/interconnect/qcom/sm8550.c": [
        ("qcom,sm8550-aggre1-noc", "qcom,kalama-aggre1_noc"),
        ("qcom,sm8550-aggre2-noc", "qcom,kalama-aggre2_noc"),
        ("qcom,sm8550-clk-virt", "qcom,kalama-clk_virt"),
        ("qcom,sm8550-config-noc", "qcom,kalama-cnoc_cfg"),
        ("qcom,sm8550-cnoc-main", "qcom,kalama-cnoc_main"),
        ("qcom,sm8550-gem-noc", "qcom,kalama-gem_noc"),
        ("qcom,sm8550-lpass-ag-noc", "qcom,kalama-lpass_ag_noc"),
        ("qcom,sm8550-lpass-lpiaon-noc", "qcom,kalama-lpass_lpiaon_noc"),
        ("qcom,sm8550-lpass-lpicx-noc", "qcom,kalama-lpass_lpicx_noc"),
        ("qcom,sm8550-mc-virt", "qcom,kalama-mc_virt"),
        ("qcom,sm8550-mmss-noc", "qcom,kalama-mmss_noc"),
        ("qcom,sm8550-nsp-noc", "qcom,kalama-nsp_noc"),
        ("qcom,sm8550-pcie-anoc", "qcom,kalama-pcie_anoc"),
        ("qcom,sm8550-system-noc", "qcom,kalama-system_noc"),
    ],
}


def entry_start(lines: list[str], index: int) -> int:
    for pos in range(index, -1, -1):
        stripped = lines[pos].lstrip()
        if stripped.startswith("{"):
            return pos
    raise ValueError(f"no opening brace before line {index + 1}")


def entry_end(lines: list[str], start: int) -> int:
    for pos in range(start, len(lines)):
        stripped = lines[pos].strip()
        # ICX entries put the closing brace on the .data line:
        #   .data = &sm8550_aggre1_noc},
        if stripped.endswith("},") or stripped.endswith("};"):
            return pos
    raise ValueError(f"no closing brace after line {start + 1}")


def add_aliases(path: Path, pairs: list[tuple[str, str]]) -> int:
    text = path.read_text(encoding="utf-8")
    lines = text.splitlines()
    added = 0
    for native, kalama in pairs:
        if f'"{kalama}"' in text:
            continue
        needle = f'.compatible = "{native}"'
        hit = next((i for i, line in enumerate(lines) if needle in line), None)
        if hit is None:
            raise SystemExit(f"port_kalama_compat: {path}: missing {needle}")
        start = entry_start(lines, hit)
        end = entry_end(lines, start)
        block = lines[start : end + 1]
        alias_block = [
            line.replace(f'"{native}"', f'"{kalama}"', 1) for line in block
        ]
        lines[end + 1 : end + 1] = alias_block
        text = "\n".join(lines) + "\n"
        added += 1
    if added:
        path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return added


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("tree", help="ACK 6.18 source tree")
    args = ap.parse_args()
    root = Path(args.tree)

    total = 0
    for rel, pairs in ALIASES.items():
        path = root / rel
        if not path.is_file():
            raise SystemExit(f"port_kalama_compat: missing {path}")
        n = add_aliases(path, pairs)
        total += n
        print(f"compat: {rel}: +{n}")
    print(f"port_kalama_compat: {total} aliases added")
    return 0


if __name__ == "__main__":
    sys.exit(main())
