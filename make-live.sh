#!/bin/sh
# packaging/make-live.sh — a USB stick that starts FreeBSD-X.
#
# Run as your own user, not root: the image is written from a list of files
# and their owners (makefs), so nothing is mounted and nothing is installed on
# this computer.
#
#   packaging/make-live.sh -i memstick.img [-p desktop.pkg] [-k kmod.pkg]
#                          [-w workdir] [-o out.img] [-b loader] [-K key.pub] [-T]
#
#   -i  FreeBSD's own USB installer image (…-amd64-memstick.img, 15.2 or
#       later: the base system is taken from the packages on it)
#   -p  the desktop (default: the newest freebsd-x-*.pkg in packaging/dist)
#   -k  the xdrm driver (default: the newest freebsd-x-kmod-*.pkg there)
#   -w  where to work, about 9 GB; it must be new or empty
#   -o  the image (default: FreeBSD-X-live.img in the work folder)
#   -f  a folder with the Wi-Fi firmware packages (default: fetched now, about 35 MB)
#   -b  the loader for computers with a BIOS (default: made now by bios-loader.sh, from
#       /usr/src; without that source their screen stays in text mode, with no desktop)
#   -K  the public key releases are signed with: an installed computer then finds its
#       updates (mkupdates.sh). Without it, it has no update source
#   -U  it installs on USB drives only, never on a disk in the computer: to try it on one
#       that's in use
#   -T  for the virtual machine test: also talks on the serial port
#
# What the desktop needs comes from pkg's cache on this computer, in the
# versions it was built with.
#
# Write it to a stick, as root (everything on the stick is lost):
#   dd if=FreeBSD-X-live.img of=/dev/daX bs=1m conv=sync status=progress
#
# The stick starts to the desktop of "live", with no sign-in (the password, for
# the sign-in screen and sudo-like questions, is "live"). It draws without the graphics
# chip (xdrm_fb), so it works on any computer that starts with UEFI, slowly; and on one
# with a BIOS, to try FreeBSD-X on it. (What it installs is for UEFI, so far.)

set -eu
export LC_ALL=C
HERE="$(cd "$(dirname "$0")" && pwd)"
STICK='' PKG='' KMOD='' WORK='' OUT='' TEST=0
usage() { sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 2; }
die() { echo "make-live: $*" >&2; exit 1; }
FWDIR= LOADER= UPKEY= USB=0
while getopts i:p:k:w:o:f:b:K:UT opt; do
    case $opt in
        i) STICK=$OPTARG ;; p) PKG=$OPTARG ;; k) KMOD=$OPTARG ;;
        w) WORK=$OPTARG ;; o) OUT=$OPTARG ;; f) FWDIR=$OPTARG ;; b) LOADER=$OPTARG ;; K) UPKEY=$OPTARG ;; U) USB=1 ;; T) TEST=1 ;; *) usage ;;
    esac
done
[ "$(id -u)" -ne 0 ] || die "run it as your own user; it needs no root"
[ -n "$STICK" ] || usage
[ -r "$STICK" ] || die "cannot read $STICK"
[ -n "$WORK" ] || die "give a work folder (-w), about 9 GB"
newest() { ls -t "$HERE"/dist/$1 2>/dev/null | head -1; }
[ -n "$PKG" ] || PKG=$(newest 'freebsd-x-[0-9]*.pkg')
[ -n "$KMOD" ] || KMOD=$(newest 'freebsd-x-kmod-*.pkg')
[ -r "$PKG" ] || die "no desktop package; build one first: $HERE/mkpkg.sh"
[ -z "$UPKEY" ] || [ -r "$UPKEY" ] || die "cannot read $UPKEY"
[ -r "$KMOD" ] || die "no driver package; build one first: $HERE/mkkmod.sh"
mkdir -p "$WORK"
WORK=$(cd "$WORK" && pwd)
[ -z "$(ls -A "$WORK")" ] || die "$WORK is not empty"
: "${OUT:=$WORK/FreeBSD-X-live.img}"
ROOT=$WORK/root META=$WORK/files.mtree LOG=$WORK/log
mkdir "$ROOT" "$WORK/repos" "$WORK/base" "$WORK/pkgs"
say() { echo "=> $*"; }

# ── FreeBSD, from its installer image ─────────────────────────────────────────
# MBR, its second slice FreeBSD's, in it a label with the file system 16
# sectors in. dump(8) reads one from a file, no mounting.
say "FreeBSD's packages, from $(basename "$STICK")"
sector=$(od -An -t u4 -j 470 -N 4 "$STICK" | tr -d ' ')
count=$(od -An -t u4 -j 474 -N 4 "$STICK" | tr -d ' ')
dd if="$STICK" of="$WORK/stick.ufs" bs=512 iseek=$((sector + 16)) count=$((count - 16)) 2>> "$LOG"
dump -0 -a -f "$WORK/stick.dump" "$WORK/stick.ufs" >> "$LOG" 2>&1 || die "no FreeBSD installer in it (see $LOG)"
rm "$WORK/stick.ufs"
(cd "$WORK/base" && printf '1\nn\n' | restore -x -y -f "$WORK/stick.dump" ./usr/freebsd-packages >> "$LOG" 2>&1) || true
rm "$WORK/stick.dump"
[ -d "$WORK/base/usr/freebsd-packages/offline" ] || die "no FreeBSD packages in it: 15.2 or later is needed"
echo "live: { url: \"file://$WORK/base/usr/freebsd-packages/offline\", enabled: yes }" > "$WORK/repos/live.conf"

release=$(ls "$WORK/base/usr/freebsd-packages/offline" | sed -n 's/^FreeBSD-runtime-\([0-9.]*\)\.pkg$/\1/p')
find_release() { find "$WORK/base" -name 'FreeBSD-runtime-[0-9]*.pkg' | head -1; }
[ -n "$release" ] || release=$(pkg query -F "$(find_release)" %v)
major=${release%%.*} minor=${release#*.}; minor=${minor%%[!0-9]*}
export ABI="FreeBSD:$major:amd64" OSVERSION="$major$(printf %02d "$minor")000"
# INSTALL_AS_USER and METALOG: files are ours on this disk, and their owners,
# modes and flags are written down for the image.
inroot() {
    pkg -r "$ROOT" -o REPOS_DIR="$WORK/repos" -o METALOG="$META" -o INSTALL_AS_USER=true \
        -o ASSUME_ALWAYS_YES=yes -o PKG_CACHEDIR="$WORK/cache" "$@" >> "$LOG" 2>&1
}
say "FreeBSD $release"
inroot update || die "its packages cannot be read (see $LOG)"
# The kerberos, execinfo and lib32 ones have libraries the desktop's packages use (curl's;
# gcc's, which openblas brings, are 32-bit). pkg is for the installer.
BASE="FreeBSD-set-minimal FreeBSD-kernel-generic FreeBSD-bluetooth FreeBSD-sound FreeBSD-devmatch
    FreeBSD-kerberos-lib FreeBSD-libexecinfo FreeBSD-clibs-lib32 FreeBSD-firmware-iwm pkg"
[ $TEST = 0 ] || BASE="$BASE FreeBSD-ctl"      # (test-usb-install.sh's made-up USB drive)
# shellcheck disable=SC2086  # names, one word each
inroot install $BASE || die "FreeBSD could not be installed (see $LOG)"

# ── The desktop and what it needs ─────────────────────────────────────────────
say "$(basename "$PKG" .pkg), $(basename "$KMOD" .pkg)"
# (mesa-dri: packages before 2026-12-25 did not ask for it.)
todo="$(pkg query -F "$PKG" %dn) mesa-dri" all=' ' missing=
while [ -n "$todo" ]; do
    next=
    for p in $todo; do
        case $all in *" $p "*) continue ;; esac
        all="$all$p "
        next="$next $(pkg query %dn "$p")"
        f=/var/cache/pkg/$(pkg query %n-%v "$p").pkg
        if [ -r "$f" ]; then ln -s "$f" "$WORK/pkgs/"; else missing="$missing $p"; fi
    done
    todo=$(echo $next)
done
[ -z "$missing" ] || die "not in pkg's cache; fetch them first (sudo pkg fetch$missing)"
ln -s "$(realpath "$PKG")" "$(realpath "$KMOD")" "$WORK/pkgs/"
inroot add "$WORK/pkgs/$(pkg query %n-%v mesa-dri).pkg" "$WORK/pkgs/$(basename "$PKG")" || die "the desktop could not be installed (see $LOG)"
inroot add "$WORK/pkgs/$(basename "$KMOD")" || die "the driver could not be installed (see $LOG)"

