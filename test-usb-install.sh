#!/bin/sh
# packaging/test-usb-install.sh — FreeBSD-X installed on a USB drive, in a virtual machine (root: bhyve),
# beside a disk of the computer's own with a pool named "zroot" and partitions named as ours are.
# That disk must stay as it is to the byte: compared after the installation and after each of two starts.
# No network, no disk of this computer's: both disks are files made here.
#   sudo sh packaging/test-usb-install.sh image outdir [drive serial bytes]
# With a drive (da0, its serial number, its size): ERASES it, and installs on it in place of the file. All
# three must be right, it must be on USB, and nothing of it in use. It can be started from afterwards.
# The image must be made with make-live.sh -T, with or without -U. In outdir: result.log, pictures,
# serial-1.log to serial-3.log. Needs edk2-bhyve and about 15 GB for a while.
set -u
IMG=${1:?image} OUT=${2:?outdir} REAL=${3:-} SERIAL=${4:-} BYTES=${5:-}
HERE=$(cd "$(dirname "$0")" && pwd)
SNAP=${VNCSNAP:-$HERE/../kernel/xdrm/vmtest/vncsnap.py}
FW=/usr/local/share/uefi-firmware/BHYVE_UEFI.fd
export LC_ALL=C      # (the boot menu is drawn with bytes that are no UTF-8)
NAME=fbxusb VNC=127.0.0.1:5978
[ "$(id -u)" -eq 0 ] || { echo "run as root: sudo sh $0 $*" >&2; exit 1; }
for f in "$IMG" "$FW" "$SNAP"; do [ -f "$f" ] || { echo "missing $f" >&2; exit 1; }; done
[ ! -e "$OUT" ] || { echo "$OUT is there already; give a new folder" >&2; exit 1; }
if [ -n "$REAL" ]; then
    no() { echo "$REAL: $*. Nothing was changed." >&2; exit 1; }
    case $REAL in da[0-9]) ;; *) no "not a USB drive's name" ;; esac
    [ -c "/dev/$REAL" ] || no "it isn't there"
    [ -n "$SERIAL" ] && [ "$(diskinfo -s "$REAL")" = "$SERIAL" ] || no "another serial number"
    [ -n "$BYTES" ] && [ "$(diskinfo "$REAL" | cut -f3)" = "$BYTES" ] || no "another size"
    camcontrol devlist -v | awk -v d="$REAL" '/^scbus/ { usb = / on umass-sim/ } usb && $0 ~ "[(,]" d "[,)]" { ok = 1 } END { exit !ok }' || no "not on USB"
    # (Whatever holds any of it open, a mount, a pool or swap, shows as other than r0w0e0.)
    [ "$(geom disk list "$REAL" | awk '$1 == "Mode:" { print $2 }')" = r0w0e0 ] || no "in use"
    # (bhyve tells the machine in it that such a drive is broken, at its first flush. FreeBSD itself knows
    # better: try that one from a real stick.)
    case $(sysctl -n "kern.cam.da.${REAL#da}.quirks") in *NO_SYNC_CACHE*) no "it can't be told to write its cache down, which a virtual machine needs" ;; esac
fi
kldstat -q -m vmm || kldload vmm || exit 1
mkdir -p "$OUT"
say() { echo "$*" | tee -a "$OUT/result.log"; }
VM=
trap '[ -n "$VM" ] && kill $VM 2>/dev/null; bhyvectl --destroy --vm=$NAME 2>/dev/null; rm -f "$OUT/stick.raw" "$OUT/own.raw" "$OUT/usb.raw"; chown -R "$(stat -f %u "$IMG")" "$OUT"' EXIT
cp "$IMG" "$OUT/stick.raw" && truncate -s +2G "$OUT/stick.raw" && truncate -s 4G "$OUT/own.raw" && truncate -s 20G "$OUT/usb.raw" || exit 1
USB=$OUT/usb.raw
if [ -n "$REAL" ]; then
    USB=/dev/$REAL
    ! gpart show "$REAL" > /dev/null 2>&1 || gpart destroy -F "$REAL" || exit 1
fi
start() {	# serial log, disks beside the two
    LOG=$OUT/$1; shift
    bhyvectl --destroy --vm=$NAME 2>/dev/null
    bhyve -c 4 -m 3G -H -w -A -s 0,hostbridge "$@" -s 5,nvme,"$OUT/own.raw",ser=FBXTRYOWN -s 6,ahci-hd,"$USB",ser=FBXTRYUSB \
        -s 29,fbuf,tcp=$VNC,w=1280,h=800 -s 30,xhci,tablet -s 31,lpc -l com1,stdio -l bootrom,$FW $NAME > "$LOG" 2>&1 < /dev/null &
    VM=$!
}
snap() { python3 "$SNAP" $VNC "$OUT/$1.png" 2>> "$OUT/snap.err" && say "   picture $1.png"; }
wait_for() {	# marker, seconds
    i=0
    while [ $i -lt "$2" ]; do
        grep -q "LIVE: $1" "$LOG" && return 0
        kill -0 $VM 2>/dev/null || return 1
        sleep 1; i=$((i + 1))
    done
    return 1
}
off() { i=0; while kill -0 $VM 2>/dev/null && [ $i -lt "$1" ]; do sleep 1; i=$((i + 1)); done; kill $VM 2>/dev/null; wait $VM 2>/dev/null; VM=; }
tell() { grep 'LIVE:' "$LOG" | tr -d '\r' | tee -a "$OUT/result.log"; }
good=1
need() { for w in "$@"; do grep -q "LIVE: $w" "$LOG" || { say "FAIL no word of: $w"; good=; }; done; }
# As the disk was before anything was installed, and as its file is now, from outside.
own=
same() {
    now=$(md5 -q "$OUT/own.raw")
    [ -n "$own" ] && [ "$now" = "$own" ] && say "the computer's own disk is as it was: $1" || { say "FAIL the computer's own disk changed: $1 ($own, $now)"; good=; }
}

say "=> $(date): $IMG${REAL:+, on the real drive $REAL ($SERIAL, $BYTES bytes)}"
say "=> installing on the USB drive, from the stick"
start serial-1.log -s 4,virtio-blk,"$OUT/stick.raw"
wait_for "install ok" 900 || say "the installation did not end well in 15 minutes"
off 60; tell
need "own disk made ok" "drive made ok" "own disk refused ok" "install ok"
own=$(tr -d '\r' < "$LOG" | awk '/LIVE: own [0-9a-f]+$/ { print $3; exit }')
same "after the installation"
[ -n "$good" ] || { say FAIL; exit 1; }
for n in 2 3; do
    say "=> from the USB drive, start $((n - 1))"
    start serial-$n.log
    wait_for "wait: sign-in" 250 || say "no word that the sign-in screen is up"
    snap $n-sign-in
    python3 "$HERE/test-live-type.py" $VNC trythis 2>> "$OUT/snap.err"
    wait_for "wait: signed-in" 90 || say "no word that somebody signed in"
    snap $n-signed-in
    wait_for end 90
    off 60; tell
    need "from its own pool ok" "swap ok" "efi ok" "desktop ok" "other recovery left alone ok" end
    same "after start $((n - 1))"
done
if [ -n "$good" ] && ! grep -q "LIVE: FAIL" "$OUT"/serial-?.log; then say PASS; else say FAIL; exit 1; fi
