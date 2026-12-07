#!/usr/bin/env python3
"""List or extract a newc cpio archive (Android ramdisk)."""
import os
import sys


def read_entry(f):
    hdr = f.read(110)
    if len(hdr) < 110:
        return None
    if hdr[:6] not in (b"070701", b"070702"):
        raise SystemExit("not a newc cpio: %r" % hdr[:6])
    fields = [int(hdr[6 + i * 8:14 + i * 8], 16) for i in range(13)]
    mode, filesize, namesize = fields[1], fields[6], fields[11]
    name = f.read(namesize).rstrip(b"\0").decode("utf-8", "replace")
    pad = (4 - (110 + namesize) % 4) % 4
    f.read(pad)
    data = f.read(filesize)
    pad = (4 - filesize % 4) % 4
    f.read(pad)
    return name, mode, data


def main():
    archive, outdir = sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else None
    prefixes = tuple(sys.argv[3:]) if len(sys.argv) > 3 else None
    n = 0
    with open(archive, "rb") as f:
        while True:
            e = read_entry(f)
            if e is None:
                break
            name, mode, data = e
            if name == "TRAILER!!!":
                break
            n += 1
            isdir = (mode & 0o170000) == 0o040000
            if prefixes and not name.startswith(prefixes):
                continue
            print(("d " if isdir else "- ") + name + ("" if isdir else " %d" % len(data)))
            if outdir and not isdir:
                p = os.path.join(outdir, name.lstrip("./"))
                os.makedirs(os.path.dirname(p) or outdir, exist_ok=True)
                with open(p, "wb") as w:
                    w.write(data)
    print("entries:", n, file=sys.stderr)


if __name__ == "__main__":
    main()