# ── Firmware for Wi-Fi cards ──────────────────────────────────────────────────
# The chip makers' own files, which FreeBSD's drivers load (iwlwifi: Intel's newer cards;
# rtw88, rtw89: Realtek; mt76: MediaTek; ath10k: Qualcomm): on the stick, so Wi-Fi works
# there, and for the installer to put on the disk. Older Intel cards' (iwm) come with
# FreeBSD. They are plain files in /boot/firmware, whatever the kernel.
FIRMWARE="wifi-firmware-iwlwifi-kmod wifi-firmware-rtw88-kmod wifi-firmware-rtw89-kmod wifi-firmware-mt76-kmod wifi-firmware-ath10k-kmod"
say "firmware for Wi-Fi cards"
if [ -z "$FWDIR" ]; then
    FWDIR=$WORK/fw
    # shellcheck disable=SC2086  # names, one word each
    pkg -o INSTALL_AS_USER=true fetch -y -U -o "$FWDIR" $FIRMWARE >> "$LOG" 2>&1 ||
        die "the Wi-Fi firmware could not be fetched (see $LOG); or give a folder of them with -f"
fi
find "$FWDIR" -name 'wifi-firmware-*.pkg' | while read -r f; do
    cp "$f" "$WORK/pkgs/$(pkg query -F "$f" %n-%v).pkg"      # (a fetched one has a hash in its name)
done
for p in $FIRMWARE; do
    f=$(ls "$WORK/pkgs/$p"-[0-9]*.pkg 2>/dev/null | head -1)
    [ -n "$f" ] || die "no package $p in $FWDIR"
    inroot add "$f" || die "$p could not be installed (see $LOG)"
done

# ── What the installer installs ───────────────────────────────────────────────
# A package repository on the stick, so installing needs no internet: these and what they
# need. The names are the installer's (core/xserver's install_plan.h).
say "the packages to install"
UPDATES=
if [ $TEST -eq 1 ]; then      # (a key for this test alone)
    openssl genrsa -out "$WORK/try.key" 2048 2>> "$LOG" && openssl rsa -in "$WORK/try.key" -pubout -out "$WORK/try.pub" 2>> "$LOG" || die "no key for the test"
    : "${UPKEY:=$WORK/try.pub}"
fi
if [ -n "$UPKEY" ]; then
    "$HERE/mkupdates.sh" -k "$UPKEY" -o "$WORK/pkgs" >> "$LOG" 2>&1 || die "no update source could be made (see $LOG)"
    UPDATES=freebsd-x-updates
else
    say "note: no update source (-K): what this stick installs finds no updates"
fi
INSTALLS="FreeBSD-set-base FreeBSD-kernel-generic pkg freebsd-x freebsd-x-kmod"
STICK_DIR=/usr/local/share/freebsdx-live
POOL=$ROOT$STICK_DIR/packages
mkdir -p "$ROOT$STICK_DIR/repos" "$WORK/none" "$WORK/check"
collect() { pkg -r "$WORK/none" -o REPOS_DIR="$WORK/repos" -o INSTALL_AS_USER=true -o ASSUME_ALWAYS_YES=yes "$@" >> "$LOG" 2>&1; }
collect update && collect fetch -d -o "$POOL" FreeBSD-set-base FreeBSD-kernel-generic pkg ||
    die "FreeBSD's packages could not be collected (see $LOG)"
