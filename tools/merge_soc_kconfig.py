#!/usr/bin/env python3
"""Merge selected Kconfig symbols from a vendor tree into an ACK tree.

`cp -a -n` deliberately keeps ACK's existing Kconfig/Makefile, so the
kalama entries added by soc-sm8550.patch never reach the ACK tree.  This
script appends only the requested `config SYMBOL` blocks when the ACK file
does not already define them.
"""
import re
import sys


def block(text, symbol):
    m = re.search(
        r"(?ms)^(?:menuconfig|config)\s+%s\b.*?(?=^(?:menuconfig|config|choice|endchoice|menu|endmenu|if|endif|source)\b|\Z)"
        % re.escape(symbol),
        text,
    )
    return m.group(0).rstrip() + "\n" if m else None


def main():
    if len(sys.argv) < 4:
        sys.exit("usage: merge_soc_kconfig.py <src Kconfig> <dst Kconfig> <symbol>...")
    src, dst, symbols = sys.argv[1], sys.argv[2], sys.argv[3:]
    stext = open(src, encoding="utf-8").read()
    dtext = open(dst, encoding="utf-8").read()
    added = []
    for sym in symbols:
        if re.search(r"(?m)^(?:menuconfig|config)\s+%s\b" % re.escape(sym), dtext):
            continue
        b = block(stext, sym)
        if not b:
            print("merge_soc_kconfig: %s not found in %s" % (sym, src))
            continue
        dtext = dtext.rstrip() + "\n\n" + b
        added.append(sym)
    if added:
        open(dst, "w", encoding="utf-8").write(dtext)
    print("merge_soc_kconfig: %s += %s" % (dst, " ".join(added) if added else "(nothing)"))


if __name__ == "__main__":
    main()
