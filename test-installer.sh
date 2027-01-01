#!/bin/sh
# packaging/test-installer.sh — a whole installation in a virtual machine (root: bhyve):
# start from a live image, put FreeBSD-X on an empty made-up disk with the installer's
# root helper (xinstalld; its pages have their own test, e2e `installer`), take the stick
# away, start from the disk, and sign in. Then two starts that failed are made up: Recovery
# must come by itself, and the system it repaired start again, an earlier version of it, with
# the password it set; and the system is reset to how it was installed, and started; and then everything is removed, looked for on the raw disk, and the first page's person signed in; and people's files are copied to a stick, a second made-up disk; and the repaired system installs an update of FreeBSD's, made up too. No network, no disk of this computer's.
#   sudo sh packaging/test-installer.sh [-e] image outdir
# -e: with the disk encrypted. Its password is typed at each start, and changed in the first; and in a last one a wrong
# one, each time the loader asks (six times: three while it looks for the pool, three
# when it tries that partition): nothing of the system starts, but Recovery does, which asks too.
# The image must be made with make-live.sh -T. Such an image installs by itself only in
# bhyve, and only onto the disk made here: 20 GB, with the serial number below.
# In outdir: result.log, pictures, serial-1.log and serial-2.log. Needs edk2-bhyve and
# about 25 GB for a while.
set -u
SERIAL=FBXTRYDISK LOCK=
[ "${1:-}" != -e ] || { SERIAL=FBXTRYLOCK LOCK=1; shift; }
IMG=${1:?image} OUT=${2:?outdir}
HERE=$(cd "$(dirname "$0")" && pwd)
SNAP=${VNCSNAP:-$HERE/../kernel/xdrm/vmtest/vncsnap.py}
FW=/usr/local/share/uefi-firmware/BHYVE_UEFI.fd
NAME=fbxinst VNC=127.0.0.1:5979
[ "$(id -u)" -eq 0 ] || { echo "run as root: sudo sh $0 $*" >&2; exit 1; }
for f in "$IMG" "$FW" "$SNAP"; do [ -f "$f" ] || { echo "missing $f" >&2; exit 1; }; done
[ ! -e "$OUT" ] || { echo "$OUT is there already; give a new folder" >&2; exit 1; }
kldstat -q -m vmm || kldload vmm || exit 1
mkdir -p "$OUT"
say() { echo "$*" | tee -a "$OUT/result.log"; }
say "=> $(date): $IMG"
# The disk as Windows leaves one (its reserved partition, and files), and the machine's clock
# in local time as Windows keeps it (bhyve's way without -u): the installed system must
# take the clock so, and show the right time with no network.
cp "$IMG" "$OUT/stick.raw" && truncate -s +2G "$OUT/stick.raw" && truncate -s 20G "$OUT/disk.raw" || exit 1
md=$(mdconfig -f "$OUT/disk.raw") || exit 1
gpart create -s gpt "$md" > /dev/null && gpart add -t ms-reserved -s 16M "$md" > /dev/null &&
    gpart add -t ms-basic-data -s 1G "$md" > /dev/null
