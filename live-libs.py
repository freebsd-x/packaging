#!/usr/bin/env python3
"""packaging/live-libs.py ROOT LIST — is every library the desktop loads in the image?

ROOT is make-live.sh's folder, LIST the image's list of files (mtree). Follows
what the desktop's programs and the graphics drivers ask for (readelf); a
library that is missing, or left out of LIST, is named, and the exit is 1.
"""
import concurrent.futures
import glob
import os
import re
import subprocess
import sys

root, listing = os.path.realpath(sys.argv[1]), sys.argv[2]
with open(listing, encoding="utf-8", errors="surrogateescape") as f:
    kept = {line.split(" ", 1)[0].replace("\\040", " ") for line in f}
DIRS = ("lib", "usr/lib", "usr/local/lib", "usr/local/llvm19/lib")


def is_elf(path):
    try:
        with open(path, "rb") as f:
            return f.read(4) == b"\x7fELF"
    except OSError:
        return False


def needed(path):
    """(the libraries it asks for, the folders of its own it has them looked for in first)"""
    out = subprocess.run(["readelf", "-d", path], capture_output=True, text=True, check=True).stdout
    own = ":".join(re.findall(r"\((?:RUNPATH|RPATH)\).*\[(.*?)\]", out)).replace("$ORIGIN", "/" + os.path.relpath(os.path.dirname(path), root))
    return re.findall(r"NEEDED.*\[(.*?)\]", out), [os.path.normpath(d)[1:] for d in own.split(":") if d.startswith("/")]


def in_list(path):
    return "./" + os.path.relpath(path, root) in kept


start = {p for p in glob.glob(root + "/usr/local/bin/*") + glob.glob(root + "/usr/local/lib/libxkit*")
         if in_list(p)}
for d, _, names in os.walk(root + "/usr/local/share/freebsdx"):
    start |= {os.path.join(d, n) for n in names}
# Found while running, so nothing names them: the graphics drivers.
for pattern in ("dri/*.so", "gbm/*.so", "libvulkan_*.so", "libEGL*.so*", "libGLX*.so*", "libGLES*.so*"):
    start |= set(glob.glob(root + "/usr/local/lib/" + pattern))
todo = {os.path.realpath(p) for p in start if is_elf(p)}
if not any(os.path.basename(p) == "freebsdx" for p in todo):
    sys.exit("no desktop in " + root)
seen, bad = set(), {}
while todo:
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        found = list(pool.map(lambda p: (p, *needed(p)), todo))
    seen |= todo
    todo = set()
    for path, names, own in found:
        for name in names:
            # (one asked for by its whole path, as pdfium's is, is there or nowhere)
            for d in [os.path.dirname(name)[1:]] if name.startswith("/") else (*own, *DIRS):
                lib = os.path.join(root, d, os.path.basename(name))
                if os.path.exists(lib) and in_list(lib) and in_list(os.path.realpath(lib)):
                    todo.add(os.path.realpath(lib))
                    break
            else:
                bad.setdefault(name, os.path.relpath(path, root))
    todo -= seen
for name, by in sorted(bad.items()):
    print(f"{name}: not in the image; {by} needs it")
print(f"{len(seen)} programs and libraries looked at, {len(bad)} missing")
sys.exit(1 if bad else 0)