cp -L "$WORK"/pkgs/*.pkg "$POOL/"
chmod 644 "$POOL"/*.pkg
pkg repo "$POOL" >> "$LOG" 2>&1 || die "no catalogue of them could be made (see $LOG)"
echo "stick: { url: \"file://$STICK_DIR/packages\", enabled: yes }" > "$ROOT$STICK_DIR/repos/stick.conf"
# What the installer installs besides (xinstalld reads this list).
# shellcheck disable=SC2086
printf '%s\n' $FIRMWARE $UPDATES > "$ROOT$STICK_DIR/extras"
# Is everything there? An installation is worked out from these alone, and not done.
echo "stick: { url: \"file://$POOL\", enabled: yes }" > "$WORK/check/stick.conf"
mkdir "$WORK/empty"
fromstick() { pkg --rootdir "$WORK/empty" --repo-conf-dir "$WORK/check" -o IGNORE_OSVERSION=yes -o INSTALL_AS_USER=true "$@" >> "$LOG" 2>&1; }
fromstick update -f || die "the catalogue cannot be read (see $LOG)"
# (A query first, which makes the empty system's package database: without one, or without
# -y when there's no terminal, -n says nothing at all. It says 1 when there's something to do.)
fromstick rquery %n freebsd-x || die "the desktop is not in the catalogue (see $LOG)"
# shellcheck disable=SC2086  # names, one word each
fromstick install -U -n -y $INSTALLS $FIRMWARE $UPDATES || true
tail -20 "$LOG" | grep -q "^Number of packages to be installed: " || die "something to install is missing (see $LOG)"

# For the test: security updates of FreeBSD's, made up. A small package of it with a later
# version, in a repository of its own, signed; the installed system gets it (rc.local.installed).
# And the loader's, with some bytes more at its end (they do nothing, but tell it from the other).
if [ $TEST -eq 1 ]; then
    try=$ROOT$STICK_DIR/try-update; mkdir -p "$try/repo" "$try/conf"
    for p in libbegemot bootloader; do
        b=$WORK/bump-$p; mkdir "$b"
        f=$(ls "$POOL"/FreeBSD-$p-[0-9]*.pkg | head -1); [ -n "$f" ] || die "no FreeBSD-$p to try an update with"
        tar -xf "$f" -C "$b" 2>> "$LOG"
        if [ $p = bootloader ]; then
            chmod u+w "$b/boot/loader.efi" && jot -b FBXNEWLOADER -s '' 42 | dd bs=512 conv=sync 2>/dev/null >> "$b/boot/loader.efi" && chmod u-w "$b/boot/loader.efi" || die "no made-up loader"
        fi
        python3 - "$b/+MANIFEST" <<'P' && pkg create -M "$b/+MANIFEST" -r "$b" -o "$try/repo" >> "$LOG" 2>&1 || die "no made-up update (see $LOG)"
import json, sys
m = json.load(open(sys.argv[1])); m["version"] += "p99"
json.dump(m, open(sys.argv[1], "w"))
P
    done
    pkg repo "$try/repo" "$WORK/try.key" >> "$LOG" 2>&1 || die "no made-up update (see $LOG)"
    openssl rsa -in "$WORK/try.key" -pubout -out "$try/key.pub" 2>> "$LOG"
    echo 'FreeBSD-base: { url: "file:///var/db/fbx-try-update/repo", signature_type: "pubkey", pubkey: "/var/db/fbx-try-update/key.pub", enabled: yes }' > "$try/conf/base.conf"
fi

# ── What makes it a live system ───────────────────────────────────────────────
# add type path owner group mode: for the list; the file or folder is there.
add() { echo "./$2 type=$1 uname=$3 gname=$4 mode=$5" >> "$META"; }
file() { cat > "$ROOT/$1"; add file "$1" root wheel "${2:-644}"; }
folder() { mkdir -p "$ROOT/$1"; add dir "$1" "$2" "$3" "$4"; }

say "settings"
file etc/fstab <<'EOF'
/dev/ufs/FBXLIVE	/	ufs	rw,noatime	1	1
tmpfs	/tmp	tmpfs	rw,mode=1777	0	0
proc	/proc	procfs	rw	0	0
EOF
file etc/rc.conf <<'EOF'
hostname="freebsd-x"
ifconfig_DEFAULT="DHCP"
background_dhclient="YES"
kld_list="xdrm xdrm_fb"
growfs_enable="YES"
xsessiond_enable="YES"
xsessiond_desktop="YES"
xsessiond_compositor="/usr/local/bin/freebsdx"
xsessiond_autologin="live"
freebsdx_wifi_enable="YES"
sendmail_enable="NONE"
EOF
# The loader for a BIOS, with graphics: FreeBSD's own has none. (A new file, not written over:
# /boot/loader and loader_lua are one file. What's installed on a disk has FreeBSD's own.)
if [ -z "$LOADER" ] && [ -d /usr/src/stand/i386 ]; then
    LOADER=$WORK/loader
    sh "$HERE/bios-loader.sh" "$LOADER" "$WORK/loader-build" >> "$LOG" 2>&1 || die "the BIOS loader could not be made (see $LOG)"
    rm -rf "$WORK/loader-build"
fi
if [ -n "$LOADER" ]; then
    rm -f "$ROOT/boot/loader"
    install -m 555 "$LOADER" "$ROOT/boot/loader"
else
    echo "   no FreeBSD source in /usr/src: on a computer with a BIOS the stick shows no desktop"
fi
serial=
[ "$TEST" -eq 0 ] || serial='boot_multicons="YES"
loader_menu_frame="ascii"
console="efi,vidconsole,comconsole"
autoboot_delay="1"'
file boot/loader.conf <<EOF
vfs.root.mountfrom="ufs:/dev/ufs/FBXLIVE"
screen.textmode="0"
$serial
EOF
file firstboot < /dev/null
# This is the live stick: without it xsessiond signs nobody in unasked, and installs nothing.
file etc/freebsdx-live < /dev/null
[ $USB = 0 ] || file etc/freebsdx-live-usb-only < /dev/null

# The desktop package's own script makes this account (it follows pkg's --rootdir); an older
# package's did not, so then here, the same way.
if ! pw -R "$ROOT" usershow xgreeter > /dev/null 2>&1; then
    for id in $(jot 100 900); do
        awk -F: -v id="$id" '$3 == id { exit 1 }' "$ROOT/etc/master.passwd" "$ROOT/etc/group" && break
    done
    pw -R "$ROOT" groupadd -n xgreeter -g "$id"
    pw -R "$ROOT" useradd -n xgreeter -u "$id" -g xgreeter -G video -c "FreeBSD-X sign-in screen" \
        -d /var/db/xgreeter -s /usr/sbin/nologin -w no
fi
echo live | pw -R "$ROOT" useradd -n live -u 1001 -c "Live" -G wheel,operator,video -s /bin/sh -d /home/live -h 0
folder var/db/xgreeter xgreeter xgreeter 700
folder home root wheel 755
folder home/live live live 755
for d in .config .config/freebsd-x; do folder "home/live/$d" live live 700; done
# Not locked when nobody touches it: whoever has the stick may not know the password.
# The installer first on the taskbar.
printf '%s\n' screenlock.enabled=0 screenlock.timeout=0 \
    shell.pinned=com.freebsdx.installer,com.freebsdx.files,com.freebsdx.browser,com.freebsdx.settings > "$ROOT/home/live/.config/freebsd-x/config"
add file home/live/.config/freebsd-x/config live live 600
file var/log/freebsdx.log 640 < /dev/null
for f in passwd:644 group:644 master.passwd:600 pwd.db:644 spwd.db:600; do
    add file "etc/${f%:*}" root wheel "${f#*:}"
done
if [ "$TEST" -eq 1 ]; then
    # A login prompt there would cut off whoever is writing (revoke).
    sed -i '' '/^ttyu0/s/onifconsole/off/' "$ROOT/etc/ttys"
    cc -O2 -static -o "$ROOT/usr/local/libexec/fbx-look" "$HERE/test-look.c" || die "test-look.c could not be built"
    add file usr/local/libexec/fbx-look root wheel 755
    file etc/rc.local 755 <<'EOF'
#!/bin/sh
# For test-live.sh only: tells the host, on the serial port, how it goes.
# (/dev/console is the screen.)
( exec > /dev/ttyu0 2>&1 < /dev/null
say() { echo; echo "LIVE: $*"; }
# whose, program
wait_for() { i=0; while ! pgrep -u "$1" -x "$2" > /dev/null && [ $i -lt 60 ]; do sleep 1; i=$((i + 1)); done; pgrep -u "$1" -x "$2" > /dev/null; }
say up
# test-installer.sh's own disk and no other, ever: this erases it. In bhyve, 20 GB to the
# byte, the serial number that test gives it, and on it nothing (the first MB all zeros), or
# only what that test puts there to look like a disk Windows had: its two kinds of
# partition and not a byte in the one for files.
nothing_in() { [ -z "$(dd if="/dev/$1" bs=1m count=1 2>/dev/null | tr -d '\0' | head -c 1)" ]; }
test_disk() {
    [ "$(sysctl -n kern.vm_guest)" = bhyve ] && [ -e /dev/nda0 ] &&
        [ "$(diskinfo nda0 | cut -f3)" = 21474836480 ] && case $(diskinfo -s nda0) in FBXTRYDISK) ;; FBXTRYLOCK) LOCK=1 ;; *) false ;; esac || return 1
    nothing_in nda0 && return 0
    [ "$(gpart show nda0 | awk '$1 != "=>" && $3 ~ /^[0-9]+$/ { printf "%s ", $4 }')" = "ms-reserved ms-basic-data " ] && nothing_in nda0p2
}
# FreeBSD-X onto it, with the helper the installer app uses, and into it a script that
# tells how it goes there (the installer itself puts nothing for tests in).
# Which disk, as the installer's page says it: the helper installs on the very one that was shown.
which_disk() { /usr/local/libexec/xinstalld disks | awk -F '\t' -v d="$1" '$1 == d { printf "disk=%s\ndisk_bytes=%s\ndisk_model=%s\ndisk_serial=%s\n", $1, $2, $4, $5 }'; }
LOCK=               # (FBXTRYLOCK: encrypted, with this password)
if test_disk; then
    wait_for live xshell || say "FAIL desktop by itself"
    sleep 15; say "wait: desktop"; sleep 6
    /usr/local/libexec/xinstalld disks
    { which_disk nda0
      printf 'login=sam\nfull_name=Sam Lee\npassword_hash=%s\n' "$(openssl passwd -6 trythis)"
      printf 'root_password=0\nhostname=tryout\nkeyboard=us\nlocale=en_US.UTF-8\ntimezone=Asia/Seoul\n'
      [ -z "$LOCK" ] || printf 'disk_password=battery staple\n'
    } | /usr/local/libexec/xinstalld run
    rc=$?
    echo "==== freebsdx-install.log"; tail -60 /var/log/freebsdx-install.log; cat /var/run/freebsdx-install
    zpool list 2>&1 | grep zroot && say "FAIL the disk was not let go of"
    if [ -n "$LOCK" ]; then
        [ ! -e /dev/nda0p4.eli ] || say "FAIL the encrypted disk was left open"
        zpool import 2>&1 | grep zroot && say "FAIL the pool can be seen with no password"
        grep -r "battery staple" /var/log /var/run /var/db /tmp && say "FAIL the disk's password was written down"
        [ -z "$(ls /var/backups/*.eli 2>/dev/null)" ] || say "FAIL a copy of the disk's keys is on the stick"
        echo "battery staple" | geli attach -j - /dev/nda0p4 || say "FAIL the disk does not open with its password"
    fi
    if [ $rc -eq 0 ] && mkdir -p /tmp/t && zpool import -f -N -R /tmp/t zroot && mount -t zfs zroot/ROOT/default /tmp/t; then
        cp /etc/rc.local.installed /tmp/t/etc/rc.local && chmod 755 /tmp/t/etc/rc.local
        cp -R /usr/local/share/freebsdx-live/try-update /tmp/t/var/db/fbx-try-update || say "FAIL no update to try later"
        printf 'boot_multicons="YES"\nconsole="efi,comconsole"\nautoboot_delay="1"\n' >> /tmp/t/boot/loader.conf
        sed -i '' '/^ttyu0/s/onifconsole/off/' /tmp/t/etc/ttys
        umount /tmp/t; zpool export zroot && say "install ok" || say "install FAIL (export)"
        [ -z "$LOCK" ] || geli detach nda0p4.eli
        # The same for the recovery partition it made.
        if mount /dev/gpt/fbx-recovery /tmp/t; then
            cp /etc/rc.local.recovery /tmp/t/etc/rc.local && cp /etc/rc.local.installed /tmp/t/etc/ && chmod 755 /tmp/t/etc/rc.local || say "FAIL no script for Recovery"
            printf 'boot_multicons="YES"\nconsole="efi,comconsole"\nautoboot_delay="1"\n' >> /tmp/t/boot/loader.conf
            sed -i '' '/^ttyu0/s/onifconsole/off/' /tmp/t/etc/ttys
            say "recovery $(df -h /tmp/t | tail -1)"
            [ -e /tmp/t/etc/freebsdx-recovery ] && [ ! -e /tmp/t/etc/freebsdx-live ] || say "FAIL recovery's marks"
            umount /tmp/t
        else say "FAIL no recovery partition"; fi
    else say "install FAIL (rc $rc)"; fi
    sleep 3; poweroff; exit
fi
# test-usb-install.sh: onto a USB drive, beside a disk of the computer's own that must stay as it is to the
# byte. Both made up, and no others ever: bhyve, their sizes to the byte, their serial numbers, nothing on them.
usb_test() {
    [ "$(sysctl -n kern.vm_guest)" = bhyve ] && [ -e /dev/nda0 ] && [ -e /dev/ada0 ] &&
        [ "$(diskinfo -s nda0)" = FBXTRYOWN ] && [ "$(diskinfo nda0 | cut -f3)" = 4294967296 ] &&
        [ "$(diskinfo -s ada0)" = FBXTRYUSB ] && [ "$(diskinfo ada0 | cut -f3)" -ge 21474836480 ] && nothing_in nda0 && nothing_in ada0
}
if usb_test; then
    wait_for live xshell || say "FAIL desktop by itself"
    # (The second may be a real USB drive, which test-usb-install.sh emptied and lent to this machine.)
    # The computer's own: names as any computer with FreeBSD-X or FreeBSD has them, the pool's above all.
    gpart create -s gpt nda0 > /dev/null && gpart add -t efi -s 64m -l fbx-efi nda0 > /dev/null && gpart add -t freebsd-swap -s 256m -l fbx-swap nda0 > /dev/null &&
        gpart add -t freebsd-ufs -s 256m -l fbx-recovery nda0 > /dev/null && newfs -U /dev/nda0p3 > /dev/null && mkdir -p /tmp/ownr && mount /dev/nda0p3 /tmp/ownr &&
        mkdir /tmp/ownr/etc && touch /tmp/ownr/etc/freebsdx-recovery && umount /tmp/ownr &&
        gpart add -t freebsd-zfs -l fbx-system nda0 > /dev/null && newfs_msdos -F 16 /dev/nda0p1 > /dev/null &&
        zpool create -f -m none -R /tmp/own zroot /dev/nda0p4 && zfs create -o mountpoint=none zroot/ROOT &&
        zfs create -o mountpoint=/ zroot/ROOT/default && echo mine > /tmp/own/mine && zpool set bootfs=zroot/ROOT/default zroot &&
        zpool export zroot && say "own disk made ok" || say "FAIL making the computer's own disk"
    say "own $(md5 -q /dev/nda0)"
    # bhyve has no USB drives. The second disk is given a name as they have (da0) by FreeBSD's own made-up
    # SCSI, and the tool that tells what is on USB says so of it. (Started from, it is ada0: a name that
    # changes, as a real drive's does without the stick beside it.)
    kldload -n ctl && ctladm create -b block -S FBXTRYUSB -o file=/dev/ada0 -o vendor=FBX -o product=TryDrive &&
        ctladm port -o on -p "$(ctladm portlist | awk '/camsim/ { print $1; exit }')" || say "FAIL making the USB drive"
    i=0; while [ ! -e /dev/da0 ] && [ $i -lt 20 ]; do sleep 1; i=$((i + 1)); done
    mv /sbin/camcontrol /sbin/camcontrol.real && printf '#!/bin/sh\n/sbin/camcontrol.real "$@" | sed "s/ on camsim0 bus/ on umass-sim0 bus/"\n' > /sbin/camcontrol &&
        chmod 755 /sbin/camcontrol && camcontrol devlist -v | tee /dev/stderr | grep -A 1 umass-sim0 | grep -q '(.*da0' && say "drive made ok" || say "FAIL no made-up USB drive"
    touch /etc/freebsdx-live-usb-only
    /usr/local/libexec/xinstalld disks
    install_on() {      # disk
        { which_disk "$1"
          printf 'login=sam\nfull_name=Sam Lee\npassword_hash=%s\n' "$(openssl passwd -6 trythis)"
          printf 'root_password=0\nhostname=tryout\nkeyboard=us\nlocale=en_US.UTF-8\ntimezone=Asia/Seoul\n'
        } | /usr/local/libexec/xinstalld run
    }
    install_on nda0 && say "FAIL it installs on the computer's own disk"
    grep -q "USB drives only" /var/log/freebsdx-install.log && say "own disk refused ok" || say "FAIL refused for another reason"
    install_on da0; rc=$?
    echo "==== freebsdx-install.log"; tail -60 /var/log/freebsdx-install.log; cat /var/run/freebsdx-install
    [ $rc -eq 0 ] || say "FAIL the installation (rc $rc)"
    say "own $(md5 -q /dev/nda0)"
    gpart show -l da0
    [ -z "$(gpart show -l da0 | grep -E ' fbx-(efi|swap|system|recovery) ')" ] || say "FAIL a name that another disk may have"
    p=$(zpool import 2>/dev/null | awk '$1 == "pool:" && $2 ~ /^fbxusb/ { print $2; exit }')
    if [ -n "$p" ] && mkdir -p /tmp/t && zpool import -f -N -R /tmp/t "$p" && mount -t zfs "$p/ROOT/default" /tmp/t; then
        cat > /tmp/t/etc/rc.local <<'USB' && chmod 755 /tmp/t/etc/rc.local || say "FAIL no script for the drive's system"
#!/bin/sh
# For test-usb-install.sh only, put in by the test: how the system on the USB drive starts.
# Started on a real computer from it: nothing of this, and an ordinary system.
[ "$(sysctl -n kern.vm_guest)" = bhyve ] || exit 0
( exec > /dev/ttyu0 2>&1 < /dev/null
say() { echo; echo "LIVE: $*"; }
wait_for() { i=0; while ! pgrep -u "$1" -x "$2" > /dev/null && [ $i -lt 90 ]; do sleep 1; i=$((i + 1)); done; pgrep -u "$1" -x "$2" > /dev/null; }
say up
case $(mount | head -1) in fbxusb*) say "from its own pool ok" ;; *) say "FAIL started from $(mount | head -1)" ;; esac
[ "$(zpool list -H -o name | wc -l | tr -d ' ')" = 1 ] || say "FAIL another pool is open: $(zpool list -H -o name | tr '\n' ' ')"
cat /etc/fstab; swapinfo; mount
swapinfo | grep -q nda0 && say "FAIL it swaps to the computer's disk"
[ "$(swapinfo | wc -l)" -gt 1 ] && say "swap ok" || say "FAIL no swap"
mount | grep -E '(nda0|gpt/fbx-efi) ' && say "FAIL it uses the computer's EFI partition"
mount | grep -q ' on /boot/efi ' && say "efi ok" || say "FAIL its own EFI partition is not there"
wait_for xgreeter freebsdx && say "sign-in screen ok (${i}s)" || say "FAIL sign-in screen"
sleep 12; say "wait: sign-in"; sleep 5
wait_for sam xshell && say "desktop ok (${i}s)" || say "FAIL desktop after signing in"
sleep 15; say "wait: signed-in"; sleep 6
pgrep -u sam -x xshell > /dev/null || say "FAIL desktop went away"
echo "==== freebsdx.log"; tail -40 /var/log/freebsdx.log
# The computer has a Recovery, and it isn't this system's: neither offered here nor brought up to date.
[ -c /dev/gpt/fbx-recovery ] && [ ! -e /boot/lua/local.lua ] || say "FAIL not as the computer's Recovery is found"
printf 'network={\n}\n' >> /etc/wpa_supplicant.conf; /usr/local/libexec/freebsdx-update recovery
[ ! -s /var/log/freebsdx-recovery.log ] && say "other recovery left alone ok" || { say "FAIL it went to the computer's Recovery"; cat /var/log/freebsdx-recovery.log; }
say "own $(md5 -q /dev/nda0)"
say end; sleep 5; poweroff ) &
USB
        printf 'boot_multicons="YES"\nconsole="efi,comconsole"\nautoboot_delay="1"\n' >> /tmp/t/boot/loader.conf
        sed -i '' '/^ttyu0/s/onifconsole/off/' /tmp/t/etc/ttys
        umount /tmp/t; zpool export "$p" && say "install ok" || say "FAIL export"
    else say "FAIL no pool with a name of its own"; zpool import; fi
    sleep 3; poweroff; exit
fi
wait_for live xshell && say "desktop by itself ok (${i}s)" || say "FAIL desktop by itself"
grep -q "sign-in screen started" /var/log/freebsdx.log && say "FAIL a sign-in screen came first"
sleep 12; say "wait: desktop"; sleep 8
pgrep -u live -x installer > /dev/null || say "FAIL the Installer did not open by itself"
pgrep -u live -x xshell > /dev/null || say "FAIL desktop went away"
su -m live -c "env HOME=/home/live XDG_RUNTIME_DIR=/var/run/xdg/live /usr/local/bin/xsession sign-out" || say "FAIL signing out"
wait_for xgreeter freebsdx && say "sign-in screen ok (${i}s)" || say "FAIL sign-in screen"
sleep 12; say "wait: sign-in"; sleep 5
wait_for live xshell && say "desktop ok (${i}s)" || say "FAIL desktop after signing in"
sleep 15
pgrep -u live -x xshell > /dev/null || say "FAIL desktop went away again"
say "disk $(df -h / | tail -1)"
say "memory $(sysctl -n hw.physmem hw.usermem | tr '\n' ' ')"
ps -axo user,pid,command | grep -E 'freebsdx|xshell|xsession|xlogd' | grep -v grep
echo "==== freebsdx.log"; tail -60 /var/log/freebsdx.log
for f in /home/live/.local/state/freebsdx/freebsdx.log /var/db/xgreeter/.local/state/freebsdx/freebsdx.log; do echo "==== $f"; tail -80 "$f"; done
echo "==== messages"; grep -iE 'error|fail|not found|signal' /var/log/messages | tail -30
say end; sleep 5; poweroff ) &
EOF
    file etc/rc.local.recovery 755 <<'EOF'
#!/bin/sh
# For test-installer.sh only, put in by the test: Recovery, come up by itself after two starts
# that failed (made up), repairs the installed system with the helper its app uses.
( exec > /dev/ttyu0 2>&1 < /dev/null
say() { echo; echo "LIVE: $*"; }
wait_for() { i=0; while ! pgrep -u "$1" -x "$2" > /dev/null && [ $i -lt 90 ]; do sleep 1; i=$((i + 1)); done; pgrep -u "$1" -x "$2" > /dev/null; }
X=/usr/local/libexec/xrecoverd
run() { rc=0; $X run || rc=$?; echo "-- rc $rc"; cat /var/run/freebsdx-recovery; [ $rc -eq 0 ] && say "$1 ok" || say "FAIL $1"; }
say up in recovery
[ "$(ls /dev/dri | grep -c '^card')" = 1 ] || say "FAIL not one display: $(ls /dev/dri | tr '\n' ' ')"
mount | grep -q "gpt/fbx-recovery on / " || say "FAIL not from its own partition: $(mount | head -1)"
wait_for live xshell && say "desktop ok (${i}s)" || say "FAIL desktop"
wait_for live recovery && say "its app opened" || say "FAIL its app did not open"
sleep 15; say "wait: recovery"; sleep 8
$X look; echo "-- rc $?"; cat /var/run/freebsdx-recovery.list
if geli dump /dev/gpt/fbx-system > /dev/null 2>&1; then
    grep -q "^locked" /var/run/freebsdx-recovery.list && say "encrypted, it says" || say "FAIL it does not say that the disk is encrypted"
    if [ -e /var/db/fbx-erased ]; then say end; sleep 5; poweroff; exit; fi     # (the start with no password)
    printf 'not this one' | $X disk && say "FAIL it takes a wrong password for the disk"
    printf 'shorter horse' | $X disk && say "disk open ok" || say "FAIL opening the disk"
    $X look; cat /var/run/freebsdx-recovery.list
fi
if [ -e /var/db/fbx-tried ]; then
    # The second time: everything removed. A text known to be on the disk can be found by looking
    # through all of it, before; and not after. (The disk as it is when it's open, if it's encrypted.)
    raw=/dev/gpt/fbx-system        # (opened, an encrypted one has this name and .eli)
    if geli dump $raw > /dev/null 2>&1; then raw=$raw.eli; fi
    [ -e $raw ] || say "FAIL the disk is closed: nothing to look through"
    # (The words are put together here: this script itself has neither.)
    found() { zpool export zroot 2>/dev/null; timeout 600 /usr/local/libexec/fbx-look $raw "FBX""KNOWNTEXT" "FBX""SCRIPTTEXT" > /var/tmp/hits || say "FAIL looking through the disk"; n=$(wc -l < /var/tmp/hits); echo $n; }
    # Where what was left is, what it is, and whether ZFS has that place in use (4 MB of labels come first).
    where() {
        head -20 /var/tmp/hits
        timeout 240 zdb -e -p /dev/gpt -mmmm zroot > /var/tmp/maps 2>&1; echo "maps: $(wc -l < /var/tmp/maps) lines"; head -12 /var/tmp/maps
        grep -m 3 -i range /var/tmp/maps; grep -v "^  " /var/log/freebsdx-recovery.log | tail -90
        for h in $(cut -d: -f1 /var/tmp/hits | awk '{ b = int($1 / 4096) } b != last { print b; last = b }' | head -5); do
            a=$(printf %012x $((h * 4096 - 4194304)))
            echo "==== at $a, in the piece of 512 MB number $(((h * 4096 - 4194304) / 536870912))"
            dd if=$raw bs=4096 skip="$h" count=1 2>/dev/null | strings -n 6 | grep -a -A 1 "FBX" | head -4
            for by in -1 1 2 3; do echo "$by: $(dd if=$raw bs=4096 skip=$((h + by)) count=1 2>/dev/null | hexdump -n 16 -C | head -1)"; done
            awk -v a="x$a" '/ (ALLOC|FREE): txg/ { t = $0 } $3 ~ /^[AF]$/ && $4 == "range:" || $2 ~ /^[AF]$/ && $3 == "range:" {
                for (i = 1; $i != "range:"; ++i); split($(i + 1), r, "-"); if (a >= "x" r[1] && a <= "x" r[2]) print t " | " $0 }' /var/tmp/maps | tail -12
        done
        zpool import -f -N -R /tmp/r zroot && zpool status -i zroot && zpool history -i zroot | tail -60
        for n in 1 2 3 4 5 6 7 8; do zpool sync zroot; done
        zpool initialize -u zroot; zpool initialize zroot && timeout 400 zpool wait -t initialize zroot
        say "overwritten once more: $(found) left"
        head -20 /var/tmp/hits
    }
    n=$(found); [ "${n:-0}" -gt 0 ] && { say "known text is on the disk ok ($n)"; grep SCRIPT /var/tmp/hits || :; } || say "FAIL the known text cannot be found even before"
    printf 'sam\ntrythis' | $X unlock && say "unlock ok" || say "FAIL unlock"
    cat /var/run/freebsdx-recovery.list
    ( while sleep 10; do tail -1 /var/log/freebsdx-recovery.log; grep -E "^(percent|say)=" /var/run/freebsdx-recovery | tr '\n' ' '; echo; done ) & w=$!
    echo what=erase | run erase; kill $w
    grep -q "^error=left" /var/run/freebsdx-recovery && { say "FAIL something was left"; cat /var/log/freebsdx-recovery.log; }
    [ -e $raw ] || say "FAIL the disk is closed: nothing to look through"
    n=$(found); [ "$n" = 0 ] && say "known text is gone ok" || { say "FAIL the known text is still on the disk ($n)"; where; }
    if mkdir -p /tmp/r && zpool import -f -N -R /tmp/r zroot && e=$(zfs list -H -o name -r zroot/ROOT | grep '/reset\.') && mount -t zfs "$e" /tmp/r; then
        zfs list -t all
        [ -e /tmp/r/usr/local/etc/freebsdx/new-computer ] && ! awk -F: '$3 >= 1000 && $3 < 60000 { f = 1 } END { exit !f }' /tmp/r/etc/passwd && say "nobody there ok" || say "FAIL not a new computer"
        cp /etc/rc.local.installed /tmp/r/etc/rc.local && chmod 755 /tmp/r/etc/rc.local && sed -i '' '/^ttyu0/s/onifconsole/off/' /tmp/r/etc/ttys || say "FAIL no script for the new system"
        umount /tmp/r
    else say "FAIL no new system"; fi
    zpool export zroot || say "FAIL the new system's disk is still in use"
    touch /var/db/fbx-erased; say end; sleep 5; poweroff; exit
fi
touch /var/db/fbx-tried
grep -q "^admin.sam.Sam Lee" /var/run/freebsdx-recovery.list && say "look ok" || say "FAIL look"
echo what=check | $X run && say "FAIL it repairs with no password"
printf 'sam\nnot this' | $X unlock && say "FAIL it takes a wrong password"
printf 'sam\ntrythis' | $X unlock && say "unlock ok" || say "FAIL unlock"
cat /var/run/freebsdx-recovery.list
echo what=check | run check
# People's files to a stick: the second disk. A big partition and one that's too small, both FAT
# as sticks are. (The desktop opens a stick in /media before it asks for this.)
FAT="mount_msdosfs -o nosuid -L C.UTF-8 -u 1001 -g 1001 -m 0644 -M 0755"      # (as xsessiond's disk.mount)
gpart create -s mbr ada0 > /dev/null && gpart add -t fat32lba -s 1500M ada0 > /dev/null && gpart add -t fat32lba -s 64M ada0 > /dev/null &&
    newfs_msdos -F 32 -c 8 -L HOLIDAY /dev/ada0s1 > /dev/null && newfs_msdos -F 16 -L SMALL /dev/ada0s2 > /dev/null &&
    mkdir -p /media/ada0s1 /media/ada0s2 && $FAT /dev/ada0s1 /media/ada0s1 && $FAT /dev/ada0s2 /media/ada0s2 || say "FAIL making a stick"
printf 'what=copy\nlogin=ann\nto=ada0s2\n' | $X run && say "FAIL it copies to a stick that is too small"
grep "room:" /var/run/freebsdx-recovery && [ -z "$(ls /media/ada0s2)" ] && say "too small ok" || say "FAIL it does not say that the stick is too small"
printf 'what=copy\nlogin=sam\nto=ada0s3\n' | $X run && say "FAIL it copies to a stick that is not there"
printf 'what=copy\nlogin=sam\nto=ada0s1\n' | run "copy sam"
printf 'what=copy\nlogin=ann\nto=ada0s1\n' | run "copy ann"
umount /media/ada0s1 && fsck_msdosfs -n /dev/ada0s1 && $FAT -o ro /dev/ada0s1 /media/ada0s1 || say "FAIL the stick is damaged"
find /media/ada0s1 | head -60
same() { [ "$(cat "$1" 2>/dev/null | md5)" = "$2" ] && say "copied: $3 ok" || say "FAIL not copied: $3"; }
sam=$(echo /media/ada0s1/Files\ of\ sam\ *) ann=$(echo /media/ada0s1/Files\ of\ ann\ *)
same "$sam/편지.txt" "$(echo dear | md5)" "a Korean name"
same "$sam/What_ 12_30.txt" "$(echo when | md5)" "a name FAT refuses"
same "$sam/Pictures/2026/big" "$(seq 1 3000000 | md5)" "a big file"
same "$ann/hers" "$(seq 1 12000000 | md5)" "a file system of her own"
[ -e "$sam/secret" ] && say "FAIL a link was followed"
[ -d "$sam/.cache" ] && say "FAIL the cache was copied"
umount /media/ada0s1; umount /media/ada0s2
# The system as it was installed, with today's accounts: made, and looked into. (Going back,
# after it, is what the next start is; the one after that starts this.)
grep -q "^fresh" /var/run/freebsdx-recovery.list && say "can be reset, it says" || say "FAIL it does not say that it can be reset"
# (Its own files broken first, as somebody might: none of that may come along, its name and networks do.)
if mkdir -p /tmp/r && zpool import -f -N -R /tmp/r zroot && mount -t zfs "$(zpool get -H -o value bootfs zroot)" /tmp/r; then
    cp -p /tmp/r/etc/rc.conf /tmp/rc.was; cp -p /tmp/r/boot/loader.conf /tmp/loader.was
    printf 'kld_list="fbx_not_there"\nxsessiond_enable="NO"\nifconfig_fbx0="inet 192.0.2.7/24"\nif broken\n' >> /tmp/r/etc/rc.conf
    echo 'vfs.root.mountfrom="zfs:nowhere"' >> /tmp/r/boot/loader.conf
    umount /tmp/r && zpool export zroot && say "broken first" || say "FAIL the broken system's disk is still in use"
else say "FAIL the system's files could not be broken"; fi
echo what=reset | run reset
if mkdir -p /tmp/r && zpool import -f -N -R /tmp/r zroot && e=$(zfs list -H -o name -r zroot/ROOT | grep '/reset\.') && mount -t zfs "$e" /tmp/r; then
    [ "$(zpool get -H -o value bootfs zroot)" = "$e" ] && say "starts it ok" || say "FAIL the computer does not start the reset system"
    [ ! -e /tmp/r/var/db/fbx-added ] && [ ! -e /tmp/r/etc/rc.local ] && say "nothing added since ok" || say "FAIL the reset system has what was added later"
    grep -q 'fbx_not_there\|xsessiond_enable="NO"\|if broken' /tmp/r/etc/rc.conf || grep -q nowhere /tmp/r/boot/loader.conf && say "FAIL what was broken came along" || say "the system's files as installed ok"
    sh -n /tmp/r/etc/rc.conf && grep -q '^hostname="tryout"' /tmp/r/etc/rc.conf && grep -q '^ifconfig_fbx0="inet 192.0.2.7/24"' /tmp/r/etc/rc.conf && say "its name and networks ok" || { say "FAIL its name or networks"; cat /tmp/r/etc/rc.conf; }
    grep -q fbx_not_there /tmp/r/var/backups/before-reset/rc.conf && [ "$(stat -f %Lp /tmp/r/var/backups/before-reset)" = 700 ] && say "the old ones put aside ok" || say "FAIL the old files are not there to look at"
    [ -s /tmp/r/etc/fstab ] || say "FAIL no fstab"
    # (Its own mark, to tell the copies of this script apart.)
    sed 's/FBX''SCRIPTTEXT\./FBX''SCRIPTTEXT, of the reset system./' /etc/rc.local.installed > /tmp/r/etc/rc.local && chmod 755 /tmp/r/etc/rc.local && sed -i '' '/^ttyu0/s/onifconsole/off/' /tmp/r/etc/ttys || say "FAIL no script for the reset system"
    umount /tmp/r
else say "FAIL no reset system"; fi
# (The broken one whole again: an earlier start of this test's is still to come from it.)
for e in $(zfs list -H -o name -d 1 zroot/ROOT | grep '^zroot/ROOT/' | grep -v '/reset\.'); do
    mount -t zfs "$e" /tmp/r || { say "FAIL $e could not be opened"; continue; }
    grep -q fbx_not_there /tmp/r/etc/rc.conf && { cp -p /tmp/rc.was /tmp/r/etc/rc.conf; cp -p /tmp/loader.was /tmp/r/boot/loader.conf; }
    umount /tmp/r
done
zpool export zroot || say "FAIL the reset system's disk is still in use"
printf 'what=goback\nenv=before-try\n' | run goback
printf 'what=password\nlogin=sam\npassword_hash=%s\n' "$(openssl passwd -6 trythat)" | run password
zpool list 2>&1 | grep zroot && say "FAIL the disk was not let go of"
mount | grep fbx-system && say "FAIL the system is still mounted"
awk -F: '($1 == "root" || $1 == "live") && $2 !~ /^\*/ { exit 1 }' /etc/master.passwd || say "FAIL a known password works here"
cat /var/log/freebsdx-recovery.log
echo "==== freebsdx.log"; tail -40 /var/log/freebsdx.log
say end; sleep 5; poweroff ) &
EOF
    file etc/rc.local.installed 755 <<'EOF'
