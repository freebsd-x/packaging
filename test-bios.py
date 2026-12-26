#!/usr/bin/env python3
"""packaging/test-bios.py — does the stick's desktop show, on a computer with a BIOS and
on one with UEFI? No root: in QEMU (emulators/qemu-nox11), which has a BIOS as bhyve
doesn't. Slow, as it makes up the processor too: a minute or two for each.

  packaging/test-bios.py image outdir [bios|uefi]

The image must be made with make-live.sh -T; it is only read. In outdir: a picture of the
screen and the serial log of each. QEMU=/path/to/qemu-system-x86_64 for one that isn't
installed (its share/qemu folder beside its bin).
"""
import os
import shutil
import socket
import subprocess
import sys
import time

WAIT = 240      # seconds for the desktop to come up, and
DRAWN = 40      # for it to be drawn: more colours on the screen than its background has


def monitor(path):
    s = socket.socket(socket.AF_UNIX)
    s.connect(path)
    return s


def colours(ppm):
    """How many different colours a picture has (every seventh dot of it)."""
    try:
        data = open(ppm, "rb").read()
        magic, size, _, pix = data.split(b"\n", 3)
    except (OSError, ValueError):
        return 0
    w, h = map(int, size.split())
    if magic != b"P6" or len(pix) < w * h * 3:
        return 0        # (still being written)
    return len({pix[i:i + 3] for i in range(0, w * h * 3, 21)})


def run(kind, qemu, share, image, out):
    serial, mon, ppm = (os.path.join(out, f"{kind}.{x}") for x in ("serial.log", "mon", "ppm"))
    argv = [qemu, "-L", share, "-m", "1200", "-smp", "2", "-accel", "tcg,thread=multi", "-cpu", "qemu64",
            "-drive", f"file={image},format=raw,snapshot=on,if=ide", "-display", "none", "-vga", "std", "-net", "none",
            "-serial", f"file:{serial}", "-monitor", f"unix:{mon},server,nowait"]
    if kind == "uefi":
        argv += ["-drive", f"if=pflash,format=raw,unit=0,readonly=on,file={share}/edk2-x86_64-code.fd"]
    with open(os.path.join(out, f"{kind}.qemu.log"), "w") as err:
        p = subprocess.Popen(["nice", *argv], stdout=err, stderr=err, env=dict(os.environ, TMPDIR=out))
    wrong, text, best = "", "", 0
    try:
        end = time.time() + WAIT
        while "LIVE: wait: desktop" not in text:
            if p.poll() is not None:
                return f"QEMU ended by itself (see {kind}.qemu.log)"
            if time.time() > end:
                return "the desktop did not come up"
            time.sleep(1)
            text = open(serial, errors="replace").read() if os.path.exists(serial) else ""
        m = monitor(mon)
        end = time.time() + DRAWN
        while time.time() < end and p.poll() is None:
            m.sendall(f"screendump {ppm}\n".encode())
            time.sleep(1.5)
            n = colours(ppm)
            if n > best:
                best = n
                shutil.copy(ppm, os.path.join(out, f"{kind}.best.ppm"))
            if best > 200:          # (letters, icons and shadows; the bare background and pointer have a few dozen)
                break
        text = open(serial, errors="replace").read()
        if "xdrm_fb: no framebuffer" in text or "VT(vga): text" in text:
            wrong = "the screen stayed in text mode"
        elif best <= 200:
            wrong = f"nothing was drawn but the background ({best} colours)"
    finally:
        p.kill()
        p.wait()
        for f in (mon, ppm):
            if os.path.exists(f):
                os.unlink(f)
    return wrong


def main():
    if len(sys.argv) not in (3, 4) or (len(sys.argv) == 4 and sys.argv[3] not in ("bios", "uefi")):
        sys.exit(__doc__)
    image, out = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
    qemu = os.environ.get("QEMU") or shutil.which("qemu-system-x86_64")
    if not qemu:
        sys.exit("test-bios: no QEMU: pkg install qemu-nox11, or QEMU=/path/to/qemu-system-x86_64")
    share = os.path.join(os.path.dirname(os.path.dirname(os.path.realpath(qemu))), "share", "qemu")
    os.makedirs(out)
    bad = 0
    for kind in sys.argv[3:] or ("bios", "uefi"):       # (one after the other: each takes 1.2 GB)
        wrong = run(kind, qemu, share, image, out)
        print(f"{'FAIL' if wrong else 'ok  '} {kind}{': ' + wrong if wrong else ''}", flush=True)
        bad += bool(wrong)
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
