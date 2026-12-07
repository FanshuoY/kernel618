#!/usr/bin/env python3
"""Map the 530 stock PJA110 modules to source directories in the 5.15 module tree.

The OnePlus SM8550 16.0.0 tree is Kbuild/Android.mk based (not Bazel):
  - Kbuild / Makefile: obj-m += foo.o, obj-$(CONFIG_X) += foo.o, foo-y := a.o b.o
  - Android.mk: LOCAL_MODULE := foo, LOCAL_SRC_FILES := foo.c

Usage:
  map_modules.py <inventory.csv> <out.csv> <root>... [--unmapped FILE]
  map_modules.py <root> <inventory.csv> <out.csv> [unmapped]   # old form

Roots are searched in order; earlier roots win. For PJA110:
  src/soc (SM8850 6.18 + soc-sm8550.patch), src/msm8550 (PJA110 5.15), src/mods8550 (vendor modules)

Output columns: module, first_stage, second_stage, tree, source_dir, build_file, rule, sources, status
"""
import csv
import os
import re
import sys
from pathlib import Path

BUILD_NAMES = ("Kbuild", "Makefile", "Android.mk")
TOKEN_SPLIT = re.compile(r"[\s\\]+")
OBJ_RE = re.compile(r"^\s*obj-(m|\$\([^)]*\)|\$\{[^}]*\})\s*\+?=\s*(.+)$")
COMPOSITE_RE = re.compile(r"^\s*([A-Za-z0-9_.\-]+)(?:-y|-objs|-$(?:\([^)]*\)|\{[^}]*\}))\s*[:+]?=\s*(.+)$")
LOCAL_MODULE_RE = re.compile(r"^\s*LOCAL_MODULE\s*:=\s*(\S+)")
LOCAL_SRC_RE = re.compile(r"^\s*LOCAL_SRC_FILES\s*:=\s*(.+)$")


def read_lines(path):
    try:
        text = path.read_text(errors="replace")
    except OSError:
        return []
    # join backslash continuations
    return text.replace("\\\n", " ").splitlines()


def clean(line):
    # strip comments outside quotes (good enough for Kbuild/Android.mk)
    out, quote = [], None
    for ch in line:
        if quote:
            out.append(ch)
            if ch == quote:
                quote = None
        elif ch in "\"'":
            quote = ch
            out.append(ch)
        elif ch == "#":
            break
        else:
            out.append(ch)
    return "".join(out).strip()


def parse_dir(d):
    """Return {module_name: {build, sources, rule}} for one directory."""
    found = {}
    for name in BUILD_NAMES:
        p = d / name
        if not p.is_file():
            continue
        current_local = None
        local_sources = []
        for raw in read_lines(p):
            line = clean(raw)
            if not line:
                continue
            m = OBJ_RE.match(line)
            if m:
                for tok in TOKEN_SPLIT.split(m.group(2).strip()):
                    tok = tok.strip()
                    if tok.endswith(".o") and "/" not in tok:
                        mod = tok[:-2]
                        found.setdefault(mod, {"build": name, "sources": [], "rule": "obj-m"})
                        found[mod]["rule"] = "obj-m" if "m" in m.group(1) else "obj-config"
                continue
            m = COMPOSITE_RE.match(line)
            if m:
                mod, srcs = m.group(1), m.group(2)
                if mod in found:
                    found[mod]["sources"] = [
                        s for s in TOKEN_SPLIT.split(srcs) if s.endswith((".o", ".c", ".S"))
                    ]
                continue
            m = LOCAL_MODULE_RE.match(line)
            if m:
                current_local = m.group(1)
                if current_local.endswith(".ko"):
                    current_local = current_local[:-3]
                found.setdefault(current_local, {"build": name, "sources": [], "rule": "Android.mk"})
                local_sources = []
                continue
            m = LOCAL_SRC_RE.match(line)
            if m and current_local:
                local_sources = [s for s in TOKEN_SPLIT.split(m.group(1)) if s]
                found[current_local]["sources"] = list(local_sources)
    return found


