#!/bin/sh
# packaging/test-live.sh — start a live image in a virtual machine (root:
# bhyve), and see whether the desktop comes up by itself, and again after
# signing out and in. The image must be
# made with make-live.sh -T; a copy of it is used, 2 GB bigger, as a real
# stick is. No network, no disk of this computer's. About 4 minutes.
#   sudo sh packaging/test-live.sh image outdir
# In outdir: serial.log, pictures, and result.log. Needs edk2-bhyve.
set -u
IMG=${1:?image} OUT=${2:?outdir}
HERE=$(cd "$(dirname "$0")" && pwd)
SNAP=${VNCSNAP:-$HERE/../kernel/xdrm/vmtest/vncsnap.py}
FW=/usr/local/share/uefi-firmware/BHYVE_UEFI.fd
NAME=fbxlive VNC=127.0.0.1:5978
[ "$(id -u)" -eq 0 ] || { echo "run as root: sudo sh $0 $*" >&2; exit 1; }
for f in "$IMG" "$FW" "$SNAP"; do [ -f "$f" ] || { echo "missing $f" >&2; exit 1; }; done
[ ! -e "$OUT" ] || { echo "$OUT is there already; give a new folder" >&2; exit 1; }
kldstat -q -m vmm || kldload vmm || exit 1
mkdir -p "$OUT"
say() { echo "$*" | tee -a "$OUT/result.log"; }
say "=> $(date): $IMG"
cp "$IMG" "$OUT/stick.raw" && truncate -s +2G "$OUT/stick.raw" || exit 1
bhyvectl --destroy --vm=$NAME 2>/dev/null
bhyve -c 4 -m 3G -H -w -A -s 0,hostbridge -s 4,virtio-blk,"$OUT/stick.raw" \
    -s 29,fbuf,tcp=$VNC,w=1280,h=800 -s 30,xhci,tablet \
    -s 31,lpc -l com1,stdio -l bootrom,$FW $NAME > "$OUT/serial.log" 2>&1 < /dev/null &
VM=$!
trap 'kill $VM 2>/dev/null; bhyvectl --destroy --vm=$NAME 2>/dev/null; rm -f "$OUT/stick.raw"; chown -R "$(stat -f %u "$IMG")" "$OUT"' EXIT
snap() { python3 "$SNAP" $VNC "$OUT/$1.png" 2>> "$OUT/snap.err" && say "   picture $1.png"; }
wait_for() {	# marker, seconds
    i=0
    while [ $i -lt "$2" ]; do
        grep -q "LIVE: $1" "$OUT/serial.log" && return 0
        kill -0 $VM 2>/dev/null || return 1
        sleep 1; i=$((i + 1))
    done
    return 1
}
# Pictures and the password whether the guest says anything or not.
wait_for up 120 || say "nothing heard from it yet"
wait_for "wait: desktop" 90 || say "no word that the desktop is up"
snap 1-desktop
wait_for "wait: sign-in" 100 || say "no word that the sign-in screen is up"
snap 2-sign-in
python3 "$HERE/test-live-type.py" $VNC live 2>> "$OUT/snap.err"
sleep 12; snap 3-signed-in
wait_for end 100 || snap 4-late
i=0; while kill -0 $VM 2>/dev/null && [ $i -lt 40 ]; do sleep 1; i=$((i + 1)); done
grep 'LIVE:' "$OUT/serial.log" | tr -d '\r' | tee -a "$OUT/result.log"
if grep -q "LIVE: desktop ok" "$OUT/serial.log" && ! grep -q "LIVE: FAIL" "$OUT/serial.log"; then say PASS; else say FAIL; exit 1; fi
