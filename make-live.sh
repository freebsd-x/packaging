#!/bin/sh
# packaging/make-live.sh — a USB stick that starts FreeBSD-X.
#
# Run as your own user, not root: the image is written from a list of files
# and their owners (makefs), so nothing is mounted and nothing is installed on
# this computer.
#
#   packaging/make-live.sh -i memstick.img [-p desktop.pkg] [-k kmod.pkg]
#                          [-w workdir] [-o out.img] [-T]
#
#   -i  FreeBSD's own USB installer image (…-amd64-memstick.img, 15.2 or
#       later: the base system is taken from the packages on it)
#   -p  the desktop (default: the newest freebsd-x-*.pkg in packaging/dist)
#   -k  the xdrm driver (default: the newest freebsd-x-kmod-*.pkg there)
#   -w  where to work, about 6 GB; it must be new or empty
#   -o  the image (default: FreeBSD-X-live.img in the work folder)
#   -T  for the virtual machine test: also talks on the serial port
#
# What the desktop needs comes from pkg's cache on this computer, in the
# versions it was built with.
#
# Write it to a stick, as root (everything on the stick is lost):
#   dd if=FreeBSD-X-live.img of=/dev/daX bs=1m conv=sync status=progress
#
# The stick signs in as "live", password "live". It draws without the graphics
# chip (xdrm_fb), so it works on any computer that starts with UEFI, slowly.

set -eu
export LC_ALL=C
HERE="$(cd "$(dirname "$0")" && pwd)"
STICK='' PKG='' KMOD='' WORK='' OUT='' TEST=0
usage() { sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 2; }
die() { echo "make-live: $*" >&2; exit 1; }
while getopts i:p:k:w:o:T opt; do
    case $opt in
        i) STICK=$OPTARG ;; p) PKG=$OPTARG ;; k) KMOD=$OPTARG ;;
        w) WORK=$OPTARG ;; o) OUT=$OPTARG ;; T) TEST=1 ;; *) usage ;;
    esac
done
[ "$(id -u)" -ne 0 ] || die "run it as your own user; it needs no root"
[ -n "$STICK" ] || usage
[ -r "$STICK" ] || die "cannot read $STICK"
[ -n "$WORK" ] || die "give a work folder (-w), about 6 GB"
newest() { ls -t "$HERE"/dist/$1 2>/dev/null | head -1; }
[ -n "$PKG" ] || PKG=$(newest 'freebsd-x-[0-9]*.pkg')
[ -n "$KMOD" ] || KMOD=$(newest 'freebsd-x-kmod-*.pkg')
[ -r "$PKG" ] || die "no desktop package; build one first: $HERE/mkpkg.sh"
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
# The last three have libraries the desktop's packages use (curl's; gcc's, which
# openblas brings, are 32-bit).
BASE="FreeBSD-set-minimal FreeBSD-kernel-generic FreeBSD-bluetooth FreeBSD-sound FreeBSD-devmatch
    FreeBSD-kerberos-lib FreeBSD-libexecinfo FreeBSD-clibs-lib32"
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
sendmail_enable="NONE"
EOF
serial=
[ "$TEST" -eq 0 ] || serial='boot_multicons="YES"
console="efi,comconsole"
autoboot_delay="1"'
file boot/loader.conf <<EOF
vfs.root.mountfrom="ufs:/dev/ufs/FBXLIVE"
$serial
EOF
file firstboot < /dev/null

# As the desktop package's own script does; it can't run in a folder.
for id in $(jot 100 900); do
    awk -F: -v id="$id" '$3 == id { exit 1 }' "$ROOT/etc/master.passwd" "$ROOT/etc/group" && break
done
pw -R "$ROOT" groupadd -n xgreeter -g "$id"
pw -R "$ROOT" useradd -n xgreeter -u "$id" -g xgreeter -G video -c "FreeBSD-X sign-in screen" \
    -d /var/db/xgreeter -s /usr/sbin/nologin -w no
echo live | pw -R "$ROOT" useradd -n live -u 1001 -c "Live" -G wheel,operator,video -s /bin/sh -d /home/live -h 0
folder var/db/xgreeter xgreeter xgreeter 700
folder home root wheel 755
folder home/live live live 755
file var/log/freebsdx.log 640 < /dev/null
for f in passwd:644 group:644 master.passwd:600 pwd.db:644 spwd.db:600; do
    add file "etc/${f%:*}" root wheel "${f#*:}"
done
if [ "$TEST" -eq 1 ]; then
    # A login prompt there would cut off whoever is writing (revoke).
    sed -i '' '/^ttyu0/s/onifconsole/off/' "$ROOT/etc/ttys"
    file etc/rc.local 755 <<'EOF'
#!/bin/sh
# For test-live.sh only: tells the host, on the serial port, how it goes.
# (/dev/console is the screen.)
( exec > /dev/ttyu0 2>&1 < /dev/null
say() { echo; echo "LIVE: $*"; }
wait_for() { i=0; while ! pgrep -x "$1" > /dev/null && [ $i -lt 60 ]; do sleep 1; i=$((i + 1)); done; pgrep -x "$1" > /dev/null; }
say up
wait_for freebsdx && say "sign-in screen ok (${i}s)" || say "FAIL sign-in screen"
sleep 15; say "wait: sign-in"; sleep 5
wait_for xshell && say "desktop ok (${i}s)" || say "FAIL desktop"
sleep 25
pgrep -x xshell > /dev/null || say "FAIL desktop went away"
say "disk $(df -h / | tail -1)"
say "memory $(sysctl -n hw.physmem hw.usermem | tr '\n' ' ')"
ps -axo user,pid,command | grep -E 'freebsdx|xshell|xsession|xlogd' | grep -v grep
echo "==== freebsdx.log"; tail -60 /var/log/freebsdx.log
for f in /home/live/.local/state/freebsdx/freebsdx.log /var/db/xgreeter/.local/state/freebsdx/freebsdx.log; do echo "==== $f"; tail -80 "$f"; done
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
awk '{ if (!($1 in line)) order[++n] = $1; line[$1] = $0 }
     END { for (i = 1; i <= n; i++) if (order[i] != "." && order[i] != "./") print line[order[i]] }' "$META.names" |
    sort -k1,1 | { echo "#mtree"; echo ". type=dir uname=root gname=wheel mode=755"; cat; } > "$WORK/image.mtree"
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