#!/bin/sh
# For test-installer.sh only, put in by the test: how the installed system starts.
( exec > /dev/ttyu0 2>&1 < /dev/null
say() { echo; echo "LIVE: $*"; }
wait_for() { i=0; while ! pgrep -u "$1" -x "$2" > /dev/null && [ $i -lt 90 ]; do sleep 1; i=$((i + 1)); done; pgrep -u "$1" -x "$2" > /dev/null; }
say up
if [ -e /usr/local/etc/freebsdx/new-computer ]; then
    # Everything was removed: in the sign-in screen's place, a page that asks who will use it.
    wait_for xgreeter installer && say "asks who will use it ok (${i}s)" || say "FAIL nobody is asked who will use it"
    sleep 12; say "wait: first page"; sleep 6
    pgrep -x xlogin > /dev/null && say "FAIL a sign-in screen, with nobody to sign in"
    [ "$(hostname)" = freebsd-x ] || say "FAIL the name is still $(hostname)"
    [ -z "$(ls /home)" ] && [ ! -e /etc/wpa_supplicant.conf ] && say "nothing of anybody's ok" || say "FAIL left: $(ls /home /etc/wpa_supplicant.conf)"
    # The person, as the page asks for them: xsessiond's own steps (its pages have their test, e2e new-computer).
    wait_for sam xshell && say "a new person signed in ok (${i}s)" || say "FAIL no new person signed in"
    id sam | grep wheel | grep -q video || say "FAIL the new person's groups: $(id sam)"
    [ ! -e /usr/local/etc/freebsdx/new-computer ] || say "FAIL the mark is still there"
    zfs list -t all; echo "==== freebsdx.log"; tail -40 /var/log/freebsdx.log
    say end; sleep 5; poweroff; exit
fi
say "clock $(date +%s)"
[ -e /etc/wall_cmos_clock ] || say "FAIL the clock is not taken as local time, after Windows"
# (The first start: afterwards the boot menu is told that two failed. The second: after Recovery.)
again=; [ -e /var/db/fbx-try-again ] && again=1
wait_for xgreeter freebsdx && say "sign-in screen ok (${i}s)" || say "FAIL sign-in screen"
grep -q "without a password" /var/log/freebsdx.log && say "FAIL somebody was signed in unasked"
sleep 12; say "wait: sign-in"; sleep 5
wait_for sam xshell && say "desktop ok (${i}s)" || say "FAIL desktop after signing in"
sleep 15; say "wait: signed-in"; sleep 6
pgrep -u sam -x xshell > /dev/null || say "FAIL desktop went away"
[ "$(hostname)" = tryout ] || say "FAIL the name is $(hostname)"
[ "$(date +%Z)" = KST ] || say "FAIL the time zone is $(date +%Z)"
id sam | grep wheel | grep -q video || say "FAIL sam's groups: $(id sam)"
[ "$(stat -f '%Su %Lp' /home/sam)" = "sam 700" ] || say "FAIL sam's folder: $(stat -f '%Su %Lp' /home/sam)"
awk -F: '$1 == "root" && $2 !~ /^\*/ { exit 1 }' /etc/master.passwd || say "FAIL root can sign in"
awk -F: '$2 == "" { bad = 1 } END { exit bad }' /etc/master.passwd || say "FAIL an account with no password"
if bectl list -H | awk '$1 ~ /^reset\./ && $2 ~ /N/ { ok = 1 } END { exit !ok }'; then
    # The last start: the reset system. (What's above is true of it too: sam signs in, the name, the clock.)
    say "the reset system starts ok"
    # (By the loader of the update, which is newer than this system.)
    grep -qa FBXNEWLOADER /boot/efi/EFI/freebsd/loader.efi && say "started by the new loader ok" || say "FAIL the EFI partition has another loader"
    [ ! -e /var/db/fbx-added ] || say "FAIL it has what was added later"
    [ "$(cat /home/sam/편지.txt)" = dear ] && [ "$(stat -f %Su /home/ann/hers)" = ann ] && id ann > /dev/null && say "people and files stayed ok" || say "FAIL somebody or their files are gone"
    pkg check -d -a -q && pkg check -s -q freebsd-x && say "its packages ok" || say "FAIL the reset system's packages"
    # (And this script's own: FBXSCRIPTTEXT.)
    # A text to look for on the raw disk once everything has been removed; and to Recovery again.
    jot -r -c 200000 A Z | rs -g0 0 40 | sed 's/^/FBXKNOWNTEXT /' > /home/sam/known && chown sam /home/sam/known && sync || say "FAIL no known text"
    # (As Settings' Open Recovery asks for it: xsessiond's restartToRecovery().)
    zfsbootcfg -n freebsd:nvstore -k freebsdx_starts -v recovery || say "FAIL asking for Recovery"
    bectl list; echo "==== freebsdx.log"; tail -40 /var/log/freebsdx.log
    say end; sleep 5; poweroff; exit
fi
[ ! -e /etc/freebsdx-live ] || say "FAIL it thinks it is the stick"
# (Neither the installer nor, at the fourth start, Recovery leaves what lets "live" in unasked.)
for m in live recovery; do
    [ ! -e /etc/freebsdx-$m ] && [ ! -L /etc/freebsdx-$m ] || say "FAIL /etc/freebsdx-$m on the installed system"
done
/usr/local/libexec/xrecoverd look && say "FAIL it would repair itself from here"
/usr/local/libexec/xinstalld run < /dev/null && say "FAIL it would install here"
[ "$(ls /dev/dri | grep -c '^card')" = 1 ] || say "FAIL not one display: $(ls /dev/dri | tr '\n' ' ')"
grep '^kld_list="xdrm xdrm_fb"' /etc/rc.conf || say "FAIL the driver for this display: $(grep kld_list /etc/rc.conf)"
[ -f /boot/firmware/rtw88/rtw8723d_fw.bin ] || say "FAIL no Wi-Fi firmware"
mount | grep -q /boot/efi || say "FAIL no /boot/efi"
swapinfo | grep -q nda || say "FAIL no swap"
# /tmp in memory (it was a dataset, emptied at each start), no bigger than a quarter of it.
# (mount -p doesn't show tmpfs's size: its own is looked at, in KB, and fstab.)
mount -p | awk '$2 == "/tmp" && $3 == "tmpfs" && $4 ~ /nosuid/ { ok = 1 } END { exit !ok }' &&
    [ "$(df -k /tmp | awk 'NR == 2 { print $2 }')" -le 2097152 ] && grep -q '^tmpfs[[:space:]]*/tmp[[:space:]].*size=' /etc/fstab &&
    say "tmp in memory ok" ||
    say "FAIL /tmp isn't in memory: $(mount -p | awk '$2 == "/tmp"'); $(df -k /tmp | awk 'NR == 2'); $(grep /tmp /etc/fstab)"
zfs list -H -o name zroot/tmp 2>/dev/null && say "FAIL a zroot/tmp dataset"
# The sign-in screen before the network: xsessiond ordered before netif, and its first line,
# said before syslogd was up, kept for it with its time (a keeper is still there).
order=$(rcorder /etc/rc.d/* /usr/local/etc/rc.d/* 2>/dev/null | sed 's|.*/||' | grep -n -x -E 'xsessiond|netif|syslogd' | tr '\n' ' ')
case "$order" in
    *:xsessiond\ *:netif\ *:syslogd\ ) grep -q 'xsessiond\[[0-9]*\]: xsessiond: started' /var/log/freebsdx.log &&
        [ "$(pgrep -x xsessiond | wc -l | tr -d ' ')" = 2 ] && say "sign-in first ok" ||
        say "FAIL xsessiond's first lines: $(grep -c 'xsessiond: started' /var/log/freebsdx.log) in freebsdx.log, $(pgrep -x xsessiond | wc -l | tr -d ' ') xsessiond";;
    *) say "FAIL the start's order: $order";;