made=$?
mdconfig -d -u "$md"
[ $made -eq 0 ] || { echo "the made-up disk could not be partitioned" >&2; exit 1; }
VM=
trap '[ -n "$VM" ] && kill $VM 2>/dev/null; bhyvectl --destroy --vm=$NAME 2>/dev/null; rm -f "$OUT/stick.raw" "$OUT/disk.raw" "$OUT/files.raw"; chown -R "$(stat -f %u "$IMG")" "$OUT"' EXIT
start() {	# serial log, disks
    LOG=$OUT/$1; shift
    bhyvectl --destroy --vm=$NAME 2>/dev/null
    bhyve -c 4 -m 3G -H -w -A -s 0,hostbridge "$@" -s 29,fbuf,tcp=$VNC,w=1280,h=800 -s 30,xhci,tablet \
        -s 31,lpc -l com1,stdio -l bootrom,$FW $NAME > "$LOG" 2>&1 < /dev/null &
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
type_in() { python3 "$HERE/test-live-type.py" $VNC "$1" 2>> "$OUT/snap.err"; }
# The disk's password, when the loader asks for it: "$1", as often as "$2".
open_disk() {
    [ -n "$LOCK" ] || return 0
    n=1
    while [ $n -le "${2:-1}" ]; do
        i=0
        while [ "$(tr -d '\r' < "$LOG" | grep -a -o 'GELI Passphrase' | wc -l)" -lt $n ]; do
            [ $i -lt 90 ] || { say "LIVE: FAIL nobody asked for the disk's password"; echo "LIVE: FAIL no question" >> "$LOG"; snap no-question; return 1; }
            sleep 1; i=$((i + 1))
        done
        sleep 1; [ $n -gt 1 ] || snap "$(basename "$LOG" .log)-password"
        type_in "$1"; n=$((n + 1))
    done
}
off() { i=0; while kill -0 $VM 2>/dev/null && [ $i -lt "$1" ]; do sleep 1; i=$((i + 1)); done; kill $VM 2>/dev/null; wait $VM 2>/dev/null; VM=; }
tell() { grep 'LIVE:' "$LOG" | tr -d '\r' | tee -a "$OUT/result.log"; }

say "=> installing, from the stick"
start serial-1.log -s 4,virtio-blk,"$OUT/stick.raw" -s 5,nvme,"$OUT/disk.raw",ser=$SERIAL
wait_for "wait: desktop" 150 && snap 1-stick
wait_for "install " 900 || say "the installation did not end in 15 minutes"
off 60
tell
grep -q "LIVE: install ok" "$LOG" || { say FAIL; exit 1; }

say "=> from the disk alone"
start serial-2.log -s 5,nvme,"$OUT/disk.raw",ser=$SERIAL
open_disk "battery staple"
if wait_for "clock " 200; then
    there=$(grep 'LIVE: clock ' "$LOG" | tr -d '\r' | awk '{ print $3; exit }'); here=$(date +%s)
    off_by=$((there - here)); [ $off_by -ge 0 ] || off_by=$((-off_by))
    [ $off_by -lt 120 ] && say "the clock is right (${off_by}s off)" || { say "LIVE: FAIL the clock is ${off_by}s off"; echo "LIVE: FAIL the clock" >> "$LOG"; }
fi
wait_for "wait: sign-in" 200 || say "no word that the sign-in screen is up"
snap 2-sign-in
python3 "$HERE/test-live-type.py" $VNC trythis 2>> "$OUT/snap.err"
wait_for "wait: signed-in" 90 || say "no word that somebody signed in"
snap 3-signed-in
wait_for end 60 || snap 4-late
off 60
tell
grep -q "LIVE: desktop ok" "$LOG" || { say FAIL; exit 1; }
grep -q "LIVE: tmp in memory ok" "$LOG" || { say "FAIL /tmp isn't in memory"; exit 1; }
grep -q "LIVE: sign-in first ok" "$LOG" || { say "FAIL the sign-in screen isn't first"; exit 1; }

say "=> Recovery, by itself"
truncate -s 2G "$OUT/files.raw"		# (a stick, for people's files)
start serial-3.log -s 5,nvme,"$OUT/disk.raw",ser=$SERIAL -s 6,ahci-hd,"$OUT/files.raw"
open_disk "shorter horse"
wait_for "wait: recovery" 200 || say "no word that Recovery is up"
snap 4-recovery
wait_for end 420 || snap 4-late
off 60
tell
for w in "too small ok" "copy sam ok" "copy ann ok" "copied: a file system of her own ok"; do grep -q "LIVE: $w" "$LOG" || say "FAIL no word of: $w"; done
grep -q "LIVE: password ok" "$LOG" || { say FAIL; exit 1; }

say "=> the repaired system"
start serial-4.log -s 5,nvme,"$OUT/disk.raw",ser=$SERIAL
open_disk "shorter horse"
wait_for "wait: sign-in" 200 || say "no word that the sign-in screen is up"
python3 "$HERE/test-live-type.py" $VNC trythat 2>> "$OUT/snap.err"
wait_for "wait: signed-in" 90 || say "no word that somebody signed in"
snap 5-repaired
wait_for end 180 || snap 5-late
off 60
tell
good=1
grep -q "LIVE: went back ok" "$LOG" && grep -q "LIVE: desktop ok" "$LOG" || good=
for w in "update source ok" "update found ok" "update installed ok" "restore point ok" "new loader ok" "recovery refreshed ok"; do grep -q "LIVE: $w" "$LOG" || { say "FAIL no word of: $w"; good=; }; done
for w in "reset ok" "starts it ok" "nothing added since ok"; do grep -q "LIVE: $w" "$OUT/serial-3.log" || { say "FAIL no word of: $w"; good=; }; done
say "=> the system reset to how it was installed"
start serial-5.log -s 5,nvme,"$OUT/disk.raw",ser=$SERIAL
open_disk "shorter horse"
wait_for "wait: sign-in" 200 || say "no word that the sign-in screen is up"
python3 "$HERE/test-live-type.py" $VNC trythis 2>> "$OUT/snap.err"		# (the password of when it was reset)
wait_for "wait: signed-in" 90 || say "no word that somebody signed in"
snap 6-reset
wait_for end 120 || snap 6-late
off 60
tell
for w in "desktop ok" "people and files stayed ok" "its packages ok" "started by the new loader ok"; do grep -q "LIVE: $w" "$LOG" || { say "FAIL no word of: $w"; good=; }; done
say "=> Recovery again: everything removed"
start serial-6.log -s 5,nvme,"$OUT/disk.raw",ser=$SERIAL
open_disk "shorter horse"
wait_for "wait: recovery" 200 || say "no word that Recovery is up"
wait_for end 1500 || snap 7-late
off 60
tell
for w in "known text is on the disk ok" "erase ok" "known text is gone ok" "nobody there ok"; do grep -q "LIVE: $w" "$LOG" || { say "FAIL no word of: $w"; good=; }; done
say "=> a computer that nobody uses yet"
start serial-7.log -s 5,nvme,"$OUT/disk.raw",ser=$SERIAL
open_disk "shorter horse"
wait_for "wait: first page" 200 || say "no word of the page that asks who will use it"
snap 8-first-page
python3 "$HERE/test-live-type.py" -f $VNC 2>> "$OUT/snap.err"		# (its pages filled in: Sam, "trythis8")
snap 9-ready
python3 "$HERE/test-live-type.py" $VNC trythis8 2>> "$OUT/snap.err"
wait_for end 120 || snap 9-late
off 60
tell
for w in "asks who will use it ok" "nothing of anybody's ok" "a new person signed in ok"; do grep -q "LIVE: $w" "$LOG" || { say "FAIL no word of: $w"; good=; }; done
if [ -n "$LOCK" ]; then
    grep -q "LIVE: disk password changed ok" "$OUT/serial-2.log" || { say "FAIL the disk's password was not changed"; good=; }
    for n in 2 4; do grep -q "LIVE: encrypted ok" "$OUT/serial-$n.log" || { say "FAIL start $n was not encrypted"; good=; }; done
    say "=> somebody who doesn't know the disk's password"
    start serial-8.log -s 5,nvme,"$OUT/disk.raw",ser=$SERIAL
    open_disk "a wrong one" 6
    wait_for "wait: recovery" 200 || say "no word that Recovery is up"
    snap 10-no-password
    wait_for end 60
    off 60
    tell
    grep -q "LIVE: encrypted, it says" "$LOG" || good=
fi
grep -q "^FAIL no word" "$OUT/result.log" && good=
if [ -n "$good" ] && ! grep -q "LIVE: FAIL" "$OUT"/serial-?.log; then say PASS; else say FAIL; exit 1; fi
