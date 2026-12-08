#!/usr/bin/env python3
"""Port the vendor pinctrl-kalama.c to ACK 6.18's msm_pingroup ABI.

The vendor file was written for 5.15/6.11, where msm_pingroup carried
name/pins/npins/wake_reg/wake_bit and msm_pinctrl_soc_data carried qup_regs.
6.18 replaced them with the embedded struct pingroup and removed the QUP-I3C
side table.  Keep the pin tables, drop only the obsolete fields.
"""
import re
import sys


def port(path):
    text = open(path, encoding="utf-8").read()
    out = []
    for line in text.splitlines(keepends=True):
        s = line.strip()
        if (
            '.name = "gpio" #id,' in s
            or ".pins = gpio##id##_pins," in s
            or ".npins = (unsigned int)ARRAY_SIZE(gpio##id##_pins)," in s
            or ".name = #pg_name," in s
            or ".pins = pg_name##_pins," in s
            or ".npins = (unsigned int)ARRAY_SIZE(pg_name##_pins)," in s
            or ".wake_reg =" in s
            or ".wake_bit =" in s
            or ".qup_regs =" in s
            or ".nqup_regs =" in s
            or ".remove = msm_pinctrl_remove," in s
        ):
            continue
        out.append(line)
    text = "".join(out)
    # 6.18 has no struct pinctrl_qup / QUP_I3C register side table.
    text = re.sub(
        r"(?ms)^#define QUP_I3C\(.*?\n\s*\}\n\s*\n#define QUP_I3C_8_MODE_OFFSET.*?\n\s*\n",
        "",
        text,
    )
    text = re.sub(
        r"(?ms)^static struct pinctrl_qup kalama_qup_regs\[\] = \{.*?\n\};\n\s*\n",
        "",
        text,
    )
    # 6.18's msm_pingroup.funcs is unsigned *, not int *.
    text = text.replace(".funcs = (int[]){", ".funcs = (unsigned int[]){")
    open(path, "w", encoding="utf-8").write(text)
    for bad in (
        '.name = "gpio" #id,',
        ".pins = gpio##id##_pins,",
        ".wake_reg =",
        ".wake_bit =",
        ".qup_regs =",
        ".nqup_regs =",
        "msm_pinctrl_remove",
        "kalama_qup_regs",
    ):
        if bad in text:
            raise SystemExit("port_pinctrl_kalama: %s still contains %r" % (path, bad))
    print("port_pinctrl_kalama: %s" % path)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: port_pinctrl_kalama.py <pinctrl-kalama.c>")
    port(sys.argv[1])