esac
if geli status; then
    zpool status zroot | grep -q 'nda0p4\.eli' && swapinfo | grep -q 'nda0p3\.eli' && say "encrypted ok" || say "FAIL not all of it is encrypted"
fi
if [ -z "$again" ] && [ -e /dev/nda0p4.eli ]; then
    # Its password changed while it's in use, by the same commands as Settings' (xsessiond, disk.password).
    # The starts after this one are typed the new one.
    zpool list -vHP zroot
    [ "$(zpool list -vHP zroot | awk '$1 ~ "^/dev/" { print $1 }')" = /dev/nda0p4.eli ] || say "FAIL the pool's disk isn't found"
    echo "not this one" | geli attach -C -j - /dev/nda0p4 && say "FAIL a wrong password is taken for the current one"
    echo "battery staple" | geli attach -C -j - /dev/nda0p4 || say "FAIL the right password isn't"
    geli dump /dev/nda0p4 | grep "keys: 0x01" || say "FAIL not one password at first: $(geli dump /dev/nda0p4 | grep keys)"
    echo "shorter horse" | geli setkey -n 1 -J - /dev/nda0p4 && echo "shorter horse" | geli attach -C -n 1 -j - /dev/nda0p4 &&
        echo "battery staple" | geli attach -C -n 0 -j - /dev/nda0p4 && geli delkey -n 0 /dev/nda0p4 &&
        geli dump /dev/nda0p4 | grep "keys: 0x02" && say "disk password changed ok" || say "FAIL changing the disk's password"
    echo "battery staple" | geli attach -C -j - /dev/nda0p4 && say "FAIL the old password still opens the disk"