def norm(name):
    return name.replace("-", "_").lower()


def main():
    args = sys.argv[1:]
    if not args:
        print(__doc__)
        return 2
    # New form: map_modules.py <inventory.csv> <out.csv> <root>... [--unmapped FILE]
    # Old form (kept for local scripts): map_modules.py <root> <inventory.csv> <out.csv> [unmapped]
    if args[0].lower().endswith(".csv"):
        inv, out = Path(args[0]), Path(args[1])
        roots, unmapped_path = [], None
        i = 2
        while i < len(args):
            if args[i] == "--unmapped" and i + 1 < len(args):
                unmapped_path = Path(args[i + 1])
                i += 2
            else:
                roots.append(Path(args[i]))
                i += 1
        if not roots:
            print("map_modules: no source roots", file=sys.stderr)
            return 2
    else:
        roots = [Path(args[0])]
        inv, out = Path(args[1]), Path(args[2])
        unmapped_path = Path(args[3]) if len(args) > 3 else None
    if unmapped_path is None:
        unmapped_path = out.with_suffix(".unmapped.txt")

    roots = [r.resolve() for r in roots]
    index = {}
    for root in roots:
        label = root.name
        for dirpath, dirnames, filenames in os.walk(root):
            dirnames[:] = [d for d in dirnames if d not in (".git", "out", "gen")]
            d = Path(dirpath)
            if not any((d / n).is_file() for n in BUILD_NAMES):
                continue
            for mod, meta in parse_dir(d).items():
                key = norm(mod)
                cand = {"dir": d, "root": root, "tree": label, "name": mod, **meta}
                old = index.get(key)
                # earlier roots win (6.18 SoC before 5.15 kernel before vendor modules);
                # within one root, prefer the shortest path when a name appears twice
                if old is None or (old["tree"] == label and len(str(d)) < len(str(old["dir"]))):
                    index[key] = cand

    rows, unmapped = [], []
    with inv.open(newline="") as f:
        for row in csv.DictReader(f):
            module = row["Module"]
            base = module[:-3] if module.endswith(".ko") else module
            hit = index.get(norm(base))
            if not hit:
                # try stripping common suffixes
                for suffix in ("_dlkm", "_v2", "_v1"):
                    if norm(base).endswith(suffix):
                        hit = index.get(norm(base[: -len(suffix)]))
                        if hit:
                            break
            status = "mapped" if hit else "unmapped"
            if not hit:
                unmapped.append(module)
            rows.append({
                "module": module,
                "first_stage": row.get("FirstStage", ""),
                "second_stage": row.get("SecondStage", ""),
                "tree": hit["tree"] if hit else "",
                "source_dir": str(hit["dir"].relative_to(hit["root"])) if hit else "",
                "build_file": hit["build"] if hit else "",
                "rule": hit["rule"] if hit else "",
                "sources": " ".join(hit["sources"]) if hit else "",
                "status": status,
            })

    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open("w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)

    unmapped_path.parent.mkdir(parents=True, exist_ok=True)
    unmapped_path.write_text("\n".join(unmapped) + ("\n" if unmapped else ""))

    total = len(rows)
    first = sum(1 for r in rows if r["first_stage"].lower() == "true")
    second = sum(1 for r in rows if r["second_stage"].lower() == "true")
    mapped = total - len(unmapped)
    by_tree = {}
    for r in rows:
        if r["status"] == "mapped":
            by_tree[r["tree"]] = by_tree.get(r["tree"], 0) + 1
    print(f"map_modules: {mapped}/{total} mapped (first {first}, second {second}); {len(unmapped)} unmapped")
    print("mapped by tree:", " ".join(f"{k}={v}" for k, v in sorted(by_tree.items())))
    if unmapped:
        print("unmapped:", " ".join(unmapped[:40]), "..." if len(unmapped) > 40 else "")
    return 0


if __name__ == "__main__":
    sys.exit(main())
