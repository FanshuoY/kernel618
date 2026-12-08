#!/usr/bin/env python3
"""Make the vendor Kalama clock drivers compile on ACK 6.18.

The vendor clock core extends struct clk_regmap (vdd_data) and struct
clk_rcg2 (flags/enable_safe_config).  ACK 6.18 has the mainline structures,
so add the harmless vdd_data hook and translate the RCG flags.  The vendor
VDD regulator voting is kept in the data but not acted on by ACK's probe; for
bring-up the RPMh regulators are already voted on by the bootloader.
"""
import glob
import os
import re
import sys


def patch_headers(qcom):
    # struct clk_regmap: add the vendor vdd_data tail.
    p = os.path.join(qcom, "clk-regmap.h")
    t = open(p, encoding="utf-8").read()
    if '#include "vdd-class.h"' not in t:
        t = t.replace('#include <linux/clk-provider.h>',
                      '#include <linux/clk-provider.h>\n#include "vdd-class.h"', 1)
    if "struct clk_vdd_class_data vdd_data;" not in t:
        t = t.replace("struct clk_regmap {\n",
                      "struct clk_regmap {\n\tstruct clk_vdd_class_data vdd_data;\n", 1)
    open(p, "w", encoding="utf-8").write(t)

    # struct qcom_cc_desc: accept the vendor regulator table.
    p = os.path.join(qcom, "common.h")
    t = open(p, encoding="utf-8").read()
    if "struct clk_vdd_class;" not in t:
        t = t.replace("struct clk_regmap;\n",
                      "struct clk_regmap;\nstruct clk_vdd_class;\n", 1)
    if "struct clk_vdd_class **clk_regulators;" not in t:
        t = t.replace("\tunsigned int icc_first_node_id;\n",
                      "\tunsigned int icc_first_node_id;\n"
                      "\tstruct clk_vdd_class **clk_regulators;\n"
                      "\tsize_t num_clk_regulators;\n", 1)
    open(p, "w", encoding="utf-8").write(t)


def patch_source(path):
    t = open(path, encoding="utf-8").read()
    t = t.replace(".flags = HW_CLK_CTRL_MODE,", ".hw_clk_ctrl = true,")
    t = t.replace(".flags = HW_CLK_CTRL_MODE\n", ".hw_clk_ctrl = true\n")
    t = re.sub(r"(?m)^\s*\.enable_safe_config = true,\s*\n", "", t)
    open(path, "w", encoding="utf-8").write(t)
    if "HW_CLK_CTRL_MODE" in t or ".enable_safe_config" in t:
        raise SystemExit("port_kalama_clocks: %s still has vendor RCG fields" % path)


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: port_kalama_clocks.py <ack drivers/clk/qcom>")
    qcom = sys.argv[1]
    patch_headers(qcom)
    files = glob.glob(os.path.join(qcom, "*-kalama.c"))
    if not files:
        sys.exit("port_kalama_clocks: no *-kalama.c under %s" % qcom)
    for f in files:
        patch_source(f)
    print("port_kalama_clocks: %d clock sources + headers" % len(files))


if __name__ == "__main__":
    main()