fi
pkg check -d -a -q || say "FAIL packages missing"
say "packages $(pkg info -q | wc -l | tr -d ' '), $(zpool list -H -o size,alloc,health zroot | tr '\t' ' ')"
zfs list; cat /etc/fstab /etc/rc.conf; cat /usr/local/etc/freebsdx/first-start
zpool status zroot; bectl list
# What a reset goes back to: there, with the desktop and without anybody's account.
# (Its name moves to another version when one is gone back to or reset to.)
shot=/tmp/as-installed; mkdir -p $shot
mount -t zfs -o ro "$(zfs list -H -t snapshot -o name -r zroot/ROOT | grep '@as-installed$')" $shot || say "FAIL no snapshot of the system as installed"
if [ -x $shot/usr/local/bin/freebsdx ] && ! awk -F: '$3 >= 1000 && $3 < 60000 { found = 1 } END { exit !found }' $shot/etc/passwd &&
    grep -q '^root:\*:' $shot/etc/master.passwd; then say "the system as installed is kept ok"
else say "FAIL the system as installed isn't kept"; fi
umount $shot
kenv freebsdx_starts || say "FAIL the boot menu does not count"
if [ -n "$again" ]; then
    bectl list -H | awk '$1 == "before-try" && $2 ~ /N/ { ok = 1 } END { exit !ok }' && say "went back ok" || say "FAIL it did not go back"
    # Updates: the installed system knows where the desktop's are and the key (no network here, so
    # the list can't be had); and it installs one of FreeBSD's, made up, with the updater
    # xsessiond runs, as root, on the real pool.
    [ -s /usr/local/etc/ssl/freebsd-x-repo.pub ] && pkg -vv | grep -q '^ *FreeBSD-X: {' && say "update source ok" || say "FAIL no update source for the desktop"
    old=$(pkg query %v FreeBSD-libbegemot); D=/var/db/fbx-try-update U=/usr/local/libexec/freebsdx-update
    export FBX_UPDATE_BASE=$D/conf
    $U check; cat /var/run/freebsdx-update
    grep -q '^state=available' /var/run/freebsdx-update && grep -q '^note=Security updates for FreeBSD can' /var/run/freebsdx-update && say "update found ok" || say "FAIL FreeBSD's update was not found"
    [ "$(pkg query %v FreeBSD-libbegemot)" = "$old" ] || say "FAIL looking for updates installed one"
    $U install; cat /var/run/freebsdx-update
    [ "$(pkg query %v FreeBSD-libbegemot)" = "${old}p99" ] && grep -q '^state=installed' /var/run/freebsdx-update && say "update installed ok" || { say "FAIL FreeBSD's update was not installed"; cat /var/log/freebsdx-update.log; }
    be=$(bectl list -H | awk '$1 ~ /^freebsdx-/ && $2 == "-" { print $1 }' | tail -1)
    [ -n "$be" ] && at=$(bectl mount "$be") && [ "$(pkg -r "$at" query %v FreeBSD-libbegemot)" = "$old" ] && bectl umount "$be" && say "restore point ok" || say "FAIL no way back from the update"
    unset FBX_UPDATE_BASE
    pkg check -s -q FreeBSD-libbegemot && pkg check -s -q FreeBSD-bootloader || say "FAIL the updated files are not right"
    # The loader on the EFI partition is the new one too, in both its places: the starts after this one use it.
    grep "^The loader:" /var/log/freebsdx-update.log; ls -lR /boot/efi/EFI
    grep -qa FBXNEWLOADER /boot/loader.efi && cmp /boot/loader.efi /boot/efi/EFI/freebsd/loader.efi && cmp /boot/loader.efi /boot/efi/EFI/BOOT/BOOTX64.EFI &&
        [ ! -e /var/db/freebsdx-loader ] && say "new loader ok" || say "FAIL the loader on the EFI partition was not renewed"
    # The recovery partition gets the same, of what it has (the loader; not libbegemot, which the
    # stick it's a copy of doesn't have): as if this system had started since. (pkg keeps no copy of
    # what it takes from a folder; fetched, there's one.)
    mkdir -p /var/cache/pkg; cp $D/repo/FreeBSD-*p99.pkg /var/cache/pkg/
    FBX_UPDATE_BOOTED=$(($(date +%s) + 60)) lockf -t 120 /var/run/freebsdx-recovery.lock $U recovery; cat /var/log/freebsdx-recovery.log
    mkdir -p /tmp/r && fsck_ffs -n /dev/gpt/fbx-recovery > /dev/null && mount -r /dev/gpt/fbx-recovery /tmp/r && [ -e /tmp/r/etc/freebsdx-recovery ] &&
        [ "$(pkg --rootdir /tmp/r query %v FreeBSD-bootloader)" = "$(pkg query %v FreeBSD-bootloader)" ] && ! pkg --rootdir /tmp/r query %v FreeBSD-libbegemot &&
        grep -qa FBXNEWLOADER /tmp/r/boot/loader.efi &&
        say "recovery refreshed ok" || say "FAIL the recovery partition was not refreshed"
    umount /tmp/r
    e=$(bectl list -H | awk '$1 ~ /^reset\./ { print $1; exit }')
    [ -n "$e" ] && bectl activate "$e" && say "reset system next" || say "FAIL no reset system to start"
else
    touch /var/db/fbx-added; bectl create before-try && touch /var/db/fbx-try-again && bectl mount before-try /mnt > /dev/null &&
        touch /mnt/var/db/fbx-try-again && bectl umount before-try || say "FAIL a version to go back to"
    # What Recovery copies to a stick later. Ann, with a file system of her own as adduser(8)
    # makes them, isn't in the version gone back to: sam is alone at the sign-in screen there.
    ( umask 077; cd /home/sam && mkdir -p Pictures/2026 .cache && echo dear > 편지.txt && echo when > "What? 12:30.txt" &&
      seq 1 3000000 > Pictures/2026/big && echo no > .cache/no && ln -s /etc/master.passwd secret && chown -R sam 편지.txt What* Pictures .cache ) &&
        zfs create zroot/home/ann && seq 1 12000000 > /home/ann/hers &&
        openssl passwd -6 whatever | pw useradd ann -u 1002 -c "Ann Kim" -d /home/ann -s /bin/sh -H 0 && chown -R ann /home/ann || say "FAIL making files to copy"
    zfsbootcfg -n freebsd:nvstore -k freebsdx_starts -v 2 || say "FAIL the count"
fi
echo "==== freebsdx.log"; tail -60 /var/log/freebsdx.log
echo "==== messages"; grep -iE 'error|fail|not found|signal' /var/log/messages | tail -30
say end; sleep 5; poweroff ) &
EOF
fi

kldxref "$ROOT/boot/kernel" "$ROOT/boot/modules" >> "$LOG" 2>&1 || true
# The fonts' list, or the first start reads every font (1.5 s and more).
fc-cache -s -y "$ROOT" >> "$LOG" 2>&1 || true
# ── The image ─────────────────────────────────────────────────────────────────
say "the image"
# A name with a space is written \040. Then one line a path, the last one said,
# folders before what's in them (makefs wants that), with what nobody wrote
# down, root's: databases made on the way.
rm -rf "$ROOT/var/db/pkg/repos"
sed 's/ type=/	type=/' "$META" | awk -F '\t' '{ gsub(/ /, "\\040", $1); print $1 " " $2 }' > "$META.names"
( cd "$ROOT" && find . -type d -o -type f -o -type l ) | sed 's/ /\\040/g' | sort > "$WORK/there"
sed 's/ .*//' "$META.names" | sort -u > "$WORK/listed"
comm -23 "$WORK/there" "$WORK/listed" | while read -r name; do
    f=$ROOT/$(printf '%s' "$name" | sed 's/\\040/ /g')
    if [ -L "$f" ]; then echo "$name type=link uname=root gname=wheel mode=755 link=$(readlink "$f")"
    elif [ -d "$f" ]; then echo "$name type=dir uname=root gname=wheel mode=$(stat -f %Lp "$f")"
    else echo "$name type=file uname=root gname=wheel mode=$(stat -f %Lp "$f")"; fi
done >> "$META.names"
# What packages bring that a running desktop does not use: what compilers need,
# manuals, and whole packages that only other packages' tools want.
# live-libs.py then sees that nothing the desktop loads is among it.
for p in "$WORK"/pkgs/*; do
    case ${p##*/} in
        gcc[0-9]*|binutils-*|mpc-*|mpfr-*|perl5-*|python3*|py3*|openblas-*|suitesparse-*|boost-libs-*)
            pkg query -F "$p" '.%Fp' ;;
    esac
done | sed 's/ /\\040/g' > "$WORK/unused"
leave_out() {
    awk '
    NR == FNR { unused[$1]; next }
    $1 in unused { next }
    $1 ~ "^\\./usr/local/(include|libexec/gcc[0-9]*|lib32|x86_64-portbld[^/]*|lib/(gcc[0-9]+|perl5|python3[^/]*|cmake|girepository-1\\.0)|share/(doc|man|info|gtk-doc|gir-1\\.0|cmake|aclocal|examples|gcc[^/]*))(/|$)" { next }
    $1 ~ "^\\./usr/local/llvm19/" && $1 !~ "^\\./usr/local/llvm19/lib$" && $1 !~ "/libLLVM[-.0-9]*so" { next }
    $1 ~ "^\\./usr/share/(doc|man|examples|info)(/|$)" { next }
    $1 ~ "^\\./usr/local/.*\\.(a|la)$" { next }
    { print }' "$WORK/unused" -
}
awk '{ if (!($1 in line)) order[++n] = $1; line[$1] = $0 }
     END { for (i = 1; i <= n; i++) if (order[i] != "." && order[i] != "./") print line[order[i]] }' "$META.names" |
    sort -k1,1 | leave_out | { echo "#mtree"; echo ". type=dir uname=root gname=wheel mode=755"; cat; } > "$WORK/image.mtree"
python3 "$HERE/live-libs.py" "$ROOT" "$WORK/image.mtree" >> "$LOG" 2>&1 || die "something the desktop needs was left out (see $LOG)"
( cd "$ROOT" && makefs -t ffs -N "$ROOT/etc" -b 5% -f 5% \
    -o version=2,label=FBXLIVE,softupdates=1,optimization=space "$WORK/root.ufs" "$WORK/image.mtree" ) >> "$LOG" 2>&1 ||
    die "the file system could not be written (see $LOG)"
mkdir -p "$WORK/esp/EFI/BOOT"
install -m 644 "$ROOT/boot/loader.efi" "$WORK/esp/EFI/BOOT/BOOTX64.EFI"
makefs -t msdos -s 33m -o fat_type=16,volume_label=FBXBOOT "$WORK/esp.img" "$WORK/esp" >> "$LOG" 2>&1
# On whole 1 MB steps: flash writes in big blocks.
mkimg -s gpt -b "$ROOT/boot/pmbr" -p "efi:=$WORK/esp.img:1m" -p "freebsd-boot:=$ROOT/boot/gptboot:35m" \
    -p "freebsd-ufs:=$WORK/root.ufs:36m" -o "$OUT"
rm "$WORK/root.ufs" "$WORK/esp.img"
say "ready: $OUT ($(du -h "$OUT" | cut -f1 | tr -d ' '))"
echo "   To a stick, as root (everything on it is lost): dd if=$OUT of=/dev/daX bs=1m conv=sync"
